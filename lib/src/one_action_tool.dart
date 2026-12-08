import 'package:checked_json/checked_json.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_tool_expression_vocabulary/is_tool_expression_vocabulary.dart';

import 'input.dart';

/// A tool sent as data whose steps propose one action: the airlock
/// [program] to run, and the [programInput] expression whose answer is its
/// input.
///
/// On the wire it is one JSON object, `name`, `description`,
/// `inputSchema` and `steps`, where `steps` is
/// `["propose", <program>, <expression>]` and the expression is TEL's, as
/// is_tool_expression_vocabulary writes it. The program is named as the
/// airlock names it; whoever runs the tool evaluates the expression with
/// TEL, the call's fields as its arguments, and the airlock reads the answer
/// with the program's own reader. So this package neither evaluates nor knows
/// a program.
///
/// The model's input reaches the action only through the expression's
/// parameter references, and each one names a field every read of [input]
/// gives a value for, so no call leaves one unbound.
final class OneActionTool {
  OneActionTool._(
    this.name,
    this.description,
    this.input,
    this.program,
    this.programInput,
  );

  final ToolName name;
  final String description;

  /// What a call takes, read back from its schema, so the schema the model
  /// is shown and the checker of what it sent are one description.
  final Input<JsonObject> input;

  /// The airlock program a call proposes.
  final AirlockProgramName program;

  /// The expression whose answer, given a call's fields as its arguments, is
  /// the program's input.
  final Expression programInput;

  /// The tool made in Dart, from the [input] its module built. An
  /// [ArgumentError] when a field's name or a bound of its schema is not one
  /// TEL can hold, or [programInput] refers to a field that some read of
  /// [input] gives no value for.
  factory OneActionTool.of({
    required ToolName name,
    required String description,
    required Input<Object?> input,
    required AirlockProgramName program,
    required Expression programInput,
  }) {
    if (_nameTelCannotHold(input.schema) case final field?) {
      throw ArgumentError.value(
        field,
        'input',
        'names a field TEL cannot hold: 1 to 30 code points at the top, '
            '1 to ${RecordKey.maxLength} inside an object',
      );
    }
    if (_boundTelCannotHold(input.schema) case final bound?) {
      throw ArgumentError.value(bound, 'input', 'is past what TEL can hold');
    }
    // An Input's own schema is always one Input.parse reads.
    final read = Input.parse(input.schema)!;
    if (_unbound(programInput, read) case final field?) {
      throw ArgumentError.value(
        field,
        'programInput',
        'refers to a field that is neither required nor given a default',
      );
    }
    return OneActionTool._(name, description, read, program, programInput);
  }

  /// What the model is shown of this tool.
  OfferedTool get offered => OfferedTool(
    name: name,
    description: description,
    inputSchema: input.schema,
  );

  /// TEL's arguments for [call], to evaluate [programInput] with: each field
  /// [input] reads from it, defaults included, under its own name. A
  /// [JsonFieldException] naming the field when [input] refuses [call], or
  /// when its value is past a limit of TEL's that no schema states, such as
  /// an unbounded string's length or a whole value's size.
  Map<ParameterName, Value> argumentsFor(JsonObject call) {
    final read = input.read(call);
    // Every field name passed _nameTelCannotHold when this tool was made, and
    // input refuses a value whose keys or numbers its schema doesn't allow.
    Value value(String name) {
      try {
        return Value.fromJson(read.raw(name));
      } on FormatException catch (e) {
        throw JsonFieldException.at(
          call.path.named(name),
          'a value TEL can hold (${e.message})',
        );
      }
    }

    return Map.unmodifiable({
      for (final name in read.keys) ParameterName.of(name): value(name),
    });
  }

  /// The tool [json] describes, as [toJson] writes it; null for any other
  /// object, or for one whose proposal [check] refuses.
  static OneActionTool? parse(JsonObject json, {required ProposalCheck check}) {
    if (!json.keys.every(_keys.contains) || json.keys.length != _keys.length) {
      return null;
    }
    final schema = JsonObject.parse(json.raw('inputSchema'));
    if (schema == null ||
        _nameTelCannotHold(schema) != null ||
        _boundTelCannotHold(schema) != null) {
      return null;
    }
    final parsed = switch ((
      _toolName(json.raw('name')),
      json.raw('description'),
      Input.parse(schema),
      _proposal(json.raw('steps')),
    )) {
      (
        final name?,
        final String description,
        final input?,
        (final program, final programInput)?,
      ) =>
        OneActionTool._(name, description, input, program, programInput),
      _ => null,
    };
    return parsed == null ||
            _unbound(parsed.programInput, parsed.input) != null ||
            !check._accepts(parsed.program, parsed.programInput)
        ? null
        : parsed;
  }

  static const _keys = {'name', 'description', 'inputSchema', 'steps'};

  JsonObject toJson() => .of({
    'name': name.value,
    'description': description,
    'inputSchema': input.schema,
    'steps': [_propose, program.value, programInput.toJson()],
  });
}

