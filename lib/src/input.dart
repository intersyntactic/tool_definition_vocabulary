import 'package:checked_json/checked_json.dart';
import 'package:is_tool_expression_vocabulary/is_tool_expression_vocabulary.dart'
    show WholeNumber;

/// What a tool takes: the JSON Schema that tells the model the object to
/// send, and the reader that turns the object it sent into an [I].
///
/// One description, so the two cannot disagree. A field the schema names is
/// the field the reader reads, a constraint the schema shows the model is the
/// one the reader checks, and a field the schema does not name is refused
/// (`additionalProperties: false`), so the model learns a tool's rules from
/// its schema rather than by being refused.
///
/// Made from [Field]s by [field], [none] and [fields2] to [fields8], each
/// handing the fields' values, in order, to a function that makes the [I].
/// Dart has no type for "any number of fields", so the count is in the name.
final class Input<I> {
  Input._(List<Field<Object?>> fields, this._make)
    : _fields = List.unmodifiable(fields) {
    final names = <String>{};
    for (final f in _fields) {
      if (!names.add(f.name)) {
        throw ArgumentError.value(f.name, 'fields', 'is named twice');
      }
    }
  }

  final List<Field<Object?>> _fields;

  /// Makes the [I], reading each field with `read`, which gives back a
  /// field's value at the field's own type, so no value is cast.
  final I Function(T Function<T>(Field<T> field) read) _make;

  /// The JSON Schema of the object, built from the fields.
  late final JsonObject schema = JsonObject.of(_schema());

  /// [schema], vouched for: each field's name, choices and bounds were
  /// vouched for when the field was made, and its descriptions and defaults
  /// are the module's or the operator's. A description or default must
  /// never be text a model wrote.
  late final VouchedJsonValue vouchedSchema =
      VouchedJsonValue.notWrittenBySender(schema);

  Map<String, Object?> _schema() => {
    'type': 'object',
    'properties': {for (final f in _fields) f.name: f._property},
    // Sorted, as checked_json sorts `properties`, so a schema read back
    // writes the same JSON however its fields were ordered.
    'required': [
      for (final f in _fields)
        if (f._presence == _Presence.required) f.name,
    ]..sort(),
    'additionalProperties': false,
  };

  /// The names of the fields every read gives a value for: the required
  /// ones and the ones with a default.
  late final Set<String> namesAlwaysRead = Set.unmodifiable({
    for (final f in _fields)
      if (f._presence != _Presence.optional) f.name,
  });

  /// [input] as an [I]. A [JsonFieldException] naming the first field that
  /// is missing, of the wrong kind, outside its constraints, or not one of
  /// this input's fields.
  I read(JsonObject input) => _readAt(input, input.path);

  I _readAt(JsonObject json, FieldPath at) {
    // A key the sender wrote that no field has is named by its position, so
    // the refusal repeats nothing the sender wrote.
    for (final (i, k) in json.keys.indexed) {
      if (!_fields.any((f) => f.name == k)) {
        throw JsonFieldException.at(
          at.position(i),
          _fields.isEmpty
              ? const WantedPhrase('a field here, which takes none')
              : WantedPhrase.oneOf(
                  [for (final f in _fields) f._name]
                    ..sort((a, b) => a.text.compareTo(b.text)),
                ),
        );
      }
    }
    // Read in name order, so an input read back from its schema, whose
    // fields come in that order, refuses the same field first.
    final values = {
      for (final f in _byName) f: f._readIn(json, at.vouched(f._name)),
    };
    // cast-ok: the value under f was read by f, a Field<T>.
    return _make(<T>(Field<T> f) => values[f] as T);
  }

  late final List<Field<Object?>> _byName = [..._fields]
    ..sort((a, b) => a.name.compareTo(b.name));

