# Fanny flow format

A Fanny flow catalog is a JSON document that describes journeys through an
app: a list of flows, each made of ordered steps. A step names an action,
passes it parameters, and can wait, repeat, retry, store values and assert
on results.

| Doc | What it is |
| --- | --- |
| [SPEC.md](SPEC.md) | Runtime behaviour for format `1.0` (lifecycle, finders, variables, control flow, errors, extensions) |
| [inventory.md](inventory.md) | Every key, variable and action, portable or Flutter-specific |
| [schema/1.0.json](schema/1.0.json) | Formal JSON Schema (draft 2020-12) |
| [conformance/](conformance/) | Reusable pass/fail fixtures other SDKs can run |
| [CHANGELOG.md](CHANGELOG.md) | Format versions and SemVer evolution rules |

## Example

```json
{
  "$schema": "https://lovemydocs.github.io/fanny/schema/1.0.json",
  "fannyFlow": "1.0",
  "flows": [
    {
      "id": "sign_in",
      "name": "Sign in",
      "steps": [
        { "id": "open", "name": "Open", "action": "ui.tap", "params": { "text": "Sign in" } }
      ]
    }
  ]
}
```

`$schema` is optional and gives editors validation and autocompletion.

Platform-specific fields belong under `extensions` (see
[SPEC.md § Extensions](SPEC.md#extensions)). Unknown namespaces are ignored.

## Versions

`fannyFlow` holds the format version as `major.minor`. A catalog without it
is read as `1.0`.

| Catalog version | What a 1.0 runner does |
| --- | --- |
| Same major, known minor | Loads the catalog |
| Same major, newer minor | Loads the catalog and warns that newer keys are ignored |
| Other major | Rejects the catalog |

Full rules: [CHANGELOG.md](CHANGELOG.md).

Each version has its own schema at `spec/schema/<major>.<minor>.json`,
published under the URL in that schema's `$id`.

## Change the schema URL

1. Update `$id` in `spec/schema/1.0.json`.
2. Update `FannyFlowFormat.schemaUrl` in
   [`lib/src/engine/fanny_flow_format.dart`](../lib/src/engine/fanny_flow_format.dart).
3. Update the URL in this README and in
   [`test/fixtures/flows/every_key.json`](../test/fixtures/flows/every_key.json).

## Validate

```sh
pip install jsonschema==4.23.0
python3 tool/validate_flows.py
flutter test test/src/spec/flow_format_conformance_test.dart
```

CI runs both: schema validation on every example and test flow, and the
conformance suite against Fanny's runner.
