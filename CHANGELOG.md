# Changelog

## 0.15.0

- Breaking: no other package's types are exported. Import
  `checked_json` for `JsonFieldException`, `JsonObject`, `JsonValue`,
  `VouchedJsonValue`, `VouchedNumber` and `VouchedText`;
  `is_model_vocabulary` for `OfferedTool` and `ToolName`; and
  `is_tool_expression_vocabulary` for `Expression`, `ParameterName`,
  `RecordKey` and `Value`.

## 0.14.1

- 0.13.2's run tools on the 0.14 line: `OneActionTool.run(program: …)`,
  written `["propose", "run", <program>, <expression>]`, with `program` a
  `ProgramName` from is_program_request_vocabulary ^0.9.0. The model
  chooses only the run's input. `OneActionTool.of` refuses `run`, and
  `parse` refuses a run that names no program, or a program on any other
  action.
- `ProposalCheck.withProgram` is also shown the program a run starts.
- is_model_vocabulary ^0.11.1. This package uses only `ToolName` and
  `OfferedTool` from it, which are unchanged.

## 0.14.0

- Breaking: is_tool_expression_vocabulary ^0.4.0 and checked_json ^0.7.6.
  The re-exported `ParameterName` and `RecordKey` name their rules
  `.rules` (was `.limits`), and with `Value`'s text they refuse lone
  surrogates and noncharacters, so only values built in Dart change.
- checked_json ^0.7.6 refuses a JSON object of more than 512 keys read
  from outside.

## 0.13.2

- A tool may propose a run of a program named in its definition:
  `OneActionTool.run(program: …)`, written
  `["propose", "run", <program>, <expression>]`, with `program` a
  `ProgramName` from is_program_request_vocabulary ^0.8.0.
  The model chooses only the run's input.
- `OneActionTool.of` refuses `run`, and `parse` refuses a run that names
  no program, or a program on any other action.
- `ProposalCheck.withProgram` is also shown the program a run starts.

## 0.13.1

- is_model_vocabulary ^0.10.0, which names a model's account where it
  named a sign-in. This package uses only `ToolName` and `OfferedTool`
  from it, which are unchanged.

## 0.13.0

- Breaking: checked_json ^0.7.4, is_model_vocabulary ^0.8.0,
  is_tool_expression_vocabulary ^0.3.0 and Dart ^3.14.0.
- Breaking: a refusal names only text the model didn't write. A `Field`'s
  name is a `VouchedText` (`Field(VouchedText.constant('query'), …)`), and
  `Input.parse`, `Input.parseWithin` and `OneActionTool.parse` take a
  `VouchedJsonValue`, which their caller vouches for where it knows the
  author. A key the model sent that the schema lacks is refused by its
  position (`{0}`), with the schema's field names listed, sorted.
- Breaking: `Schema.string`, `integer` and `list` take their bounds as
  `VouchedNumber` (`.string(minLength: .constant(1))`), so a number from a
  model's call can't reach a refusal. A parsed schema passes its own.
- Refusals state bounds in checked_json's words: `an integer of at least 1`,
  `an integer from 1 to 10`, `a string of 1 to 4 code points`, `a list of
  at most 100 items`, and choices escaped as `one of "a\u000ab"`.
- Keys are written sorted (RFC 8785), so the model sees a schema's
  properties in name order. `required` is written sorted as well, and a
  call's fields are read in name order, so an `Input` and the same schema
  read back refuse the same field first.
- A parameter inside TEL's new `If`, in any of its operands, must be bound
  like any other. A field name TEL can't hold is now counted in grapheme
  clusters: 30 at the top (at most 120 code points), 64 inside (at most
  256).
- `Input.vouchedSchema`, and `JsonValue`, `VouchedJsonValue`, `VouchedNumber` and
  `VouchedText` are exported.

## 0.12.0

