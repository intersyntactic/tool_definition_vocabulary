import 'dart:convert';

import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart';
import 'package:is_tool_expression_vocabulary/is_tool_expression_vocabulary.dart';
import 'package:test/test.dart';

/// [json] as it arrives over the wire.
JsonObject sent(Object? json) => .decode(jsonEncode(json));

Expression text(String s) => Literal(Text(s));
Expression parameter(String name) =>
    ParameterReference(parameter: ParameterName.of(name));
Expression record(Map<String, Expression> entries) => RecordOf(
  entries: {for (final e in entries.entries) RecordKey.of(e.key): e.value},
);

void main() {
  final fetch = AirlockProgramName.parse('fetch')!;
  final listing = record({
    'origin': text('https://graph.microsoft.com'),
    'path': text('/v1.0/drives/b!xyz/items/01abc/children'),
    'signIn': text('cam-bot'),
    'keep': text('text'),
  });
  OneActionTool listCaseFolder() => .of(
    name: ToolName.of('list'),
    description: 'Lists the case folder.',
    input: Input.none,
    program: fetch,
    programInput: listing,
  );

  final readPart = Input.fields2(
    Field('document', Schema.string()),
    Field('handle', Schema.string()),
    (document, handle) => (document, handle),
  );
  OneActionTool readDocumentPart() => .of(
    name: ToolName.of('read_document_part'),
    description: 'Reads one part of a fetched Word document.',
    input: readPart,
    program: AirlockProgramName.parse('read-document-part')!,
    programInput: record({
      'document': parameter('document'),
      'part': Lower(text: parameter('handle')),
    }),
  );

  OneActionTool withInput(Input<Object?> input, Expression programInput) => .of(
    name: ToolName.of('t'),
    description: 'd',
    input: input,
    program: fetch,
    programInput: programInput,
  );

  const schemaNone =
      '{"type":"object","properties":{},"required":[],'
      '"additionalProperties":false}';

  test("steps are one propose of a program and TEL's expression", () {
    expect(
      jsonEncode(listCaseFolder().toJson()),
      '{"name":"list","description":"Lists the case folder.",'
      '"inputSchema":$schemaNone,'
      '"steps":["propose","fetch",{"recordOf":{"entries":{'
      '"origin":"https://graph.microsoft.com",'
      '"path":"/v1.0/drives/b!xyz/items/01abc/children",'
      '"signIn":"cam-bot","keep":"text"}}}]}',
    );
  });

  test('a tool read back from the wire is the same tool', () {
    for (final tool in [listCaseFolder(), readDocumentPart()]) {
      final wire = tool.toJson();
      final read = OneActionTool.parse(sent(wire), check: .none);
      expect(read, isNotNull);
      expect(read!.programInput, tool.programInput);
      expect(jsonEncode(read.toJson()), jsonEncode(wire));
    }
  });

  group("a call's arguments", () {
    final tool = OneActionTool.parse(
      sent(readDocumentPart().toJson()),
      check: .none,
    )!;

    test('are its fields as TEL values, under their names', () {
      expect(
        tool.argumentsFor(sent({'document': 'toolu_01', 'handle': 'C3'})),
        {
          ParameterName.of('document'): const Text('toolu_01'),
          ParameterName.of('handle'): const Text('C3'),
        },
      );
    });

    test('include a default the call left out', () {
      final withDefault = withInput(
        Input.field(Field.orDefault<int>('n', Schema.integer(), 5)),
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
            'at',
            Schema.object(Input.field(Field('line', Schema.integer()))),
          ),
          Field('tags', Schema.list(Schema.string())),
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
          ParameterName.of('tags'): ListValue([const Text('a')]),
        },
      );
    });

    test('hold a list of any length, as TEL values have no cap', () {
      final tags = withInput(
        Input.field(Field('tags', Schema.list(Schema.string()))),
        parameter('tags'),
      );
      final many = [for (var i = 0; i < 101; i++) '$i'];
      expect(tags.argumentsFor(sent({'tags': many})), {
        ParameterName.of('tags'): ListValue([for (final s in many) Text(s)]),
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
    final optional = Input.field(Field.optional('n', Schema.string()));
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
          Input.field(Field.orDefault<int>('n', Schema.integer(), 5)),
          ListOf(items: [parameter('n')]),
        ).programInput,
        isA<ListOf>(),
      );
    });
  });

  group('a field name TEL cannot hold is refused', () {
    final long31 = 'a' * 31;
    final long65 = 'b' * 65;
    test('over 30 code points at the top', () {
      expect(
        () => withInput(Input.field(Field(long31, Schema.string())), text('x')),
        throwsArgumentError,
      );
      expect(
        withInput(
          Input.field(Field('a' * 30, Schema.string())),
          text('x'),
        ).input.schema,
        isNotNull,
      );
    });
    test('over ${RecordKey.maxLength} code points inside an object', () {
      Input<Object?> nested(String name) => Input.field(
        Field('at', Schema.object(Input.field(Field(name, Schema.integer())))),
      );
      expect(() => withInput(nested(long65), text('x')), throwsArgumentError);
      expect(withInput(nested('b' * 64), text('x')).input, isNotNull);
    });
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
          sent({...good, 'inputSchema': schema}),
          check: .none,
        ),
        isNull,
      );
    });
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
      'a program name with capitals': withSteps(['propose', 'Fetch', 'x']),
      'a program name with a space': withSteps(['propose', 'read file', 'x']),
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
        () => expect(OneActionTool.parse(sent(json), check: .none), isNull),
      );
    }
  });

  group('a check of the proposal', () {
    const badStored =
        '{"name":"list","description":"Lists the case folder.",'
        '"inputSchema":$schemaNone,'
        '"steps":["propose","fetch",{"recordOf":{"entries":{'
        '"origin":"ftp://a.example","path":"/v1/../admin",'
        '"signIn":"Cam-Bot","keep":"text"}}}]}';
    final seen = <(AirlockProgramName, Expression)>[];
    // Accepts only a literal https origin, standing in for the airlock's
    // reader of what TEL works the expression out to.
    final httpsOnly = ProposalCheck((program, input) {
      seen.add((program, input));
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
      expect(OneActionTool.parse(.decode(badStored), check: httpsOnly), isNull);
      expect(seen, hasLength(1));
      expect(seen.single.$1, fetch);
    });

    test('reads a tool the reader accepts, handing it the expression', () {
      expect(
        OneActionTool.parse(sent(listCaseFolder().toJson()), check: httpsOnly),
        isNotNull,
      );
      expect(seen, [(fetch, listing)]);
    });

    test('is not asked about a proposal that refers to a parameter', () {
      expect(
        OneActionTool.parse(
          sent(readDocumentPart().toJson()),
          check: httpsOnly,
        ),
        isNotNull,
      );
      expect(seen, isEmpty);
    });

    test('none reads what the reader would refuse', () {
      expect(OneActionTool.parse(.decode(badStored), check: .none), isNotNull);
    });
  });
}