  /// The input [schema] describes, if it is one an [Input] writes; null for
  /// any other schema, rather than a reading of it.
  ///
  /// Read as an object holding each field's value as JSON: a default in
  /// place of an absent field, and nothing for an absent optional one. It
  /// accepts and refuses what the [Input] that wrote [schema] does, and names
  /// the same field when it refuses.
  ///
  /// [vouched] is the caller's claim that whoever sends the values it checks
  /// wrote none of the schema, so a refusal may name its fields and choices.
  static Input<JsonObject>? parse(VouchedJsonValue vouched) {
    final schema = _object(vouched);
    if (schema == null) return null;
    if (!_only(schema, const {
          'type',
          'properties',
          'required',
          'additionalProperties',
        }) ||
        _JsonType.of(schema) != _JsonType.object ||
        schema.raw('additionalProperties') != false) {
      return null;
    }
    final properties = JsonObject.parse(schema.raw('properties'));
    final required = switch (schema.raw('required')) {
      final List<Object?> l => l,
      _ => null,
    };
    if (properties == null || required == null) return null;
    final requiredNames = <String>{};
    for (final name in required) {
      if (name is! String || !properties.has(name)) return null;
      if (!requiredNames.add(name)) return null;
    }
    final fields = <Field<Object?>>[];
    for (final (:key, :value) in vouched.field('properties').fields()) {
      final field = Field._parse(
        key,
        value,
        required: requiredNames.contains(key.text),
      );
      if (field == null) return null;
      fields.add(field);
    }
    return Input._(
      fields,
      (read) => JsonObject.of({for (final f in fields) f.name: ?read(f)}),
    );
  }

  /// The input [schema] describes, read as [parse] reads it after every
  /// string without choices is given a `maxLength` of [mostCodePoints] and
  /// every list a `maxItems` of [mostItems] where it states none. Null when
  /// [parse] would be, when a bound it states is past these, when a choice
  /// is longer than [mostCodePoints], or when an object inside it has more
  /// than [mostFieldsInside] fields. So a floor above a ceiling, or a default
  /// the ceilings refuse, is refused as [parse] refuses either.
  static Input<JsonObject>? parseWithin(
    VouchedJsonValue vouched, {
    required int mostCodePoints,
    required int mostItems,
    required int mostFieldsInside,
  }) {
    var fits = true;
    // A ceiling as [schema] states it, or [most] when it states none; [fits]
    // turns false for one past [most].
    int ceiling(JsonObject o, String key, int most) {
      if (!o.has(key)) return most;
      final stated = wholeNumber(o.raw(key));
      if (stated == null || stated > most) fits = false;
      return stated ?? most;
    }

    Object? capped(Object? node, {required bool inside}) {
      final o = JsonObject.parse(node);
      if (o == null) return node;
      final copy = {for (final k in o.keys) k: o.raw(k)};
      switch (_JsonType.of(o)) {
        case _JsonType.string when o.has('enum'):
          if (o.raw('enum') case final List<Object?> choices
              when choices.any(
                (c) => c is String && c.runes.length > mostCodePoints,
              )) {
            fits = false;
          }
        case _JsonType.string:
          copy['maxLength'] = ceiling(o, 'maxLength', mostCodePoints);
        case _JsonType.array:
          copy['maxItems'] = ceiling(o, 'maxItems', mostItems);
          if (o.has('items')) {
            copy['items'] = capped(o.raw('items'), inside: true);
          }
        case _JsonType.object:
          if (JsonObject.parse(o.raw('properties')) case final properties?) {
            if (inside && properties.length > mostFieldsInside) fits = false;
            copy['properties'] = {
              for (final name in properties.keys)
                name: capped(properties.raw(name), inside: true),
            };
          }
        case _JsonType.integer || _JsonType.boolean || null:
          break;
      }
      return copy;
    }

    final schema = _object(vouched);
    if (schema == null) return null;
    final within = JsonObject.parse(
      capped(schema.asUncheckedMap(), inside: false),
    );
    // Still vouched for: every key and string in it is [vouched]'s, and what
    // the copy adds is numbers.
    return fits && within != null ? parse(_stillVouched(within)) : null;
  }

