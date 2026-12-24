import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart';

final echo = ToolSpec<String, String>(
  name: ToolName.of('echo'),
  description: 'Say the text back.',
  input: .field(
    Field(
      VouchedText.constant('text'),
      .string(),
      description: 'What to say back.',
    ),
  ),
  output: .text,
);

void main() {
  // What the model is sent, and what it costs in a request.
  print(jsonEncode(echo.toJson()));
  print('${echo.wireBytes} bytes');

  // What the model sent, read as the String the tool takes.
  print(echo.input.read(JsonObject.decode('{"text": "hello"}')));
}
