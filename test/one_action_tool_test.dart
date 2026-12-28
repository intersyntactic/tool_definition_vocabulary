import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart'
    show ProgramName;
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart';
import 'package:is_tool_expression_vocabulary/is_tool_expression_vocabulary.dart';
import 'package:test/test.dart';

/// [json] as it arrives over the wire.
JsonObject sent(Object? json) => .decode(jsonEncode(json));

/// [json], which the test wrote, vouched for as a caller that knows its
/// author vouches for it.
VouchedJsonValue vouched(Object? json) =>
    .notWrittenBySender(JsonValue.parse(json));

/// [name], which the test wrote, as a field name.
VouchedText named(String name) => vouched(name).asVouchedText();

Expression text(String s) => Literal(Text(s));
Expression parameter(String name) =>
    ParameterReference(parameter: ParameterName.of(name));
Expression record(Map<String, Expression> entries) => RecordOf(
  entries: {for (final e in entries.entries) RecordKey.of(e.key): e.value},
);

void main() {
  final fetch = ActionName.parse('fetch')!;
  final listing = record({
    'origin': text('https://graph.microsoft.com'),
    'path': text('/v1.0/drives/b!xyz/items/01abc/children'),
    'account': text('cam-bot'),
    'keep': text('text'),
  });
  OneActionTool listCaseFolder() => .of(
    name: ToolName.of('list'),
    description: 'Lists the case folder.',
    input: Input.none,
    action: fetch,
    actionInput: listing,
  );

  final readPart = Input.fields2(
    Field(VouchedText.constant('document'), Schema.string()),
    Field(VouchedText.constant('handle'), Schema.string()),
    (document, handle) => (document, handle),
  );
  OneActionTool readDocumentPart() => .of(
    name: ToolName.of('read_document_part'),
    description: 'Reads one part of a fetched Word document.',
    input: readPart,
    action: ActionName.parse('read-document-part')!,
    actionInput: record({
      'document': parameter('document'),
      'part': Lower(text: parameter('handle')),
    }),
  );

  OneActionTool withInput(Input<Object?> input, Expression actionInput) => .of(
    name: ToolName.of('t'),
    description: 'd',
    input: input,
    action: fetch,
    actionInput: actionInput,
  );

  const schemaNone =
      '{"additionalProperties":false,"properties":{},"required":[],'
      '"type":"object"}';

  test("steps are one propose of an action and TEL's expression", () {
    expect(
      jsonEncode(listCaseFolder().toJson()),
      '{"description":"Lists the case folder.",'
      '"inputSchema":$schemaNone,"name":"list",'
      '"steps":["propose","fetch",{"recordOf":{"entries":{'
      '"account":"cam-bot","keep":"text",'
      '"origin":"https://graph.microsoft.com",'
      '"path":"/v1.0/drives/b!xyz/items/01abc/children"}}}]}',
    );
  });

  test('a tool read back from the wire is the same tool', () {
    for (final tool in [listCaseFolder(), readDocumentPart()]) {
      final wire = tool.toJson();
      final read = OneActionTool.parse(vouched(sent(wire)), check: .none);
      expect(read, isNotNull);
      expect(read!.actionInput, tool.actionInput);
      expect(jsonEncode(read.toJson()), jsonEncode(wire));
    }
  });

  group('a run', () {
    final markdownToDocx = ProgramName.parse('markdown_to_docx')!;
    final writeDocx = Input.fields2(
      Field(VouchedText.constant('markdown'), Schema.string()),
      Field(VouchedText.constant('path'), Schema.string()),
      (markdown, path) => (markdown, path),
    );
    final runInput = record({
      'markdown': parameter('markdown'),
      'path': parameter('path'),
    });
    OneActionTool writeDocxTool() => .run(
      name: ToolName.of('write_docx'),
      description: 'Writes a Word document from Markdown.',
      input: writeDocx,
      program: markdownToDocx,
      actionInput: runInput,
    );

    test('names its program between the action and the expression', () {
      final steps = writeDocxTool().toJson().asUncheckedMap()['steps'];
      expect(
        jsonEncode(steps),
        jsonEncode(['propose', 'run', 'markdown_to_docx', runInput.toJson()]),
      );
    });

    test('is read back from the wire as the same tool, program and all', () {
      final wire = writeDocxTool().toJson();
      final read = OneActionTool.parse(vouched(sent(wire)), check: .none)!;
      expect(read.action, ActionName.parse('run'));
      expect(read.program, markdownToDocx);
      expect(read.actionInput, runInput);
      expect(jsonEncode(read.toJson()), jsonEncode(wire));
    });

    test('is the only action with a program', () {
      expect(listCaseFolder().program, isNull);
      final read = OneActionTool.parse(
        vouched(sent(listCaseFolder().toJson())),
        check: .none,
      )!;
      expect(read.program, isNull);
    });

    test('is not made by OneActionTool.of, which has no program to give', () {
      expect(
        () => OneActionTool.of(
          name: ToolName.of('t'),
          description: 'd',
          input: writeDocx,
          action: ActionName.parse('run')!,
          actionInput: runInput,
        ),
        throwsArgumentError,
      );
    });

    test('is checked by the proposal check as a run', () {
      final seen = <ActionName>[];
      final tool = OneActionTool.run(
        name: ToolName.of('t'),
        description: 'd',
        input: Input.none,
        program: markdownToDocx,
        actionInput: text('x'),
      );
      final read = OneActionTool.parse(
        vouched(sent(tool.toJson())),
        check: ProposalCheck((action, _) {
          seen.add(action);
          return false;
        }),
      );
      expect(read, isNull);
      expect(seen, [ActionName.parse('run')]);
    });

    test('is checked with its program by a check that takes one', () {
      final seen = <(ActionName, ProgramName?)>[];
      final tool = OneActionTool.run(
        name: ToolName.of('t'),
        description: 'd',
        input: Input.none,
        program: markdownToDocx,
        actionInput: text('x'),
      );
      final onlyPandoc = ProposalCheck.withProgram((action, program, _) {
        seen.add((action, program));
        return program == ProgramName.parse('pandoc');
      });
      expect(
        OneActionTool.parse(vouched(sent(tool.toJson())), check: onlyPandoc),
        isNull,
      );
      expect(
        OneActionTool.parse(
          vouched(sent(listCaseFolder().toJson())),
          check: onlyPandoc,
        ),
        isNull,
      );
      expect(seen, [(ActionName.parse('run')!, markdownToDocx), (fetch, null)]);
    });

    group('is not read from steps', () {
      final good = writeDocxTool().toJson().asUncheckedMap();
      final expression = runInput.toJson();
      final refused = <String, List<Object?>>{
        'naming no program': ['propose', 'run', expression],
        'naming a path': ['propose', 'run', '/bin/sh', expression],
        'naming a program with an argument': [
          'propose',
          'run',
          'git status',
          expression,
        ],
        'naming a blank program': ['propose', 'run', '', expression],
        'naming a program that is not a string': [
          'propose',
          'run',
          ['markdown_to_docx'],
          expression,
        ],
        'naming two programs': [
          'propose',
          'run',
          'markdown_to_docx',
          'pandoc',
          expression,
        ],
        'naming a program for another action': [
          'propose',
          'fetch',
          'markdown_to_docx',
          expression,
        ],
      };
      for (final MapEntry(key: label, value: steps) in refused.entries) {
        test(
          label,
          () => expect(
            OneActionTool.parse(
              vouched(sent({...good, 'steps': steps})),
              check: .none,
            ),
            isNull,
          ),
        );
      }
    });
  });

  group("a call's arguments", () {
    final tool = OneActionTool.parse(
      vouched(sent(readDocumentPart().toJson())),
      check: .none,
    )!;

    test('are its fields as TEL values, under their names', () {
      expect(
        tool.argumentsFor(sent({'document': 'toolu_01', 'handle': 'C3'})),
        {
          ParameterName.of('document'): Text('toolu_01'),
          ParameterName.of('handle'): Text('C3'),
        },
      );
    });

    test('include a default the call left out', () {
      final withDefault = withInput(
        Input.field(
          Field.orDefault<int>(VouchedText.constant('n'), Schema.integer(), 5),
        ),
        parameter('n'),
      );
      expect(withDefault.argumentsFor(.of({})), {
        ParameterName.of('n'): WholeNumber.of(5),
      });
    });

    test('hold a nested object as a record and a list as a list', () {
      final nested = withInput(
        Input.fields2(
          Field(
            VouchedText.constant('at'),
            Schema.object(
              Input.field(
                Field(VouchedText.constant('line'), Schema.integer()),
              ),
            ),
          ),
          Field(VouchedText.constant('tags'), Schema.list(Schema.string())),
          (a, b) => (a, b),
        ),
        parameter('at'),
      );
      expect(
        nested.argumentsFor(
          sent({
            'at': {'line': 3},
            'tags': ['a'],
          }),
        ),
        {
          ParameterName.of('at'): RecordValue({
            RecordKey.of('line'): WholeNumber.of(3),
          }),
          ParameterName.of('tags'): ListValue([Text('a')]),
        },
      );
    });

    group("are refused past TEL's limits, naming the field", () {
      Matcher refusedAt(String field) => throwsA(
        isA<JsonFieldException>().having((e) => '${e.path}', 'path', field),
      );
      final tags = withInput(
        Input.field(
          Field(VouchedText.constant('tags'), Schema.list(Schema.string())),
        ),
        parameter('tags'),
      );

      test('a list of up to ${ListValue.maxItems} is held', () {
        final most = [for (var i = 0; i < ListValue.maxItems; i++) '$i'];
        expect(tags.argumentsFor(sent({'tags': most})), {
          ParameterName.of('tags'): ListValue([for (final s in most) Text(s)]),
        });
      });
      test('a longer list, naming the field', () {
        final over = [for (var i = 0; i <= ListValue.maxItems; i++) '$i'];
        expect(
          () => tags.argumentsFor(sent({'tags': over})),
          refusedAt('tags'),
        );
      });
      test('an unbounded string over ${Text.maxLength} code points', () {
        final note = withInput(
          Input.field(Field(VouchedText.constant('note'), Schema.string())),
          parameter('note'),
        );
        expect(
          note.argumentsFor(sent({'note': 'é' * Text.maxLength})),
          hasLength(1),
        );
        expect(
          () => note.argumentsFor(sent({'note': 'é' * (Text.maxLength + 1)})),
          refusedAt('note'),
        );
      });
      test('without quoting a key inside the value raw', () {
        final nested = withInput(
          Input.field(
            Field(
              VouchedText.constant('at'),
              Schema.object(
                Input.field(
                  Field(
                    VouchedText.constant('a\nb'),
                    Schema.list(Schema.string()),
                  ),
                ),
              ),
            ),
          ),
          parameter('at'),
        );
        final over = List.filled(
          BoundedTree.maxCodePoints ~/ Text.maxLength + 1,
          'a' * Text.maxLength,
        );
        expect(
          () => nested.argumentsFor(
            sent({
              'at': {'a\nb': over},
            }),
          ),
          throwsA(
            isA<JsonFieldException>().having(
              (e) => '$e'.contains('\n'),
              'holds a raw newline',
              isFalse,
            ),
          ),
        );
      });
      test('a value over the code points one tree may hold', () {
        // Each string, and the list's length, is within its own cap; the
        // code points together are not.
        final long = 'a' * Text.maxLength;
        final count = BoundedTree.maxCodePoints ~/ long.length + 1;
        expect(count, lessThanOrEqualTo(ListValue.maxItems));
        final over = List.filled(count, long);
        expect(
          () => tags.argumentsFor(sent({'tags': over})),
          refusedAt('tags'),
        );
      });
    });

    test('are refused when the input refuses the call, naming the field', () {
      expect(
        () => tool.argumentsFor(sent({'document': 'toolu_01'})),
        throwsA(
          isA<JsonFieldException>().having(
            (e) => '${e.path}',
            'path',
            'handle',
          ),
        ),
      );
      expect(
        () => tool.argumentsFor(sent({'document': 'toolu_01', 'handle': 3})),
        throwsA(isA<JsonFieldException>()),
      );
    });
  });

  group('a reference to a field some call leaves out is refused in Dart', () {
    final optional = Input.field(
      Field.optional(VouchedText.constant('n'), Schema.string()),
    );
    test('at the top', () {
      expect(() => withInput(optional, parameter('n')), throwsArgumentError);
    });
    test('inside an operation', () {
      expect(
        () => withInput(
          optional,
          EndsWith(
            text: text('a'),
            suffix: Lower(text: parameter('n')),
          ),
        ),
        throwsArgumentError,
      );
    });
    test('inside an if, in any of its three operands', () {
      for (final (condition, then, otherwise) in [
        (parameter('n'), text('a'), text('b')),
        (
          EndsWith(text: text('a'), suffix: text('a')),
          parameter('n'),
          text('b'),
        ),
        (
          EndsWith(text: text('a'), suffix: text('a')),
          text('a'),
          parameter('n'),
        ),
      ]) {
        expect(
          () => withInput(
            optional,
            If(condition: condition, then: then, otherwise: otherwise),
          ),
          throwsArgumentError,
        );
      }
    });
    test('inside a list or a record', () {
      expect(
        () => withInput(optional, ListOf(items: [text('a'), parameter('n')])),
        throwsArgumentError,
      );
      expect(
        () => withInput(optional, record({'k': parameter('n')})),
        throwsArgumentError,
      );
    });
    test('but not when the field has a default', () {
      expect(
        withInput(
          Input.field(
            Field.orDefault<int>(
              VouchedText.constant('n'),
              Schema.integer(),
              5,
            ),
          ),
          ListOf(items: [parameter('n')]),
        ).actionInput,
        isA<ListOf>(),
      );
    });
  });

  group('a field name TEL cannot hold is refused', () {
    final long31 = 'a' * 31;
    final long65 = 'b' * 65;
    test('over ${ParameterName.maxGraphemeClusters} characters at the top', () {
      expect(
        () => withInput(
          Input.field(Field(named(long31), Schema.string())),
          text('x'),
        ),
        throwsArgumentError,
      );
      expect(
        withInput(
          Input.field(Field(named('a' * 30), Schema.string())),
          text('x'),
        ).input.schema,
        isNotNull,
      );
    });
    test(
      'over ${RecordKey.maxGraphemeClusters} characters inside an object',
      () {
        Input<Object?> nested(String name) => Input.field(
          Field(
            VouchedText.constant('at'),
            Schema.object(Input.field(Field(named(name), Schema.integer()))),
          ),
        );
        expect(() => withInput(nested(long65), text('x')), throwsArgumentError);
        expect(withInput(nested('b' * 64), text('x')).input, isNotNull);
      },
    );
    test('and read back from the wire as no tool', () {
      final good = listCaseFolder().toJson().asUncheckedMap();
      final schema = {
        'type': 'object',
        'properties': {
          long31: {'type': 'string'},
        },
        'required': <String>[],
        'additionalProperties': false,
      };
      expect(
        OneActionTool.parse(
          vouched(sent({...good, 'inputSchema': schema})),
          check: .none,
        ),
        isNull,
      );
    });
  });

  group('a schema bound past what TEL can hold is refused', () {
    Input<Object?> note(int maxLength) => Input.field(
      Field(
        VouchedText.constant('note'),
        Schema.string(maxLength: .constant(maxLength)),
      ),
    );
    Input<Object?> tags(int maxItems) => Input.field(
      Field(
        VouchedText.constant('tags'),
        Schema.list(Schema.string(), maxItems: .constant(maxItems)),
      ),
    );
    Input<Object?> nestedFields(int n) => Input.field(
      Field(
        VouchedText.constant('at'),
        Schema.object(
          Input.parse(
            vouched(
              JsonObject.of({
                'type': 'object',
                'properties': {
                  for (var i = 0; i < n; i++) 'f$i': {'type': 'integer'},
                },
                'required': <String>[],
                'additionalProperties': false,
              }),
            ),
          )!,
        ),
      ),
    );

    test('a maxLength over ${Text.maxLength} code points', () {
      expect(withInput(note(Text.maxLength), text('x')).input, isNotNull);
      expect(
        () => withInput(note(Text.maxLength + 1), text('x')),
        throwsArgumentError,
      );
    });
    test('a maxItems over ${ListValue.maxItems}, at any depth', () {
      expect(withInput(tags(ListValue.maxItems), text('x')).input, isNotNull);
      expect(
        () => withInput(tags(ListValue.maxItems + 1), text('x')),
        throwsArgumentError,
      );
      expect(
        () => withInput(
          Input.field(
            Field(
              VouchedText.constant('at'),
              Schema.object(tags(ListValue.maxItems + 1)),
            ),
          ),
          text('x'),
        ),
        throwsArgumentError,
      );
    });
    test('an object inside with over ${RecordValue.maxEntries} fields', () {
      expect(
        withInput(nestedFields(RecordValue.maxEntries), text('x')).input,
        isNotNull,
      );
      expect(
        () => withInput(nestedFields(RecordValue.maxEntries + 1), text('x')),
        throwsArgumentError,
      );
    });
    test('a floor above the ceiling TEL gives an unbounded string or list', () {
      expect(
        () => withInput(
          Input.field(
            Field(
              VouchedText.constant('note'),
              Schema.string(minLength: .constant(Text.maxLength + 1)),
            ),
          ),
          text('x'),
        ),
        throwsArgumentError,
      );
      expect(
        () => withInput(
          Input.field(
            Field(
              VouchedText.constant('tags'),
              Schema.list(
                Schema.string(),
                minItems: .constant(ListValue.maxItems + 1),
              ),
            ),
          ),
          text('x'),
        ),
        throwsArgumentError,
      );
    });
    test('a default past a ceiling, at the top or inside an object', () {
      final long = 'é' * (Text.maxLength + 1);
      expect(
        () => withInput(
          Input.field(
            Field.orDefault(
              VouchedText.constant('note'),
              Schema.string(),
              long,
            ),
          ),
          text('x'),
        ),
        throwsArgumentError,
      );
      expect(
        () => withInput(
          Input.field(
            Field(
              VouchedText.constant('at'),
              Schema.object(
                Input.field(
                  Field.orDefault(
                    VouchedText.constant('note'),
                    Schema.string(),
                    long,
                  ),
                ),
              ),
            ),
          ),
          text('x'),
        ),
        throwsArgumentError,
      );
      expect(
        withInput(
          Input.field(
            Field.orDefault(
              VouchedText.constant('note'),
              Schema.string(),
              'é' * Text.maxLength,
            ),
          ),
          parameter('note'),
        ).argumentsFor(.of({})),
        hasLength(1),
      );
    });
    test("a default past TEL's limits on a whole value", () {
      // Each string, and the list's length, is within its own ceiling; the
      // code points together are not.
      final over = List.filled(
        BoundedTree.maxCodePoints ~/ Text.maxLength + 1,
        'a' * Text.maxLength,
      );
      Input<Object?> rows(List<String> d) => Input.field(
        Field.orDefault(
          VouchedText.constant('rows'),
          Schema.list(Schema.string()),
          d,
        ),
      );
      expect(() => withInput(rows(over), text('x')), throwsArgumentError);
      final under = over.sublist(1);
      final tool = withInput(rows(under), parameter('rows'));
      expect(tool.argumentsFor(.of({})), hasLength(1));
      final wire = tool.toJson().asUncheckedMap();
      final schema = JsonObject.parse(wire['inputSchema'])!.asUncheckedMap();
      final properties = JsonObject.parse(schema['properties'])!;
      final row = JsonObject.parse(properties.raw('rows'))!.asUncheckedMap();
      expect(
        OneActionTool.parse(
          vouched(
            sent({
              ...wire,
              'inputSchema': {
                ...schema,
                'properties': {
                  'rows': {...row, 'default': over},
                },
              },
            }),
          ),
          check: .none,
        ),
        isNull,
      );
    });
    test('a choice over ${Text.maxLength} code points', () {
      final long = 'a' * (Text.maxLength + 1);
      final schema = {
        'type': 'object',
        'properties': {
          'mode': {
            'type': 'string',
            'enum': ['short', long],
          },
        },
        'required': <String>[],
        'additionalProperties': false,
      };
      final good = listCaseFolder().toJson().asUncheckedMap();
      expect(
        OneActionTool.parse(
          vouched(sent({...good, 'inputSchema': schema})),
          check: .none,
        ),
        isNull,
      );
    });
    test('and read back from the wire as no tool, even written as 20001.0', () {
      final good = listCaseFolder().toJson().asUncheckedMap();
      Map<String, Object?> withNote(Object maxLength) => {
        'type': 'object',
        'properties': {
          'note': {'type': 'string', 'maxLength': maxLength},
        },
        'required': <String>[],
        'additionalProperties': false,
      };
      OneActionTool? read(Object maxLength) => OneActionTool.parse(
        vouched(sent({...good, 'inputSchema': withNote(maxLength)})),
        check: .none,
      );
      expect(read(Text.maxLength), isNotNull);
      expect(read(Text.maxLength + 1), isNull);
      expect(read(20001.0), isNull);
    });
  });

  test("the schema the model is offered states TEL's ceilings", () {
    final tool = withInput(
      Input.fields2(
        Field(VouchedText.constant('note'), Schema.string()),
        Field(
          VouchedText.constant('tags'),
          Schema.list(Schema.string(maxLength: .constant(8))),
        ),
        (a, b) => (a, b),
      ),
      text('x'),
    );
    expect(
      jsonEncode(tool.offered.inputSchema),
      '{"additionalProperties":false,"properties":{'
      '"note":{"maxLength":${Text.maxLength},"type":"string"},'
      '"tags":{"items":{"maxLength":8,"type":"string"},'
      '"maxItems":${ListValue.maxItems},"type":"array"}},'
      '"required":["note","tags"],"type":"object"}',
    );
  });

  test('what the model is offered is the name, description and schema', () {
    final tool = listCaseFolder();
    final OfferedTool(:name, :description, :inputSchema) = tool.offered;
    expect(name, tool.name);
    expect(description, tool.description);
    expect(jsonEncode(inputSchema), jsonEncode(tool.input.schema));
  });

  group('JSON a tool never writes is not read', () {
    final good = readDocumentPart().toJson().asUncheckedMap();
    Map<String, Object?> withSteps(List<Object?> s) => {...good, 'steps': s};
    List<Object?> proposing(Object? expression) => [
      'propose',
      'fetch',
      expression,
    ];
    Map<String, Object?> ref(String name) => {
      'parameterReference': {'parameter': name},
    };
    final refused = <String, Map<String, Object?>>{
      'bound, which stage 1 dropped': {...good, 'bound': <String, Object?>{}},
      'an output schema': {...good, 'outputSchema': <String, Object?>{}},
      'no steps': {...good}..remove('steps'),
      'an empty name': {...good, 'name': ''},
      'a name with a dot': {...good, 'name': 'web.fetch'},
      'an input schema an Input never writes': {
        ...good,
        'inputSchema': {'type': 'object'},
      },
      'the Messages API spelling input_schema': {
        ...{...good}..remove('inputSchema'),
        'input_schema': good['inputSchema'],
      },
      'steps that are not a propose': withSteps(['fail', 'fetch', 'x']),
      'an action name with capitals': withSteps(['propose', 'Fetch', 'x']),
      'an action name with a space': withSteps(['propose', 'read file', 'x']),
      'a propose of two expressions': withSteps(['propose', 'fetch', 'x', 'y']),
      'a reference to a field the input lacks': withSteps(
        proposing(ref('path')),
      ),
      'an empty reference': withSteps(proposing(ref(''))),
      'an object that is no operation': withSteps(proposing({'a': 'b'})),
      'the array forms TEL replaced': withSteps(
        proposing(['record', 'a', 'x']),
      ),
      'a null': withSteps(proposing(null)),
      'a fraction': withSteps(proposing(1.5)),
      'a record with no entries key': withSteps(
        proposing({'recordOf': <String, Object?>{}}),
      ),
      'a record with an empty key': withSteps(
        proposing({
          'recordOf': {
            'entries': {'': 'x'},
          },
        }),
      ),
    };
    for (final MapEntry(key: label, value: json) in refused.entries) {
      test(
        label,
        () => expect(
          OneActionTool.parse(vouched(sent(json)), check: .none),
          isNull,
        ),
      );
    }
  });

  group('a check of the proposal', () {
    const badStored =
        '{"name":"list","description":"Lists the case folder.",'
        '"inputSchema":$schemaNone,'
        '"steps":["propose","fetch",{"recordOf":{"entries":{'
        '"origin":"ftp://a.example","path":"/v1/../admin",'
        '"account":"Cam-Bot","keep":"text"}}}]}';
    final seen = <(ActionName, Expression)>[];
    // Accepts only a literal https origin, standing in for the airlock's
    // reader of what TEL works the expression out to.
    final httpsOnly = ProposalCheck((action, input) {
      seen.add((action, input));
      return switch (input) {
        RecordOf(:final entries) => switch (entries[RecordKey.of('origin')]) {
          Literal(value: Text(:final text)) => text.startsWith('https://'),
          _ => false,
        },
        _ => false,
      };
    });
    setUp(seen.clear);

    test('refuses a stored fetch the reader refuses', () {
      expect(
        OneActionTool.parse(
          vouched(JsonObject.decode(badStored)),
          check: httpsOnly,
        ),
        isNull,
      );
      expect(seen, hasLength(1));
      expect(seen.single.$1, fetch);
    });

    test('reads a tool the reader accepts, handing it the expression', () {
      expect(
        OneActionTool.parse(
          vouched(sent(listCaseFolder().toJson())),
          check: httpsOnly,
        ),
        isNotNull,
      );
      expect(seen, [(fetch, listing)]);
    });

    test('is not asked about a proposal that refers to a parameter', () {
      expect(
        OneActionTool.parse(
          vouched(sent(readDocumentPart().toJson())),
          check: httpsOnly,
        ),
        isNotNull,
      );
      expect(seen, isEmpty);
    });

    test('none reads what the reader would refuse', () {
      expect(
        OneActionTool.parse(
          vouched(JsonObject.decode(badStored)),
          check: .none,
        ),
        isNotNull,
      );
    });
  });
}