- Breaking: `AirlockProgramName` is `ActionName`, the wire tag of a kind of
  action, since the agent's kinds of action are no longer called programs.
  `OneActionTool.program` and `programInput` are `action` and `actionInput`,
  in `OneActionTool.of` too, and `ProposalCheck`'s callback takes an
  `ActionName`. The wire is unchanged: `["propose", <action>, <expression>]`.

## 0.11.0

- Breaking: a tool's JSON Schema is written and read under `inputSchema`, the
  spelling every other intersyntactic vocabulary uses, not the Messages API's
  `input_schema`. `ToolSpec.toJson()` is `OfferedTool`'s JSON, and
  `OneActionTool` reads and writes `inputSchema`. A driver for a provider
  translates to that provider's spelling.
- A `OneActionTool`'s steps are one proposal in the airlock's own format:
  `["propose", <program>, <expression>]`. `program` is an `AirlockProgramName`
  and `programInput` an `Expression` whose answer is that program's input as
  the airlock writes it in a proposal, so this package knows no program and
  the airlock's own reader checks the input. Breaking: `ToolAction`,
  `Fetch` and `OneActionTool.action` are gone, and `OneActionTool.of`
  takes `program` and `programInput`.
- Breaking: a tool's expression is TEL's, from is_tool_expression_vocabulary,
  in its one-key-object JSON (`{"recordOf": {"entries": …}}`,
  `{"parameterReference": {"parameter": …}}`, `lower`, `endsWith`, `listOf`,
  bare literals). This package's own `Expression` and its array forms are
  gone. It no longer fills an expression: `OneActionTool.proposedFor` is
  gone, and `argumentsFor(call)` gives the call's fields as TEL arguments for
  whoever runs the tool to evaluate with TEL.
- A parameter an expression refers to, at any depth, is a field every read of
  the tool's `Input` gives a value for, checked when the tool is made or read.
  `Input.namesAlwaysRead` names those fields.
- A `OneActionTool`'s field names are ones TEL can hold: a `ParameterName`
  (1 to 30 code points) at the top, a `RecordKey` (1 to 64) inside an object.
- `Schema.integer` reads only whole numbers within ±(2^53 − 1), what every
  platform and TEL hold exactly, and refuses a bound or default past it.
  A schema no value can meet, or no reader can read back, is refused when
  made and not read: a length or item count that is negative or past 2^53 − 1,
  a lower bound above its upper one, or a `choice` of
  no values.
- Breaking: `ProposalCheck` is handed the `Expression`, not a filled JSON
  value, and only when it refers to no parameter.
- Breaking: `Schema.number` is gone and a `number` schema is not read: TEL has
  no fractional value. Whole numbers are `Schema.integer`.
- Breaking: the old steps spelling,
  `["propose", "fetch", <origin>, <path>, <sign-in>]`, is no longer read.
  A log is only read by a system at the versions that wrote it, so no
  reader meets the old spelling.
- No longer depends on is_web_address_vocabulary or is_sign_in_vocabulary,
  and no longer re-exports `Origin`, `WebPath` or `SignIn`.
- Breaking: on checked_json ^0.6.0. A refusal names its field with
  checked_json's `FieldPath`, from the object read, so
  `JsonFieldException.path` replaces `field`.
- On is_model_vocabulary ^0.7.0 and is_tool_expression_vocabulary ^0.2.0,
  whose values are capped: a text at 16,384 code points, a list or record at
  100, a whole value at 10,000 nodes, 32 levels and 1,048,576 code points.
- A `OneActionTool` writes TEL's ceilings into its schema: a string with no
  `maxLength` gets 16,384, a list with no `maxItems` gets 100, so the model
  is shown them and the reader refuses past them. A schema stating a bound,
  choice or default past them, a floor above them, or an object inside the
  input with more than 100 fields is refused when the tool is made or read,
  as is a default past TEL's limits on a whole value.
  `argumentsFor` refuses a call past TEL's limits on a whole value (10,000
  nodes, 32 levels, 1,048,576 code points), which no schema states, with a
  `JsonFieldException` naming the field.
- `Input.parseWithin` reads a schema as `Input.parse` does, with ceilings on
  every string and list.
