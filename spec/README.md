# Fanny flow format

A Fanny flow catalog is a JSON document that describes journeys through an
app: a list of flows, each made of ordered steps. A step names an action,
passes it parameters, and can wait, repeat, retry, store values and assert
on results.

- [Inventory](inventory.md): every key, variable and action, marked as
  portable or Flutter-specific.
- [JSON Schema 1.0](schema/1.0.json): the formal definition (draft 2020-12).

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

## Versions

`fannyFlow` holds the format version as `major.minor`. A catalog without it
is read as `1.0`.

| Catalog version | What Fanny does |
| --- | --- |
| Same major, known minor | Loads the catalog. |
| Same major, newer minor | Loads the catalog and warns that newer keys are ignored. |
| Other major | Rejects the catalog. |

- A **minor** version adds optional keys or actions. Older catalogs stay
  valid.
- A **major** version removes a key or changes what an existing one means.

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
```

CI runs the same check on every example and test flow.
