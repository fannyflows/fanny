# Flow format changelog

How the **portable flow JSON format** evolves. Package releases that only
change Fanny's Flutter runner live in the root
[`CHANGELOG.md`](../CHANGELOG.md).

## Evolution rules

The format version is the top-level `fannyFlow` field (`major.minor`).
Catalogs without it are read as `1.0`.

| Change | Version bump | Runner expectation |
| --- | --- | --- |
| Optional key, optional action, or optional namespace under `extensions` | **minor** | A `1.0` runner loads the catalog and ignores unknown optional keys |
| Remove a key, change an existing key's meaning, or rename an action | **major** | Runners that only implement the previous major **reject** the catalog |
| Clarification that does not change runtime behaviour | none | Documented here under the current version |

Deprecation:

1. Mark the key or action as deprecated in [inventory.md](inventory.md) and
   [SPEC.md](SPEC.md) while it still works.
2. Keep it through at least one minor after the replacement exists.
3. Remove it only in a **major** bump.

Unknown `extensions` namespaces are never a version break: every 1.x runner
must ignore namespaces it does not implement.

## 1.0

### Clarifications

- Runner semantics for `continueOnFail` (flow may end `pass`; disables
  `retry`; reports still count `failed` / `blocked`), `require` before
  `when` (blocked, not retried), stop/cancel with `alwaysRun` drain,
  `when` / `repeat.whileVisible` gates, flow-level `mutates` metadata,
  fractional `timeoutSeconds`, `ui.enterText` text vs finder, 
  `ui.screenshot` `unsupported`, `ui.swipe` scroll target, and the
  minimum visibility contract.
- `$random.*` with a seed is deterministic within one runtime; cross-runtime
  identical values are not required.
- `$today` and `$today.iso` are local `YYYY-MM-DD`; date parts are unpadded.
- `notEmpty` trims strings and passes numbers/booleans; `equals` /
  `notEquals` reject `null`.
- Web runtime mapping for `identifier`, `extensions.web.selector`,
  `ui.hideKeyboard`, `ui.back`, and Flutter-only finders.

Initial portable contract:

- Catalog / flow / step shape in [schema/1.0.json](schema/1.0.json)
- Runtime semantics in [SPEC.md](SPEC.md)
- Key and action inventory in [inventory.md](inventory.md)
- Platform data under `extensions` (`{ "flutter": { … }, "web": { … } }`)
- Conformance fixtures in [conformance/](conformance/)
- Optional finder `identifier` (exact accessibility identifier). Catalogs
  without it stay valid.
- Optional finders `leftOf`, `rightOf`, `textRegex`, `checked`, and
  `selected`. Catalogs without them stay valid.