/// What [OneActionTool.parse] does with the proposal a tool's steps make:
/// hand it to a reader of proposals, such as the airlock's, or [none].
///
/// Only a proposal that refers to no parameter can be checked when the tool
/// is read; one that reads the model's input is checked per call, by the
/// airlock.
final class ProposalCheck {
  /// Checks with [accepts], which says whether [program] may be proposed
  /// with the answer of [input], an expression that refers to no parameter.
  const ProposalCheck(
    bool Function(AirlockProgramName program, Expression input) accepts,
  ) : _check = accepts;

  const ProposalCheck._none() : _check = null;

  /// Reads a tool without checking its proposal, for a reader that checks
  /// each tool itself.
  static const none = ProposalCheck._none();

  final bool Function(AirlockProgramName program, Expression input)? _check;

  bool _accepts(AirlockProgramName program, Expression programInput) =>
      switch (_check) {
        null => true,
        _ when _parameters(programInput).isNotEmpty => true,
        final check => check(program, programInput),
      };
}

/// The program and expression [steps] propose; null for anything else.
(AirlockProgramName, Expression)? _proposal(Object? steps) => switch (steps) {
  [_propose, final String program, final expression] => switch ((
    AirlockProgramName.parse(program),
    _expression(expression),
  )) {
    (final program?, final expression?) => (program, expression),
    _ => null,
  },
  _ => null,
};

/// The expression [json] spells, or null when TEL refuses it.
Expression? _expression(Object? json) {
  try {
    return parseDecoded(json);
  } on FormatException {
    return null;
  }
}

/// The names of the parameters [expression] refers to.
Iterable<String> _parameters(Expression expression) => switch (expression) {
  Literal() => const [],
  ParameterReference(:final parameter) => [parameter.name],
  Lower(:final text) => _parameters(text),
  EndsWith(:final text, :final suffix) => [
    ..._parameters(text),
    ..._parameters(suffix),
  ],
  ListOf(:final items) => items.expand(_parameters),
  RecordOf(:final entries) => entries.values.expand(_parameters),
};

/// The first parameter [expression] refers to that some read of [input]
/// gives no value for; null when there is none.
String? _unbound(Expression expression, Input<Object?> input) =>
    _parameters(expression)
        .where((p) => !input.namesAlwaysRead.contains(p))
        .firstOrNull;

/// The first field name in [schema] that TEL cannot hold, or null: a
/// top-level field is a [ParameterName], and a field of an object inside it
/// is a [RecordKey].
String? _nameTelCannotHold(JsonObject schema) {
  String? within(Object? json, bool top) {
    final o = JsonObject.parse(json);
    if (o == null) return null;
    if (JsonObject.parse(o.raw('properties')) case final properties?) {
      for (final name in properties.keys) {
        final fits = top
            ? ParameterName.parse(name) != null
            : RecordKey.parse(name) != null;
        if (!fits) return name;
        if (within(properties.raw(name), false) case final bad?) return bad;
      }
    }
    return within(o.raw('items'), false);
  }

  return within(schema, true);
}

/// The first bound in [schema] past what TEL can hold, as a phrase, or null:
/// a `maxLength` over [Text.maxLength], a `maxItems` over
/// [ListValue.maxItems], or an object inside the input with more than
/// [RecordValue.maxEntries] fields. The input's own fields are each an
/// argument, not one record, so they have no such cap.
String? _boundTelCannotHold(JsonObject schema) {
  // Read as Input.parse reads a bound, so 20000.0 counts as 20000.
  String? over(JsonObject o, String key, int most) =>
      switch (wholeNumber(o.raw(key))) {
        final n? when n > most => '$key $n over $most',
        _ => null,
      };

  String? within(Object? json, bool top) {
    final o = JsonObject.parse(json);
    if (o == null) return null;
    if (over(o, 'maxLength', Text.maxLength) case final bad?) return bad;
    if (over(o, 'maxItems', ListValue.maxItems) case final bad?) return bad;
    if (JsonObject.parse(o.raw('properties')) case final properties?) {
      if (!top && properties.length > RecordValue.maxEntries) {
        return '${properties.length} fields in an object, '
            'over ${RecordValue.maxEntries}';
      }
      for (final name in properties.keys) {
        if (within(properties.raw(name), false) case final bad?) return bad;
      }
    }
    return within(o.raw('items'), false);
  }

  return within(schema, true);
}

/// The tool name [json] is, or null if it is none.
ToolName? _toolName(Object? json) =>
    json is String ? ToolName.parse(json) : null;

/// A program's name as the airlock writes it in a proposal, such as `fetch`
/// or `read-bytes`: lower-case words joined by hyphens.
///
/// Which names are programs is the airlock's to say; a name no program has
/// is refused when the airlock reads the proposal.
final class AirlockProgramName {
  const AirlockProgramName._(this.value);

  final String value;

  /// [raw] as a program name; null unless it is lower-case letters and
  /// digits in hyphen-joined words, starting with a letter, at most 64
  /// code points.
  static AirlockProgramName? parse(String raw) =>
      raw.runes.length <= 64 && _shape.hasMatch(raw)
      ? AirlockProgramName._(raw)
      : null;

  static final _shape = RegExp(r'^[a-z][a-z0-9]*(-[a-z0-9]+)*$');

  @override
  bool operator ==(Object other) =>
      other is AirlockProgramName && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// The form `steps` is written in.
const _propose = 'propose';