  /// An object with no fields, for a tool that takes nothing.
  static final none = Input<()>._(const [], (_) => ());

  /// One field, whose value is the input.
  static Input<A> field<A>(Field<A> a) => Input._([a], (read) => read(a));

  static Input<I> fields2<A, B, I>(
    Field<A> a,
    Field<B> b,
    I Function(A, B) make,
  ) => Input._([a, b], (read) => make(read(a), read(b)));

  static Input<I> fields3<A, B, C, I>(
    Field<A> a,
    Field<B> b,
    Field<C> c,
    I Function(A, B, C) make,
  ) => Input._([a, b, c], (read) => make(read(a), read(b), read(c)));

  static Input<I> fields4<A, B, C, D, I>(
    Field<A> a,
    Field<B> b,
    Field<C> c,
    Field<D> d,
    I Function(A, B, C, D) make,
  ) =>
      Input._([a, b, c, d], (read) => make(read(a), read(b), read(c), read(d)));

  static Input<I> fields5<A, B, C, D, E, I>(
    Field<A> a,
    Field<B> b,
    Field<C> c,
    Field<D> d,
    Field<E> e,
    I Function(A, B, C, D, E) make,
  ) => Input._([
    a,
    b,
    c,
    d,
    e,
  ], (read) => make(read(a), read(b), read(c), read(d), read(e)));

  static Input<I> fields6<A, B, C, D, E, F, I>(
    Field<A> a,
    Field<B> b,
    Field<C> c,
    Field<D> d,
    Field<E> e,
    Field<F> f,
    I Function(A, B, C, D, E, F) make,
  ) => Input._([
    a,
    b,
    c,
    d,
    e,
    f,
  ], (read) => make(read(a), read(b), read(c), read(d), read(e), read(f)));

  static Input<I> fields7<A, B, C, D, E, F, G, I>(
    Field<A> a,
    Field<B> b,
    Field<C> c,
    Field<D> d,
    Field<E> e,
    Field<F> f,
    Field<G> g,
    I Function(A, B, C, D, E, F, G) make,
  ) => Input._(
    [a, b, c, d, e, f, g],
    (read) =>
        make(read(a), read(b), read(c), read(d), read(e), read(f), read(g)),
  );

  static Input<I> fields8<A, B, C, D, E, F, G, H, I>(
    Field<A> a,
    Field<B> b,
    Field<C> c,
    Field<D> d,
    Field<E> e,
    Field<F> f,
    Field<G> g,
    Field<H> h,
    I Function(A, B, C, D, E, F, G, H) make,
  ) => Input._(
    [a, b, c, d, e, f, g, h],
    (read) => make(
      read(a),
      read(b),
      read(c),
      read(d),
      read(e),
      read(f),
      read(g),
      read(h),
    ),
  );
}

/// One field of an object: its name, the [Schema] of its value, and what the
/// model is told about it.
///
/// Required as made by the constructor. [Field.optional] reads an absent or
/// null field as null; [Field.orDefault] reads it as a value the schema also
/// shows the model.
final class Field<T> {
  /// A required field, named [name], which is written in the code
  /// (`VouchedText.constant('query')`) or read from a vouched schema, so a
  /// refusal may name it.
  Field(VouchedText name, Schema<T> schema, {String? description})
    : _name = name,
      _property = {...schema._json, 'description': ?description},
      _presence = _Presence.required,
      _readPresent = schema._read,
      _readAbsent = ((at) => throw JsonFieldException.at(at, schema._wanted));

  Field._(
    this._name,
    this._property,
    this._presence,
    this._readPresent,
    this._readAbsent,
  );

  /// A field the model may leave out, read as null when it does.
  static Field<T?> optional<T>(
    VouchedText name,
    Schema<T> schema, {
    String? description,
  }) => Field._(
    name,
    {...schema._json, 'description': ?description},
    _Presence.optional,
    schema._read,
    (_) => null,
  );

