import 'package:checked_json/checked_json.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart'
    show ProgramName;
import 'package:is_tool_expression_vocabulary/is_tool_expression_vocabulary.dart';

import 'input.dart';

/// A tool sent as data whose steps propose one action: the kind of
/// [action], for a `run` the [program] it starts, and the [actionInput]
/// expression whose answer is its input.
///
/// On the wire it is one JSON object, `name`, `description`,
/// `inputSchema` and `steps`, where `steps` is
/// `["propose", <action>, <expression>]`, or for a run
/// `["propose", "run", <program>, <expression>]`, and the expression is
/// TEL's, as is_tool_expression_vocabulary writes it. A run's program is
/// fixed in the definition, so a call chooses only its input. The action is named by its kind's
/// wire tag; whoever runs the tool evaluates the expression with TEL, the
/// call's fields as its arguments, and reads the answer with that kind's own
/// reader. So this package neither evaluates nor knows an action.
///
/// The model's input reaches the action only through the expression's
/// parameter references, and each one names a field every read of [input]
/// gives a value for, so no call leaves one unbound.
final class OneActionTool {
  OneActionTool._(
    this.name,
    this.description,
    this.input,
    this.action,
    this.program,
    this.actionInput,
  );

  final ToolName name;
  final String description;

  /// What a call takes, read back from its schema, so the schema the model
  /// is shown and the checker of what it sent are one description.
  final Input<JsonObject> input;

  /// The kind of action a call proposes.
  final ActionName action;

  /// The program a `run` starts, named in the definition; null for every
  /// other kind of action. Never null when [action] is `run`.
  final ProgramName? program;

  /// The expression whose answer, given a call's fields as its arguments, is
  /// the action's input.
  final Expression actionInput;

  /// The tool made in Dart, from the [input] its module built, with TEL's
  /// ceilings written into its schema (see [_readWithinTel]). An
  /// [ArgumentError] when a field's name, a bound or a default is not one
  /// TEL can hold, [actionInput] refers to a field that some read of
  /// [input] gives no value for, or [action] is `run`, which
  /// [OneActionTool.run] makes.
  factory OneActionTool.of({
    required ToolName name,
    required String description,
    required Input<Object?> input,
    required ActionName action,
    required Expression actionInput,
  }) {
    if (action == _run) {
      throw ArgumentError.value(
        action,
        'action',
        'is a run, which names its program: use OneActionTool.run',
      );
    }
    return _made(name, description, input, action, null, actionInput);
  }

  /// A tool whose calls each start [program], given the answer of
  /// [actionInput] as its arguments. The model chooses only the input; the
  /// program is this definition's. Refused as [OneActionTool.of] says.
  factory OneActionTool.run({
    required ToolName name,
    required String description,
    required Input<Object?> input,
    required ProgramName program,
    required Expression actionInput,
  }) => _made(name, description, input, _run, program, actionInput);

  static OneActionTool _made(
    ToolName name,
    String description,
    Input<Object?> input,
    ActionName action,
    ProgramName? program,
    Expression actionInput,
  ) {
    if (_nameTelCannotHold(input.schema) case final field?) {
      throw ArgumentError.value(
        field,
        'input',
        'names a field TEL cannot hold: at the top, a name that '
            '${ParameterName.limits}; inside an object, one that '
            '${RecordKey.limits}',
      );
    }
    final read =
        _readWithinTel(input.vouchedSchema) ??
        (throw ArgumentError.value(
          input.schema,
          'input',
          'states a bound or default past what TEL can hold: '
              '${Text.maxLength} code points in a string, '
              '${ListValue.maxItems} items in a list, '
              '${RecordValue.maxEntries} fields in an object inside, '
              'and for a default, ${_wholeValueLimits.text}',
        ));
    if (_unbound(actionInput, read) case final field?) {
      throw ArgumentError.value(
        field,
        'actionInput',
        'refers to a field that is neither required nor given a default',
      );
    }
    return OneActionTool._(
      name,
      description,
      read,
      action,
      program,
      actionInput,
    );
  }

  /// What the model is shown of this tool.
  OfferedTool get offered => OfferedTool(
    name: name,
    description: description,
    inputSchema: input.schema,
  );

