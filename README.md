# is_tool_definition_vocabulary

An intersyntactic tool's definition, as it is offered to a model: its
name, description and input, and the types of what a call takes and returns.
A tool package depends on this, and on nothing of intersyntactic's but its
vocabularies: not the model client, not the airlock, not the path checks.
So a tool's definition can be written, read and tested without any of them.
The vocabulary it needs, is_model_vocabulary, is named in its own tests,
which fail if anything this package needs at run time is not a named
vocabulary or checked_json.

```dart
import 'package:checked_json/checked_json.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart';

final class CloseIssue {
  const CloseIssue(this.number, this.comment);
  final int number;
  final String comment;
}

final closeIssue = ToolSpec<CloseIssue, String>(
  name: ToolName.of('issue_close'),
  description: 'Close an issue, saying why.',
  input: .fields2(
    Field(VouchedText.constant('number'), .integer(minimum: .constant(1)), description: 'The issue.'),
    Field(VouchedText.constant('comment'), .string(minLength: .constant(1)), description: 'Why it closes.'),
    CloseIssue.new,
  ),
  output: .text,
);
```

The model is shown `minimum: 1` and `minLength: 1`, and the reader refuses
`{"number": 0}` with "`number` is not an integer of at least 1": one
description, so the rules the model is told are the rules it is held to.

A refusal names the schema's own fields and states its bounds, never text
the model wrote. A field's name is a `VouchedText` from checked_json, written
in the code (`VouchedText.constant('number')`) or read from a schema someone vouched
for. A key the model sent that the schema lacks is named by its position
(`{0}`). Keys are written sorted, as checked_json writes every object, so
the model sees a schema's fields in name order. `required` is sorted too,
and a call's fields are read in name order, so the same field is refused
first however the fields were declared.

## What is here

- `ToolName` and `OfferedTool`, from is_model_vocabulary: a tool's name,
  1 to 64 of `a-zA-Z0-9_-` (`ToolName.of` for a name written in Dart,
  `ToolName.parse` for one read back), and what the model is shown of a
  tool. Both `ToolSpec` and `OneActionTool` give theirs as `offered`.
- `ToolSpec<I, O>`: a tool's name, description and `input`, and the types of
  what a call takes, `I`, and returns, `O`. `toJson()` is the definition as
  `OfferedTool` writes it, and `wireBytes` its size in a request.
  `concurrent` says whether the tool's calls may be carried out beside
  other calls; it is never sent.
- `Input<I>`: the object a tool takes, described once. `schema` is its JSON
  Schema, built from its fields and frozen all the way down; `read` turns the
  object the model sent into an `I`, or throws a `JsonFieldException` naming
  the field (`hunks[1]`, `at.line`). A field the schema does not name is
  refused (`additionalProperties: false`). Made by `Input.field`,
  `Input.none` and `Input.fields2` to `fields8`, which hand the fields'
  values, in order, to a function that makes the `I`. Dart has no type for
  "any number of fields", so the count is in the name, as in Elm's JSON
  decoders.
- `Input.parse(schema)`: the `Input` a schema describes, read back from the
  JSON Schema that `Input.schema` writes, for a tool sent as data rather
  than as Dart. The schema is a `VouchedJsonValue`: its caller's claim,
  made where the author is known, that the model wrote none of it. It accepts and refuses what the writer's `Input` does, names
  the same field when it refuses, and reads a call as a `JsonObject`: a
  default in place of an absent field, nothing for an absent optional one.
  A schema an `Input` does not write gives null, never a best guess.
- `OneActionTool`: a tool sent as data whose steps are one proposed action.
  On the wire it is `name`, `description`, `inputSchema` and `steps`, one
  JSON spelling per tool, where `steps` is
  `["propose", <action>, <expression>]`. The action is an `ActionName`,
  the wire tag of a kind of action such as `fetch`, and the expression is
  TEL's, from is_tool_expression_vocabulary, whose answer is that action's
  input. This package neither evaluates nor knows an action: whoever runs
  the tool evaluates the expression with TEL, the call's fields as its
  arguments, and reads the answer with that kind's own reader. `argumentsFor(call)`
  reads a call through the tool's `Input` and gives those arguments, defaults
  included. Each parameter the expression refers to is a field every read
  gives a value for, and each field name is one TEL can hold: 1 to 30
  characters (grapheme clusters, at most 120 code points) at the top, 1 to
  64 (at most 256 code points) inside an object. Unlike
  `ToolSpec`, it carries no Dart function, output or `concurrent` flag:
  the airlock decides every effect. `OneActionTool.parse` takes the tool as
  a `VouchedJsonValue`, vouched for where its author is known, such as a
  verified logbook entry, since the tool cannot vouch for itself.
- `Field<T>`: a name, a `Schema<T>` and a description. Required as made;
  `Field.optional` reads an absent or null field as null, and
  `Field.orDefault` reads it as a value the schema also shows the model as
  its `default`.
- `Schema<T>`: one JSON value: `string`, `integer`, `boolean`,
  `choice` (a Dart enum, sent by name), `list` and `object`, with JSON
  Schema's own names for their constraints (`minLength`, `maxLength`,
  `minimum`, `maximum`, `minItems`, `maxItems`). The reader checks each
  constraint the schema shows.
- `Output<O>`: what a call returns, as the model is shown it. `forModel`
  turns the `O` into the text of the call's tool result, once per tool, so
  every answer of one tool reaches the model the same way. `Output.text` is
  for a tool whose answer is already the text. Only an answer is rendered
  here: a call that failed has no `O`, and whoever runs the call reports its
  failure itself.
- No other package's types are exported. A user names `JsonObject`,
  `VouchedText` and the rest from `checked_json`, `ToolName` and
  `OfferedTool` from `is_model_vocabulary`, and `Expression`,
  `ParameterName`, `RecordKey` and `Value` from
  `is_tool_expression_vocabulary`, each imported and depended on itself.
- `O` is a shape, and the model never sees the type itself, since the
  Messages API's tool shape has no return type. Whoever attaches the code
  that answers a call does it through the definition, so the analyzer checks
  that the code takes an `I` and returns an `O`, and anything waiting for an
  `O` can be bound to the tool. Both types come from `input` and `output`, so
  `ToolSpec(...)` infers them; written out, `ToolSpec<CloseIssue, String>`,
  they are where a reader looks first.

## The name

pub.dev has one namespace for everyone, so the package is
`is_tool_definition_vocabulary` there and in every import. The repository is
[intersyntactic/tool_definition_vocabulary](https://github.com/intersyntactic/tool_definition_vocabulary).

It is a vocabulary, not one program's interface: it holds only types, and
depends only on other vocabularies and checked_json. What it holds is one
tool's definition. What a call is (its id, the name the model asked for)
is in is_model_vocabulary, and what a call does is decided by the program
that runs the tool.