  /// A field the model may leave out, read as [value] when it does. The
  /// schema shows the model [value] as the field's `default`, which must be a
  /// value [schema] accepts.
  static Field<T> orDefault<T>(
    VouchedText name,
    Schema<T> schema,
    T value, {
    String? description,
  }) {
    final write =
        schema._write ??
        (throw ArgumentError.value(
          name.text,
          'name',
          'is an object, which has no JSON form for a default',
        ));
    // The default is kept as the schema reads it back, not as passed, so a
    // list the caller still holds cannot change it afterwards.
    final Object? json;
    final T read;
    try {
      json = write(value, _fieldNamed(name));
      read = schema._read(json, _fieldNamed(name));
    } on JsonFieldException catch (e) {
      throw ArgumentError.value(value, 'value', 'is not ${e.wanted}');
    }
    return Field._(
      name,
      {...schema._json, 'description': ?description, 'default': json},
      _Presence.defaulted,
      schema._read,
      (_) => read,
    );
  }

  final VouchedText _name;

  /// The field's name, as the schema writes it.
  String get name => _name.text;

  final Map<String, Object?> _property;
  final _Presence _presence;
  final T Function(Object? value, FieldPath at) _readPresent;
  final T Function(FieldPath at) _readAbsent;

  T _readIn(JsonObject json, FieldPath at) => switch (json.raw(name)) {
    null => _readAbsent(at),
    final value => _readPresent(value, at),
  };

  /// The field [property] describes, as [Field], [Field.optional] or
  /// [Field.orDefault] writes it; null for any other property.
  static Field<Object?>? _parse(
    VouchedText name,
    VouchedJsonValue vouched, {
    required bool required,
  }) {
    final json = _object(vouched);
    if (json == null) return null;
    if (json.has('description') && json.raw('description') is! String) {
      return null;
    }
    final description = json.stringOrNull('description');
    final schema = Schema._parse(
      _stillVouched(json.without(const ['description', 'default'])),
    );
    if (schema == null) return null;
    if (!json.has('default')) {
      return required
          ? Field(name, schema, description: description)
          : Field.optional<Object?>(name, schema, description: description);
    }
    if (required || schema._write == null) return null;
    final Object? value;
    try {
      value = schema._read(json.raw('default'), _fieldNamed(name));
    } on JsonFieldException {
      return null;
    }
    return Field.orDefault(name, schema, value, description: description);
  }
}

/// One JSON value: the JSON Schema that describes it and the reader that
/// turns such a value into a [T].
///
/// Made only by its static methods, each named for its JSON Schema type and
/// taking JSON Schema's own names for its constraints, which the reader
/// checks as well.
final class Schema<T> {
  Schema._(
    this._json,
    this._wanted,
    this._read,
    Object? Function(T value, FieldPath at)? write,
  ) : _write = write == null
          ? null
          : ((value, at) => value is T
                ? write(value, at)
                : throw JsonFieldException.at(at, _wanted));

  final Map<String, Object?> _json;

  /// What a value must be, as a phrase: `an integer of at least 1`.
  final WantedPhrase _wanted;
  final T Function(Object? value, FieldPath at) _read;

  /// The value as JSON, for a default; null for an object, which has none.
  /// It takes any value and refuses one that is not a [T], so a schema seen
  /// as a `Schema<Object?>` can still be asked for it.
  final Object? Function(Object? value, FieldPath at)? _write;

  /// A string, [minLength] to [maxLength] code points long. An [ArgumentError]
  /// for a negative bound, which JSON Schema has no meaning for.
  static Schema<String> string({
    VouchedNumber? minLength,
    VouchedNumber? maxLength,
  }) {
    final wanted = WantedPhrase.stringOfCodePoints(minLength, maxLength);
    return _string(
      _count(minLength, 'minLength'),
      _count(maxLength, 'maxLength'),
      wanted,
    );
  }