  /// TEL's arguments for [call], to evaluate [actionInput] with: each field
  /// [input] reads from it, defaults included, under its own name. A
  /// [JsonFieldException] naming the field when [input] refuses [call], or
  /// when its value is past a limit of TEL's on a whole value, which no
  /// schema states: 10,000 nodes, 32 levels, 1,048,576 code points.
  Map<ParameterName, Value> argumentsFor(JsonObject call) {
    // Every field name passed _nameTelCannotHold when this tool was made, and
    // input, holding TEL's ceilings, refuses a string, list or number past
    // them; only a whole value's size is left for Value.fromJson to refuse.
    final read = input.read(call);
    Value value(VouchedText name) {
      try {
        return Value.fromJson(read.vouchedValue(name));
      } on FormatException {
        // TEL's own message is not passed on: its pointer quotes the call's
        // keys unescaped.
        throw JsonFieldException.at(call.path.vouched(name), _wholeValueLimits);
      }
    }

    return Map.unmodifiable({
      for (final (:key, value: _)
          in input.vouchedSchema.field('properties').fields())
        if (read.has(key.text)) ParameterName.of(key.text): value(key),
    });
  }

  /// The tool [vouched] describes, as [toJson] writes it; null for any other
  /// value, or for one whose proposal [check] refuses.
  ///
  /// [vouched] is the caller's claim that no model whose calls this tool
  /// reads wrote any of it, made where its author is known, such as a
  /// verified logbook entry. A refusal of a call may then name the fields
  /// and choices its schema declares.
  static OneActionTool? parse(
    VouchedJsonValue vouched, {
    required ProposalCheck check,
  }) {
    final json = switch (vouched.value) {
      final JsonObject o => o,
      JsonString() ||
      JsonNumber() ||
      JsonBoolean() ||
      JsonNull() ||
      JsonList() => null,
    };
    if (json == null ||
        !json.keys.every(_keys.contains) ||
        json.keys.length != _keys.length) {
      return null;
    }
    final schema = JsonObject.parse(json.raw('inputSchema'));
    if (schema == null || _nameTelCannotHold(schema) != null) return null;
    final parsed = switch ((
      _toolName(json.raw('name')),
      json.raw('description'),
      _readWithinTel(vouched.field('inputSchema')),
      _proposal(json.raw('steps')),
    )) {
      (
        final name?,
        final String description,
        final input?,
        (final action, final program, final actionInput)?,
      ) =>
        OneActionTool._(name, description, input, action, program, actionInput),
      _ => null,
    };
    return parsed == null ||
            _unbound(parsed.actionInput, parsed.input) != null ||
            !check._accepts(parsed.action, parsed.program, parsed.actionInput)
        ? null
        : parsed;
  }

  static const _keys = {'name', 'description', 'inputSchema', 'steps'};

  JsonObject toJson() => .of({
    'name': name.value,
    'description': description,
    'inputSchema': input.schema,
    'steps': [
      _propose,
      action.value,
      if (program case final program?) program.toJson(),
      actionInput.toJson(),
    ],
  });
}

/// What [OneActionTool.parse] does with the proposal a tool's steps make:
/// hand it to a reader of proposals, such as the airlock's, or [none].
///
/// Only a proposal that refers to no parameter can be checked when the tool
/// is read; one that reads the model's input is checked per call, by the
/// airlock.
final class ProposalCheck {
  /// Checks with [accepts], which says whether [action] may be proposed
  /// with the answer of [input], an expression that refers to no parameter.
  /// It is not shown a run's program; [ProposalCheck.withProgram] is.
  const ProposalCheck(
    bool Function(ActionName action, Expression input) accepts,
  ) : _check = accepts,
      _checkWithProgram = null;

  /// Checks with [accepts], which is also given the program a run starts,
  /// null for every other action, so it can read the proposal whole.
  const ProposalCheck.withProgram(
    bool Function(ActionName action, ProgramName? program, Expression input)
    accepts,
  ) : _check = null,
      _checkWithProgram = accepts;

  const ProposalCheck._none() : _check = null, _checkWithProgram = null;

  /// Reads a tool without checking its proposal, for a reader that checks
  /// each tool itself.
  static const none = ProposalCheck._none();

