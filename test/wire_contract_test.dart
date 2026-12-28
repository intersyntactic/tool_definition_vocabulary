import 'dart:convert';

import 'package:test/test.dart';
import 'package:checked_json/checked_json.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart';

enum Mode { list, stage }

void main() {
  test('tool definition wire shape excludes execution metadata', () {
    final spec = ToolSpec<String, String>(
      name: ToolName.of('file_read'),
      description: 'Read a file.',
      input: .field(
        Field(
          VouchedText.constant('path'),
          .string(minLength: .constant(1)),
          description: 'From the root.',
        ),
      ),
      output: .text,
      concurrent: true,
    );
    // Keys sorted, as checked_json writes every object.
    const wire =
        '{"description":"Read a file.",'
        '"inputSchema":{"additionalProperties":false,"properties":'
        '{"path":{"description":"From the root.","minLength":1,"type":"string"}},'
        '"required":["path"],"type":"object"},"name":"file_read"}';
    expect(jsonEncode(spec.toJson()), wire);
    expect(spec.wireBytes, utf8.encode(wire).length);

    final OfferedTool(:name, :description, :inputSchema) = spec.offered;
    expect(name, spec.name);
    expect(description, spec.description);
    expect(jsonEncode(inputSchema), jsonEncode(spec.inputSchema));
  });

  test('each kind of field is shown to the model as JSON Schema', () {
    final input = Input.fields8(
      Field(VouchedText.constant('name'), .string(maxLength: .constant(40))),
      Field.orDefault(
        VouchedText.constant('context'),
        .integer(minimum: .constant(0), maximum: .constant(3)),
        3,
      ),
      Field.optional(
        VouchedText.constant('limit'),
        .integer(minimum: .constant(1)),
      ),
      Field.optional(VouchedText.constant('dry'), .boolean()),
      Field(VouchedText.constant('mode'), .choice(Mode.values)),
      Field(
        VouchedText.constant('hunks'),
        .list(.integer(minimum: .constant(1)), minItems: .constant(1)),
      ),
      Field(
        VouchedText.constant('at'),
        .object(.field(Field(VouchedText.constant('line'), .integer()))),
      ),
      Field.orDefault(VouchedText.constant('tags'), .list(.string()), const [
        'a',
      ]),
      (a, b, c, d, e, f, g, h) => (a, b, c, d, e, f, g, h),
    );
    expect(
      jsonEncode(input.schema),
      '{"additionalProperties":false,"properties":{'
      '"at":{"additionalProperties":false,"properties":{"line":{"type":"integer"}},'
      '"required":["line"],"type":"object"},'
      '"context":{"default":3,"maximum":3,"minimum":0,"type":"integer"},'
      '"dry":{"type":"boolean"},'
      '"hunks":{"items":{"minimum":1,"type":"integer"},"minItems":1,'
      '"type":"array"},'
      '"limit":{"minimum":1,"type":"integer"},'
      '"mode":{"enum":["list","stage"],"type":"string"},'
      '"name":{"maxLength":40,"type":"string"},'
      '"tags":{"default":["a"],"items":{"type":"string"},"type":"array"}},'
      '"required":["at","hunks","mode","name"],"type":"object"}',
    );
  });
}