  static Schema<String> _string(
    int? minLength,
    int? maxLength,
    WantedPhrase wanted,
  ) {
    _ordered(minLength, maxLength, 'maxLength');
    return Schema._(
      {'type': 'string', 'minLength': ?minLength, 'maxLength': ?maxLength},
      wanted,
      (v, at) => switch (v) {
        final String s when _within(s.runes.length, minLength, maxLength) => s,
        _ => throw JsonFieldException.at(at, wanted),
      },
      (s, _) => s,
    );
  }

  /// A whole number from [minimum] to [maximum], as [wholeNumber] reads one,
  /// and never past ±[WholeNumber.max], the most every platform and TEL hold
  /// exactly. An [ArgumentError] for a bound past it.
  static Schema<int> integer({VouchedNumber? minimum, VouchedNumber? maximum}) {
    final wanted = WantedPhrase.integerFrom(minimum, maximum);
    return _integer(
      _whole(minimum, 'minimum'),
      _whole(maximum, 'maximum'),
      wanted,
    );
  }

  static Schema<int> _integer(int? minimum, int? maximum, WantedPhrase wanted) {
    _ordered(minimum, maximum, 'maximum');
    return Schema._(
      {'type': 'integer', 'minimum': ?minimum, 'maximum': ?maximum},
      wanted,
      (v, at) => switch (wholeNumber(v)) {
        final n?
            when _within(n, -WholeNumber.max, WholeNumber.max) &&
                _within(n, minimum, maximum) =>
          n,
        _ => throw JsonFieldException.at(at, wanted),
      },
      (n, _) => n,
    );
  }

  static Schema<bool> boolean() => Schema._(
    {'type': 'boolean'},
    _trueOrFalse,
    (v, at) => switch (v) {
      final bool b => b,
      _ => throw JsonFieldException.at(at, _trueOrFalse),
    },
    (b, _) => b,
  );

  /// One of [values], sent as its [Enum.name].
  static Schema<E> choice<E extends Enum>(List<E> values) =>
      // An enum's names are written in the code, so a refusal may name them.
      _oneOf(
        values,
        (e) =>
            VouchedJsonValue.notWrittenBySender(JsonValue.parse(e.name))
                .asVouchedText(),
      );

  /// One of [values], sent as its [name].
  static Schema<T> _oneOf<T>(List<T> values, VouchedText Function(T) name) {
    // A copy, so the reader and the schema shown keep the same choices even
    // if the caller's list changes.
    if (values.isEmpty) throw ArgumentError.value(values, 'values', 'is empty');
    final choices = List<T>.unmodifiable(values);
    final wanted = WantedPhrase.oneOf(choices.map(name));
    return Schema._(
      {
        'type': 'string',
        'enum': [for (final e in choices) name(e).text],
      },
      wanted,
      (v, at) =>
          choices.where((e) => name(e).text == v).firstOrNull ??
          (throw JsonFieldException.at(at, wanted)),
      (e, _) => name(e).text,
    );
  }

  /// One of [choices], read as the string it is.
  static Schema<String> _oneOfText(List<VouchedText> choices) {
    final byText = {for (final c in choices) c.text: c};
    return _oneOf([for (final c in choices) c.text], (s) => byText[s]!);
  }

  /// A list of [items], [minItems] to [maxItems] long.
  static Schema<List<E>> list<E>(
    Schema<E> items, {
    VouchedNumber? minItems,
    VouchedNumber? maxItems,
  }) => _list(
    items,
    _count(minItems, 'minItems'),
    _count(maxItems, 'maxItems'),
    WantedPhrase.listOfItems(minItems, maxItems),
  );

  static Schema<List<E>> _list<E>(
    Schema<E> items,
    int? minItems,
    int? maxItems,
    WantedPhrase wanted,
  ) {
    _ordered(minItems, maxItems, 'maxItems');
    final write = items._write;
    return Schema._(
      {
        'type': 'array',
        'items': items._json,
        'minItems': ?minItems,
        'maxItems': ?maxItems,
      },
      wanted,
      (v, at) => switch (v) {
        final List<Object?> l when _within(l.length, minItems, maxItems) =>
          List.unmodifiable([
            for (final (i, x) in l.indexed) items._read(x, at.element(i)),
          ]),
        _ => throw JsonFieldException.at(at, wanted),
      },
      write == null
          ? null
          : (l, at) => [
              for (final (i, x) in l.indexed) write(x, at.element(i)),
            ],
    );
  }

