/// A tool's definition, as it is offered to a model: its name,
/// description, input and output, and the types of what a call takes and
/// returns.
///
/// Which tools a model is offered is chosen in a kit. The code that answers a
/// call, and what a call reports while it runs, are the airlock's, so this
/// library holds no kit, scheduling, model client, runs or effects: only the
/// definition.
library;

import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';

import 'src/input.dart';
import 'src/output.dart';

// The types this library's own API takes, returns and throws, so a package
// that depends on this one alone can name them. Only these: the rest of
// each package is not this library's to hand on.
export 'package:checked_json/checked_json.dart'
    show
        JsonFieldException,
        JsonObject,
        JsonValue,
        VouchedJsonValue,
        VouchedNumber,
        VouchedText;
export 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show OfferedTool, ToolName;
export 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart'
    show ProgramName;
export 'package:is_tool_expression_vocabulary/is_tool_expression_vocabulary.dart'
    show Expression, ParameterName, RecordKey, Value;

export 'src/input.dart';
export 'src/one_action_tool.dart';
export 'src/output.dart';

/// One tool's definition: its name, description, [input] and [output], and
/// the types of what a call takes, [I], and returns, [O].
///
/// [input] tells the model the object to send and reads the object it sent
/// as an [I], from one description; [output] turns the [O] a call returns
/// into the text the model reads. The code that answers a call is the
/// airlock's, and it is attached through this definition, so the analyzer
/// checks that it takes an [I] and returns an [O]: a shape another tool or
/// module can be bound to. [O] itself is never sent to the model; the
/// Messages API's tool shape has no return type.
class ToolSpec<I, O> {
  final ToolName name;
  final String description;

  /// What a call takes: the schema the model is shown, and the reader of
  /// what it sent.
  final Input<I> input;

  /// What a call returns, as the model is shown it.
  final Output<O> output;

  /// Whether this tool's calls may be carried out alongside other calls in
  /// the same batch. False by default: writes must not race reads or other
  /// writes. This is execution metadata, not part of the rendered definition.
  final bool concurrent;

  ToolSpec({
    required this.name,
    required this.description,
    required this.input,
    required this.output,
    this.concurrent = false,
  });

  /// [input]'s JSON Schema, frozen all the way down.
  JsonObject get inputSchema => input.schema;

  /// What the model is shown of this tool.
  OfferedTool get offered => OfferedTool(
    name: name,
    description: description,
    inputSchema: inputSchema,
  );

  /// The definition as [OfferedTool] writes it.
  JsonObject toJson() => offered.toJson();

  /// UTF-8 bytes this definition contributes to a request.
  int get wireBytes => utf8.encode(jsonEncode(toJson())).length;
}
