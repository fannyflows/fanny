<!-- Linked from README.md. Recording a journey instead of describing it. -->

# Record a flow

If you would rather tap through the app than describe it, use
**Record**. Open the flow list and tap **Record**. Fanny leaves the
runner and a small chip stays on top of the app. Drag the chip if it
covers a control. Use the app as you normally would. **Record** is only
shown while the runner is idle.

- A tap on a button becomes `ui.tap`. A second tap on the same control
  within 300 ms becomes `ui.doubleTap`. A hold of about 500 ms becomes
  `ui.longPress`.
- A drag becomes `ui.swipe` with `direction` `up`, `down`, `left`, or
  `right`. A short drag that moves a list is a swipe too.
- Typing becomes one `ui.enterText` when you leave the field or tap
  **Stop**. If the text did not change, that step is skipped.
- A field with `obscureText: true` (password fields) records
  `"$vars.password"` instead of the typed characters. Seed `password`
  before that step runs — see [Password fields](#password-fields) below.
- The step names the control by its `ValueKey`, otherwise by the visible
  text, otherwise by the semantics label or tooltip. If that name
  matches more than one widget on screen, the step includes `index`.
- A tap on empty space is skipped. The chip then reads
  `No key, label, or text`.
- Taps inside a dialog, a menu, or above the keyboard are recorded.

Tap **Stop**. Fanny keeps the catalog and copies it to the clipboard. Paste it
into your flows folder (`assets/dev_flows/` by default) and rename the flow (`id` is `recorded`). If the copy
fails, the chip stays so you can retry — the catalog is kept before the copy is
attempted, so a failure there does not lose the recording. Add the schema line
so the editor autocompletes the pasted file:

```json
{
  "$schema": "https://raw.githubusercontent.com/lovemydocs/fanny/main/schema/fanny-flow.schema.json"
}
```

## Password fields

Recording never stores the characters typed into an `obscureText` field.
The step looks like:

```json
{
  "action": "ui.enterText",
  "params": { "key": "passwordField", "text": "$vars.password" }
}
```

Provide `password` in flow vars before that step:

- Ask once and extract it:

```json
{
  "id": "ask_password",
  "action": "ui.ask",
  "params": { "message": "Password?" },
  "extract": { "password": "value" }
}
```

- Or register a host handler that reads CI / local secrets and extract
  from its result (`"extract": { "password": "password" }`).

`$vars.password` is treated as host-seeded by the linter, so a recording
that only references it stays lint-clean until you wire the seed step.

## Hand a recording to a model

A recording knows what your finger touched and nothing else: no keys, no
assertions, and no idea which steps matter. That is the half a model is good
at. With the [service surface](service-extensions.md) registered, it can
collect one without anybody pasting anything:

```text
ext.fanny.recording  action=latest   →  the catalog from the last Stop
```

Then ask for what the recording cannot have: *"swap the text finders for the
ValueKeys in the source, end on an assertion for what the journey was for, and
mark it mutates if it changes data."* `FlowRecordArchive.latest` is public too,
for a host that would rather upload it than hand it over.

## Record steps from a tool

While a recording runs, every successful `ext.fanny.step` is recorded as a
step too, including text entry, scrolls, drags, waits and `expect` checks.
Each finder is rewritten to the most stable name for the same control: its
`ValueKey`, then its semantics label or tooltip, then its text. An `index` is
replaced by one of those, or scoped with `withinKey`.

`action=export` returns the running or latest recording as a named catalog
that passes `fanny_lint`:

```text
ext.fanny.recording  action=export  id=sign_in_smoke  name="Sign in smoke"  tags=smoke
```

Save that catalog under your flows folder (`assets/dev_flows/` by default) to
replay it in the HUD or in CI.
Over MCP, see [Record a flow and export it](../packages/fanny_mcp/README.md#6-record-a-flow-and-export-it).