  /// An object of [fields], read as theirs.
  static Schema<V> object<V>(Input<V> fields) => Schema._(
    fields._schema(),
    _anObject,
    (v, at) => fields._readAt(
      JsonObject.parse(v) ?? (throw JsonFieldException.at(at, _anObject)),
      at,
    ),
    null,
  );

  /// The value [json] describes, as one of the methods above writes it; null
  /// for any other schema. Read as JSON.
  static Schema<Object?>? _parse(VouchedJsonValue vouched) {
    final json = _object(vouched);
    if (json == null) return null;
    int? whole(String k) => wholeNumber(json.raw(k));
    // Bounds the constructors above accept, so reading one never throws.
    int? count(String k) => switch (whole(k)) {
      final n? when _within(n, 0, WholeNumber.max) => n,
      _ => null,
    };
    int? bound(String k) => switch (whole(k)) {
      final n? when _within(n, -WholeNumber.max, WholeNumber.max) => n,
      _ => null,
    };
    // [checked]'s number as the schema vouches for it; null when absent.
    VouchedNumber? vouchedFor(VouchedJsonValue? field, int? checked) =>
        checked == null ? null : field?.asVouchedInteger();
    // Whether each of [keys] is absent or reads as non-null.
    bool fits(List<String> keys, Object? Function(String) read) =>
        keys.every((k) => !json.has(k) || read(k) != null);
    // Whether [json] holds only `type` and [keys], each of which reads.
    bool only(Set<String> keys, Object? Function(String) read) =>
        _only(json, {'type', ...keys}) && fits([...keys], read);

    return switch (_JsonType.of(json)) {
      _JsonType.string when json.has('enum') =>
        _only(json, const {'type', 'enum'})
            ? switch (json.raw('enum')) {
                final List<Object?> l
                    when l.isNotEmpty && l.every((x) => x is String) =>
                  _asJson(
                    _oneOfText([
                      for (final x in vouched.field('enum').elements())
                        x.asVouchedText(),
                    ]),
                  ),
                _ => null,
              }
            : null,
      _JsonType.string
          when only(const {'minLength', 'maxLength'}, count) &&
              _inOrder(count('minLength'), count('maxLength')) =>
        _asJson(
          string(
            minLength: vouchedFor(
              vouched.fieldOrNull('minLength'),
              count('minLength'),
            ),
            maxLength: vouchedFor(
              vouched.fieldOrNull('maxLength'),
              count('maxLength'),
            ),
          ),
        ),
      _JsonType.integer
          when only(const {'minimum', 'maximum'}, bound) &&
              _inOrder(bound('minimum'), bound('maximum')) =>
        _asJson(
          integer(
            minimum: vouchedFor(
              vouched.fieldOrNull('minimum'),
              bound('minimum'),
            ),
            maximum: vouchedFor(
              vouched.fieldOrNull('maximum'),
              bound('maximum'),
            ),
          ),
        ),
      _JsonType.boolean when _only(json, const {'type'}) => _asJson(boolean()),
      _JsonType.array
          when _only(json, const {'type', 'items', 'minItems', 'maxItems'}) &&
              fits(const ['minItems', 'maxItems'], count) &&
              _inOrder(count('minItems'), count('maxItems')) =>
        switch (vouched.fieldOrNull('items')) {
          final itemsJson? => switch (_parse(itemsJson)) {
            final items? => _asJson(
              list(
                items,
                minItems: vouchedFor(
                  vouched.fieldOrNull('minItems'),
                  count('minItems'),
                ),
                maxItems: vouchedFor(
                  vouched.fieldOrNull('maxItems'),
                  count('maxItems'),
                ),
              ),
              hasJsonForm: items._write != null,
            ),
            null => null,
          },
          null => null,
        },
      _JsonType.object => switch (Input.parse(vouched)) {
        final fields? => _asJson(object(fields), hasJsonForm: false),
        null => null,
      },
      _JsonType.string ||
      _JsonType.integer ||
      _JsonType.boolean ||
      _JsonType.array ||
      null => null,
    };
  }