- `Schema.string`'s refusals count in code points, as it always measured,
  not "characters". `AirlockProgramName` counts its 64 in code points.
- A refusal that lists field names or choices writes each as JSON, so one
  holding a control character can't put it raw into the message.
- `OneActionTool.parse` takes a required `check`, a `ProposalCheck`: a reader
  of proposals, such as the airlock's, that refuses a tool whose proposal
  reads nothing from a call and that the reader would refuse, so a bad tool
  is refused where it is written. `ProposalCheck.none` reads without
  checking, for a reader that checks each tool itself. A proposal that
  reads the call is checked per call, by the airlock.
- `Field.orDefault` no longer throws a `TypeError` when its type argument is
  wider than its schema's, as in `Field.orDefault<Object?>(…)`; a default
  that is not the schema's type is an `ArgumentError`. The default is kept
  as the schema reads it back, and `Schema.choice` copies its values, so a
  list the caller changes afterwards changes neither.

## 0.10.0

- On is_model_vocabulary ^0.6.0, which is on is_outcome_vocabulary ^0.2.0.
  Breaking because `OfferedTool` and `ToolName` are re-exported from it.
  No change to this package's own code.

## 0.9.0

- On is_web_address_vocabulary ^0.2.0. Breaking because `Origin` is
  re-exported from it. Its `Origin` keeps the host in the URL
  Standard's form and refuses non-decimal ports, non-ASCII domains and a
  domain with a trailing dot, so a stored fetch with such an origin is no
  longer read.

## 0.8.1

- On checked_json ^0.5.0 and is_model_vocabulary ^0.5.1. No change to
  this package's API.

## 0.8.0

- On is_model_vocabulary ^0.5.0. Breaking because `OfferedTool` and
  `ToolName` are re-exported from it, so a package can't use this version
  together with is_model_vocabulary 0.4. Nothing in this package's own API
  changed.

## 0.7.0

- On checked_json ^0.4.0 and is_model_vocabulary ^0.4.0. Breaking because `JsonObject` is re-exported
  from checked_json, where it is now a `final class`: nothing can change
  one, two are equal when their fields are equal, `JsonObject.of` can't be
  `const`, and a plain `Map` from `jsonDecode` is not a `JsonObject` (read
  one with `JsonObject.parse`). `Input.schema` and the object `Input.read`
  builds are the same values as before.

## 0.6.0

- The package is `is_tool_definition_vocabulary`, in the repository
  intersyntactic/tool_definition_vocabulary. It was `is_tools_api` up to
  0.5.0. It holds only types and depends only on vocabularies and
  checked_json, so it is a vocabulary, and what it holds is one tool's
  definition. Depend on `is_tool_definition_vocabulary` and import
  `package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart`.
- On checked_json ^0.3.0 and is_model_vocabulary ^0.3.0. Breaking because
  `JsonObject` and `JsonFieldException` are re-exported from checked_json,
  whose `JsonObject.decode` now refuses text that names a key twice in one
  object or has an integer past 2^53 - 1. Nothing in this package decodes
  text, so its own behaviour is unchanged.

## 0.5.0

- A tool's name is a `ToolName` from is_model_vocabulary, in both
  `ToolSpec.name` and `OneActionTool.name`: 1 to 64 of `a-zA-Z0-9_-`, the
  rule the Messages API and the Responses API impose. Make one with
  `ToolName.of('issue_close')`. `OneActionTool.of` no longer throws for an
  empty name, since a `ToolName` can't be one, and `OneActionTool.parse`
  refuses a name that breaks the rule.
- `ToolSpec.offered` and `OneActionTool.offered` give the `OfferedTool`
  the model is shown: name, description and input schema, built from the
  definition so the two can't differ.
- Re-exports `ToolName` and `OfferedTool`. Depends on is_model_vocabulary
  ^0.2.0, the version is_effects 0.15 needs, which the dependency test now
  admits by name.