  final bool Function(ActionName action, Expression input)? _check;
  final bool Function(
    ActionName action,
    ProgramName? program,
    Expression input,
  )?
  _checkWithProgram;

  bool _accepts(
    ActionName action,
    ProgramName? program,
    Expression actionInput,
  ) => switch ((_check, _checkWithProgram)) {
    _ when _parameters(actionInput).isNotEmpty => true,
    (final check?, _) => check(action, actionInput),
    (_, final check?) => check(action, program, actionInput),
    (null, null) => true,
  };
}

/// The action, a run's program, and the expression [steps] propose; null
/// for anything else, a run that names no program among it.
(ActionName, ProgramName?, Expression)? _proposal(Object? steps) =>
    switch (steps) {
      [_propose, final String action, final expression]
          when action != _run.value =>
        switch ((ActionName.parse(action), _expression(expression))) {
          (final action?, final expression?) => (action, null, expression),
          _ => null,
        },
      [_propose, final String action, final String program, final expression]
          when action == _run.value =>
        switch ((ProgramName.parse(program), _expression(expression))) {
          (final program?, final expression?) => (_run, program, expression),
          _ => null,
        },
      _ => null,
    };

/// The expression [json] spells, or null when TEL refuses it.
Expression? _expression(Object? json) {
  try {
    return parseDecoded(JsonValue.parse(json));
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
  If(:final condition, :final then, :final otherwise) => [
    ..._parameters(condition),
    ..._parameters(then),
    ..._parameters(otherwise),
  ],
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

/// The input [schema] describes with TEL's ceilings written in, so the
/// schema the model is shown and the reader of its calls hold no string,
/// list or nested object TEL can't: null when a bound, choice or default it
/// states is past them. The input's own fields are each an argument, not
/// one record, so their count has no such cap.
Input<JsonObject>? _readWithinTel(VouchedJsonValue schema) {
  final read = Input.parseWithin(
    schema,
    mostCodePoints: Text.maxLength,
    mostItems: ListValue.maxItems,
    mostFieldsInside: RecordValue.maxEntries,
  );
  return read == null || _defaultTelCannotHold(read.schema) ? null : read;
}

/// Whether a default anywhere in [schema] is past TEL's limits on a whole
/// value, which the ceilings on each string and list can't see: such a
/// default would be refused on every call that leaves its field out.
bool _defaultTelCannotHold(JsonObject schema) {
  bool within(Object? json) {
    final o = JsonObject.parse(json);
    if (o == null) return false;
    if (o.has('default')) {
      try {
        Value.fromJson(o.value('default'));
      } on FormatException {
        return true;
      }
    }
    if (JsonObject.parse(o.raw('properties')) case final properties?) {
      if (properties.keys.any((k) => within(properties.raw(k)))) return true;
    }
    return within(o.raw('items'));
  }

  return within(schema);
}

/// What a value past TEL's limits on a whole value was wanted to be.
const _wholeValueLimits = WantedPhrase(
  'a value TEL can hold: at most ${BoundedTree.maxNodes} nodes, '
  '${BoundedTree.maxDepth} levels and ${BoundedTree.maxCodePoints} '
  'code points in all',
);

/// The tool name [json] is, or null if it is none.
ToolName? _toolName(Object? json) =>
    json is String ? ToolName.parse(json) : null;

/// The wire tag of a kind of action, such as `fetch` or `read-bytes`:
/// lower-case words joined by hyphens. It names the kind only; what an action
/// of that kind acts on is its input.
///
/// Which names are kinds of action is the agent loop's to say; a name no kind
/// has is refused when the proposal is read.
final class ActionName {
  const ActionName._(this.value);

  final String value;

  /// [raw] as an action name; null unless it is lower-case letters and
  /// digits in hyphen-joined words, starting with a letter, at most 64
  /// code points.
  static ActionName? parse(String raw) =>
      raw.runes.length <= 64 && _shape.hasMatch(raw) ? ActionName._(raw) : null;

  static final _shape = RegExp(r'^[a-z][a-z0-9]*(-[a-z0-9]+)*$');

  @override
  bool operator ==(Object other) => other is ActionName && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// The form `steps` is written in.
const _propose = 'propose';

/// The kind of action that starts a program, and alone names one.
const _run = ActionName._('run');