  /// [schema], whose reader gives a JSON value, as a schema of JSON values:
  /// a value it reads is already its own JSON form, if it has one.
  static Schema<Object?> _asJson<T>(
    Schema<T> schema, {
    bool hasJsonForm = true,
  }) => Schema._(
    schema._json,
    schema._wanted,
    schema._read,
    hasJsonForm ? (v, _) => v : null,
  );
}

/// What a field's reader does when the field is absent.
enum _Presence {
  /// Refuses the object.
  required,

  /// Reads the field as null.
  optional,

  /// Reads the field as its default.
  defaulted,
}

/// The JSON Schema types an [Input] writes, by their JSON Schema names.
enum _JsonType {
  string,
  integer,
  boolean,
  array,
  object;

  static _JsonType? of(JsonObject json) =>
      _JsonType.values.asNameMap()[json.raw('type')];
}

/// Whether [json] has no key outside [keys].
bool _only(JsonObject json, Set<String> keys) => json.keys.every(keys.contains);

/// Where a field named [name] is, for refusing a value made in Dart rather
/// than read: a default, which has no object of its own to start from.
FieldPath _fieldNamed(VouchedText name) =>
    JsonObject.of(const {}).path.vouched(name);

/// [json] as a JSON object, or null for any other value.
JsonObject? _object(VouchedJsonValue json) => switch (json.value) {
  final JsonObject o => o,
  JsonString() ||
  JsonNumber() ||
  JsonBoolean() ||
  JsonNull() ||
  JsonList() => null,
};

/// [json], made from a vouched schema's own keys and strings plus numbers
/// this library adds, as still vouched for. Used only on such a copy.
VouchedJsonValue _stillVouched(JsonObject json) =>
    VouchedJsonValue.notWrittenBySender(json);

/// Refuses a length or item count that is negative, or past [WholeNumber.max]
/// where the schema written could not be read back.
int? _count(VouchedNumber? vouched, String name) {
  final n = _int(vouched, name);
  if (n != null && !_within(n, 0, WholeNumber.max)) {
    throw ArgumentError.value(n, name, 'is not 0 to ${WholeNumber.max}');
  }
  return n;
}

/// [vouched] as an int; an [ArgumentError] for a double, even a whole one,
/// whose refusal would read `3.0` where the schema shows `3`.
int? _int(VouchedNumber? vouched, String name) => switch (vouched?.value) {
  null => null,
  final int n => n,
  final double d => throw ArgumentError.value(d, name, 'is not an int'),
};

/// Refuses a lower bound above its upper one, which no value can meet.
void _ordered(int? lo, int? hi, String name) {
  if (!_inOrder(lo, hi)) {
    throw ArgumentError.value(hi, name, 'is below the lower bound $lo');
  }
}

bool _inOrder(int? lo, int? hi) => lo == null || hi == null || lo <= hi;

/// Refuses a bound past ±[WholeNumber.max], which no value read can meet.
int? _whole(VouchedNumber? vouched, String name) {
  final n = _int(vouched, name);
  if (n != null && !_within(n, -WholeNumber.max, WholeNumber.max)) {
    throw ArgumentError.value(n, name, 'is past ±${WholeNumber.max}');
  }
  return n;
}

bool _within(int n, int? lo, int? hi) =>
    (lo == null || n >= lo) && (hi == null || n <= hi);

const _trueOrFalse = WantedPhrase('true or false');
const _anObject = WantedPhrase('an object');