- Depends on is_web_address_vocabulary ^0.1.2, whose `WebPath.parse('')`
  gives `WebPath.root`, so `OneActionTool.parse` reads a fetch of an
  origin's root with no special case of its own. The wire is unchanged.

## 0.4.0

- `OneActionTool`'s action is a `ToolAction`, a closed set of what a tool
  may propose, instead of a free-text `ActionName`. Its one case, `Fetch`,
  holds an `Origin` and `WebPath` from is_web_address_vocabulary and a
  `SignIn` from is_sign_in_vocabulary, all fixed when the tool is made. On
  the wire: `["propose", "fetch", <origin>, <path>, <sign-in>]`.
- Removed from `OneActionTool`, since no stage-1 tool uses them: `bound`,
  `arguments`, `argumentsFor`, `ActionArgument`, `BoundReference`,
  `InputReference`, `Literal` and `ActionName`. A tool's JSON has no
  `bound` key, and `parse` refuses one that does. Also removed:
  `Input.namesAlwaysReadAsStringIntegerOrBoolean`, which only they used.
- Re-exports `Origin`, `WebPath` and `SignIn`, which `Fetch` takes.
- Depends on is_web_address_vocabulary and is_sign_in_vocabulary, and on
  nothing else of intersyntactic's but checked_json. A test walks pub's
  resolved graph and fails if anything needed at run time is not one of
  those, named one by one.

## 0.3.0

- `Input.parse` reads back the JSON Schema that `Input.schema` writes, as an
  `Input<JsonObject>` that accepts and refuses what the writer's `Input` does
  and names the same field when it refuses. It reads a call as JSON: a
  default in place of an absent field, and nothing for an absent optional
  one. Any schema an `Input` does not write gives null.
- `Field.orDefault` throws an `ArgumentError` for a default its own schema
  refuses, such as `0` for `Schema.integer(minimum: 1)`.
- `OneActionTool`: a tool sent as data whose steps are one proposed action
  (stage 1 of agent_loop's tools-as-data design). It holds a name,
  description, input, `bound` values and the `ActionName` it proposes with
  its arguments, each a `BoundReference`, an `InputReference` or a
  `Literal`. `parse` reads the JSON `toJson` writes and gives null for
  anything else, including an input reference to a field that is optional
  or that holds a number, list or object. `argumentsFor` fills in one call's
  arguments, and refuses a call whose referenced value is no literal, such
  as a string over 64 KiB.
- `Input.namesAlwaysReadAsStringIntegerOrBoolean`: the fields every read
  gives a string, whole number or boolean for.

## 0.2.1

- Exports checked_json's `JsonObject` and `JsonFieldException`, and nothing
  else of it: `Input.read` takes the one and throws the other, and
  `ToolSpec.toJson` returns a `JsonObject`, so a package that depends on this
  one alone can name them.
- The package description says what 0.2.0 holds: a tool's input and output,
  and the types of what a call takes and returns.

## 0.2.0

- `ToolSpec<I, O>` is a tool's definition only: its name, description,
  `input` and `concurrent`, and the types of what a call takes, `I`, and
  returns, `O`. `ToolSpec.run`, `ToolContext`, `ToolImage` and
  `ToolProcessTap` are removed: the code that answers a call, and what a call
  reports while it runs, belong to the airlock, which attaches it through the
  definition so that it must take an `I` and return an `O`.
- `Input<I>`, `Field<T>` and `Schema<T>` replace the hand-written
  `inputSchema` map: one description gives both the JSON Schema the model is
  shown and the reader that turns what it sent into an `I`, with every
  constraint the schema shows checked by the reader. `inputSchema` is now
  `input.schema`.
- `Output<O>` turns the `O` a call returns into the text of its tool result,
  once per tool; `Output.text` is for an answer that is already text. A
  failed call has no `O`: whoever runs the call reports it.
- The library comment says kit for a host's set of tools.

## 0.1.0

- First release: `ToolSpec`, `ToolContext`, `ToolImage` and `ToolProcessTap`,
  the contract intersyntactic's tools are written against.
