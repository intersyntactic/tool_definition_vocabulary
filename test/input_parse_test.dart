import 'dart:convert';

import 'package:test/test.dart';
import 'package:checked_json/checked_json.dart';
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart';

enum Mode { list, stage }

/// What reading [json] with [input] comes to: `ok`, or the field it refused
/// and what that field should have been.
Object? outcome<I>(Input<I> input, JsonObject json) {
  try {
    input.read(json);
    return 'ok';
  } on JsonFieldException catch (e) {
    return ('${e.path}', e.wanted);
  }
}

/// [schema] as it arrives over the wire.
JsonObject sent(JsonObject schema) => .decode(jsonEncode(schema));

/// [json], which the test wrote, vouched for as a caller that knows its
/// author vouches for it.
VouchedJsonValue vouched(Object? json) =>
    .notWrittenBySender(JsonValue.parse(json));

void main() {
  // Every kind of Schema and Field this library makes, nested where it nests.
  final everything = Input.fields8(
    Field(
      VouchedText.constant('name'),
      .string(minLength: .constant(1), maxLength: .constant(4)),
      description: 'A name.',
    ),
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
      .list(
        .integer(minimum: .constant(1)),
        minItems: .constant(1),
        maxItems: .constant(2),
      ),
    ),
    Field(
      VouchedText.constant('at'),
      .object(
        .fields2(
          Field(VouchedText.constant('line'), .integer()),
          Field.optional(
            VouchedText.constant('tags'),
            .list(.string(maxLength: .constant(2))),
          ),
          (a, b) => (a, b),
        ),
      ),
    ),
    Field.orDefault(
      VouchedText.constant('modes'),
      .list(.choice(Mode.values)),
      const [Mode.stage],
    ),
    (a, b, c, d, e, f, g, h) => (a, b, c, d, e, f, g, h),
  );
  final listOfObjects = Input.field(
    Field.optional(
      VouchedText.constant('rows'),
      .list(
        .object(.field(Field(VouchedText.constant('id'), .string()))),
        maxItems: .constant(2),
      ),
    ),
  );

  const good = <String, Object?>{
    'name': 'ab',
    'mode': 'list',
    'hunks': [1],
    'at': {'line': 3},
  };
  final everythingCases = <Map<String, Object?>>[
    good,
    {...good, 'context': 0, 'limit': 1, 'dry': false, 'modes': <Object?>[]},
    {...good, 'context': 2.0, 'limit': 7},
    {
      ...good,
      'at': {
        'line': 1,
        'tags': ['ab', 'c'],
      },
    },
    {...good, 'name': ''},
    {...good, 'name': 'abcde'},
    {...good, 'name': 'abcd'},
    {...good, 'name': 3},
    {...good, 'context': 4},
    {...good, 'context': -1},
    {...good, 'context': 1.5},
    {...good, 'limit': 0},
    {...good, 'limit': 1.5},
    {...good, 'dry': 'yes'},
    {...good, 'mode': 'other'},
    {...good, 'mode': null},
    {...good, 'hunks': <Object?>[]},
    {
      ...good,
      'hunks': [1, 2, 3],
    },
    {
      ...good,
      'hunks': [1, 0],
    },
    {...good, 'hunks': 'x'},
    {...good, 'at': 'x'},
    {...good, 'at': <String, Object?>{}},
    {
      ...good,
      'at': {'line': 1, 'col': 2},
    },
    {
      ...good,
      'at': {
        'line': 1,
        'tags': ['abc'],
      },
    },
    {
      ...good,
      'modes': ['list', 'x'],
    },
    {...good, 'extra': 1},
    {'mode': 'x', 'name': ''},
    {'dry': 'x', 'context': 9, 'name': ''},
    <String, Object?>{},
  ];
  final listOfObjectsCases = <Map<String, Object?>>[
    {},
    {'rows': <Object?>[]},
    {
      'rows': [
        {'id': 'a'},
        {'id': 'b'},
      ],
    },
    {
      'rows': [
        {'id': 'a'},
        {'id': 3},
      ],
    },
    {
      'rows': [
        {'id': 'a'},
        {'id': 'b'},
        {'id': 'c'},
      ],
    },
    {
      'rows': [
        {'id': 'a', 'x': 1},
      ],
    },
  ];

  group('a parsed schema reads as the Input that wrote it', () {
    for (final (label, input, cases) in [
      ('every kind of field', everything, everythingCases),
      ('a list of objects', listOfObjects, listOfObjectsCases),
      (
        'no fields',
        Input.none,
        [
          <String, Object?>{},
          {'x': 1},
        ],
      ),
    ]) {
      test(label, () {
        final parsed = Input.parse(vouched(sent(input.schema)));
        expect(parsed, isNotNull);
        expect(jsonEncode(parsed!.schema), jsonEncode(input.schema));
        for (final c in cases) {
          final json = JsonObject.of(c);
          expect(outcome(parsed, json), outcome(input, json), reason: '$c');
        }
      });
    }
  });

  test('a parsed input is read as JSON, defaults in, absent optionals out', () {
    final parsed = Input.parse(vouched(sent(everything.schema)))!;
    expect(parsed.read(.of({...good, 'context': 2.0, 'dry': null})), {
      'name': 'ab',
      'context': 2,
      'mode': 'list',
      'hunks': [1],
      'at': {'line': 3},
      'modes': ['stage'],
    });
  });

  group('a schema an Input never writes is not read', () {
    final base = {
      'type': 'object',
      'properties': {
        'n': {'type': 'integer', 'minimum': 1, 'default': 2},
      },
      'required': <Object?>[],
      'additionalProperties': false,
    };
    Map<String, Object?> withN(Map<String, Object?> n) => {
      ...base,
      'properties': {'n': n},
    };
    final refused = <String, Map<String, Object?>>{
      'additional properties allowed': {...base, 'additionalProperties': true},
      'no additionalProperties': {...base}..remove('additionalProperties'),
      'no required': {...base}..remove('required'),
      'an unknown top-level key': {...base, r'$schema': 'x'},
      'a fractional number, which TEL has no value for': withN({
        'type': 'number',
      }),
      'a negative minLength': withN({'type': 'string', 'minLength': -1}),
      'minLength above maxLength': withN({
        'type': 'string',
        'minLength': 3,
        'maxLength': 2,
      }),
      'minimum above maximum': withN({
        'type': 'integer',
        'minimum': 3,
        'maximum': 2,
      }),
      'minItems above maxItems': withN({
        'type': 'array',
        'items': {'type': 'string'},
        'minItems': 3,
        'maxItems': 2,
      }),
      'an enum of no values': withN({'type': 'string', 'enum': <String>[]}),
      'a negative maxItems': withN({
        'type': 'array',
        'items': {'type': 'string'},
        'maxItems': -1,
      }),
      'not an object': {...base, 'type': 'array'},
      'a required name with no property': {
        ...base,
        'required': ['m'],
      },
      'a name required twice': withN({'type': 'string'})
        ..['required'] = ['n', 'n'],
      'required with a default': {
        ...base,
        'required': ['n'],
      },
      'a default outside the schema': withN({
        'type': 'integer',
        'minimum': 1,
        'default': 0,
      }),
      'a default on an object': withN({
        'type': 'object',
        'properties': <String, Object?>{},
        'required': <Object?>[],
        'additionalProperties': false,
        'default': <String, Object?>{},
      }),
      'a default on a list of objects': withN({
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': <String, Object?>{},
          'required': <Object?>[],
          'additionalProperties': false,
        },
        'default': <Object?>[],
      }),
      'a null default': withN({'type': 'string', 'default': null}),
      'a description that is not a string': withN({
        'type': 'string',
        'description': 3,
      }),
      'a description on list items': withN({
        'type': 'array',
        'items': {'type': 'string', 'description': 'x'},
      }),
      'a fractional integer bound': withN({'type': 'integer', 'minimum': 1.5}),
      'a string bound': withN({'type': 'string', 'maxLength': '3'}),
      'a constraint of another type': withN({'type': 'string', 'minimum': 1}),
      'a length bound on a choice': withN({
        'type': 'string',
        'enum': ['a'],
        'minLength': 1,
      }),
      'a choice that is not strings': withN({
        'type': 'string',
        'enum': [1],
      }),
      'a pattern': withN({'type': 'string', 'pattern': 'x'}),
      'a union type': withN({
        'type': ['string', 'null'],
      }),
      'no type': withN({
        'enum': ['a'],
      }),
      'a null type': withN({'type': 'null'}),
      'a list with no items': withN({'type': 'array'}),
      'a nested object that allows more': withN({
        'type': 'object',
        'properties': <String, Object?>{},
        'required': <Object?>[],
        'additionalProperties': true,
      }),
    };
    test('the base case is read', () {
      expect(Input.parse(vouched(JsonObject.of(base))), isNotNull);
    });
    for (final MapEntry(key: label, value: schema) in refused.entries) {
      test(
        label,
        () => expect(Input.parse(vouched(sent(JsonObject.of(schema)))), isNull),
      );
    }
  });

  test(
    'a default its own schema refuses is refused when the field is made',
    () {
      expect(
        () => Field.orDefault(
          VouchedText.constant('n'),
          .integer(minimum: .constant(1)),
          0,
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'is not an integer of at least 1',
          ),
        ),
      );
    },
  );

  test('a choice keeps its choices, though the list it came from changes', () {
    final given = [Mode.list];
    final input = Input.field(
      Field(VouchedText.constant('mode'), Schema.choice(given)),
    );
    given.add(Mode.stage);
    expect(outcome(input, .of({'mode': 'stage'})), ('mode', 'one of "list"'));
  });

  test('a refusal escapes the names and choices it lists, and names a key '
      'the schema lacks by its position', () {
    final schema = JsonObject.of({
      'type': 'object',
      'properties': {
        'a\nb': {
          'type': 'string',
          'enum': ['x\ty'],
        },
      },
      'required': <String>[],
      'additionalProperties': false,
    });
    final input = Input.parse(vouched(schema))!;
    expect(outcome(input, .of({'c': 1})), ('{0}', r'one of "a\u000ab"'));
    expect(outcome(input, .of({'a\nb': 'z'})), (
      r'"a\u000ab"',
      r'one of "x\u0009y"',
    ));
  });

  group('a default whose type is inferred wider than its schema', () {
    test('is read from an integer schema', () {
      final input = Input.field(
        Field.orDefault(VouchedText.constant('n'), Schema.integer(), 5),
      );
      expect(input.read(.of({})), 5);
      expect(input.schema['properties'], {
        'n': {'type': 'integer', 'default': 5},
      });
    });

    test('is written as a choice names it', () {
      final input = Input.field(
        Field.orDefault(
          VouchedText.constant('mode'),
          Schema.choice(Mode.values),
          Mode.stage,
        ),
      );
      expect(input.read(.of({})), Mode.stage);
      expect(input.schema['properties'], {
        'mode': {
          'type': 'string',
          'enum': ['list', 'stage'],
          'default': 'stage',
        },
      });
    });

    test('is written item by item for a list', () {
      final input = Input.field(
        Field.orDefault(
          VouchedText.constant('modes'),
          Schema.list(Schema.choice(Mode.values)),
          [Mode.list],
        ),
      );
      expect(input.read(.of({})), [Mode.list]);
    });

    test('is kept as made, though the list it came from changes', () {
      final given = [1];
      final input = Input.field(
        Field.orDefault(
          VouchedText.constant('n'),
          Schema.list(Schema.integer(), maxItems: .constant(1)),
          given,
        ),
      );
      given.add(2);
      expect(input.read(.of({})), [1]);
    });

    test('is refused when it is not the schema\'s type', () {
      expect(
        () => Field.orDefault<Object?>(
          VouchedText.constant('n'),
          Schema.integer(),
          'five',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'is not an integer',
          ),
        ),
      );
    });
  });

  group('a whole number past 2^53 - 1', () {
    const past = 9007199254740992;
    test('is refused when read', () {
      expect(
        () =>
            Input.field(Field(VouchedText.constant('n'), .integer()))
                .read(.of({'n': past})),
        throwsA(isA<JsonFieldException>()),
      );
    });
    test('is refused as a default or a bound when the field is made', () {
      expect(
        () => Field.orDefault(VouchedText.constant('n'), .integer(), past),
        throwsArgumentError,
      );
      expect(
        () => Schema.integer(maximum: .constant(past)),
        throwsArgumentError,
      );
      expect(
        () => Schema.integer(minimum: .constant(-past)),
        throwsArgumentError,
      );
    });
    test('is no bound a schema is read with', () {
      final schema = JsonObject.of({
        'type': 'object',
        'properties': {
          // checked_json refuses 2^53 itself, so past it means 1e21 up.
          'n': {'type': 'integer', 'maximum': 1e21},
        },
        'required': <String>[],
        'additionalProperties': false,
      });
      expect(Input.parse(vouched(schema)), isNull);
    });
  });

  test('a count past 2^53 - 1, which no reader reads back, is refused', () {
    expect(
      () => Schema.string(maxLength: .constant(1 << 60)),
      throwsArgumentError,
    );
    expect(
      () => Schema.list(Schema.string(), minItems: .constant(1 << 60)),
      throwsArgumentError,
    );
    final schema = JsonObject.of({
      'type': 'object',
      'properties': {
        'n': {'type': 'string', 'maxLength': 1e21},
      },
      'required': <String>[],
      'additionalProperties': false,
    });
    expect(Input.parse(vouched(schema)), isNull);
  });

  test('a schema no value can meet is refused when made', () {
    expect(
      () => Schema.string(minLength: .constant(3), maxLength: .constant(2)),
      throwsArgumentError,
    );
    expect(
      () => Schema.integer(minimum: .constant(3), maximum: .constant(2)),
      throwsArgumentError,
    );
    expect(
      () => Schema.list(
        Schema.string(),
        minItems: .constant(3),
        maxItems: .constant(2),
      ),
      throwsArgumentError,
    );
    expect(() => Schema.choice(<Mode>[]), throwsArgumentError);
    expect(
      Schema.integer(minimum: .constant(2), maximum: .constant(2)),
      isNotNull,
    );
  });

  test('a bound given as a double, even a whole one, is refused when made', () {
    expect(
      () => Schema.integer(maximum: const VouchedNumber.constant(3.0)),
      throwsArgumentError,
    );
    expect(
      () => Schema.string(maxLength: const VouchedNumber.constant(2.0)),
      throwsArgumentError,
    );
  });

  test('a negative length or item count is refused when made', () {
    expect(() => Schema.string(minLength: .constant(-1)), throwsArgumentError);
    expect(
      () => Schema.list(Schema.string(), maxItems: .constant(-1)),
      throwsArgumentError,
    );
  });
}
