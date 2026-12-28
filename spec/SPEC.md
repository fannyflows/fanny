# Flow Format 1.0 — behavior

This document is the portable runtime contract for format `1.0`. A runner
that claims 1.0 conformance must behave as described here for every
**portable** key and action. Flutter-specific keys and actions are listed in
[inventory.md](inventory.md); a non-Flutter SDK may ignore them or reject
catalogs that require them.

Formal shape: [schema/1.0.json](schema/1.0.json). Key inventory:
[inventory.md](inventory.md). Versioning: [CHANGELOG.md](CHANGELOG.md).

## Catalog

A catalog is a JSON object:

| Key | Required | Meaning |
| --- | --- | --- |
| `flows` | yes | Array of flows |
| `fannyFlow` | no | Format version `major.minor`. Missing means `1.0` |
| `$schema` | no | Schema URL for editors; ignored by the runner |
| `extensions` | no | Platform namespaces; see [Extensions](#extensions) |

### Version check

Before any flow runs:

1. Read `fannyFlow`, or treat it as `1.0` when absent.
2. If it is not a `major.minor` string of non-negative integers, reject the
   catalog.
3. If `major` is not `1`, reject the catalog.
4. If `minor` is greater than `0`, load the catalog and warn that keys added
   after `1.0` are ignored.

## Flow

| Key | Required | Default | Meaning |
| --- | --- | --- | --- |
| `id` | yes | | Unique within the loaded catalogs |
| `name` | yes | | Display name |
| `steps` | yes | | Ordered steps |
| `description` | no | `""` | Human description |
| `domain` | no | `"general"` | Feature grouping |
| `layer` | no | `"mw"` | `"ui"` or `"mw"` |
| `mutates` | no | `false` | Flow-level metadata: whether the flow changes data |
| `excludeFromRunAll` | no | `false` | Omit from batch runs |
| `hidden` | no | `false` | Fragment only reachable via `ui.runFlow` |
| `tags` | no | `[]` | Labels; a filter keeps flows that carry **every** listed tag |
| `extensions` | no | | Platform namespaces |

`mutates` is **metadata only**. A runner MAY ask a person to confirm before
running a mutating flow; that prompt is optional, per runtime, and is
**separate** from the explicit `ui.confirm` action.

## Flow lifecycle

1. **Expand** every `ui.runFlow` step into the child flow's steps (see
   [Shared flows](#shared-flows)). Expansion failures (unknown id, cycle,
   depth) abort the run before any step executes.
2. **Run** steps from index `0` in order, unless a gate skips ahead.
3. Each step produces one recorded outcome: `success`, `failed`, `blocked`,
   `skipped`, or `flaky`.
4. After a `failed` or `blocked` step, the run **MUST** stop unless that
   step has `continueOnFail: true`. Remaining non-`alwaysRun` steps are then
   marked `skipped`; every `alwaysRun` step still executes (see
   [Stop and alwaysRun](#stop-and-alwaysrun)).
5. After an external stop or cancel, the same `alwaysRun` drain applies.
6. With `continueOnFail: true`, a `failed` or `blocked` step does **not**
   fail the flow: the run MAY end `pass` while the report still counts every
   `failed` and `blocked` step.
7. A step that is `blocked` by a failed `require` **without**
   `continueOnFail` **MUST** fail the flow.
8. The flow **completes** when every step has a recorded outcome and no
   unhandled failure stopped it.

### Step execution order (one attempt)

1. Evaluate `require` **before** `when` and the action. A failing rule
   records `blocked`, does **not** run the action, and is **not** retried by
   `retry`. The run then stops or continues per `continueOnFail`.
2. Evaluate `when`. If the gate fails, record `skipped` and optionally skip
   the rest of the `group` (see [When](#when)).
3. Resolve `$` tokens in `params` (and in `when` / `repeat` finders that
   still need resolution at this point).
4. Enforce the step deadline (see [Timeouts](#timeouts)).
5. Run the action, honouring `repeat` (see [Repeat](#repeat)).
6. Apply `extract` into flow vars.
7. Evaluate `expect` against the step result (plus any host-attached fields
   such as `curl`). A failing rule records `failed`.
8. On success after a prior failed attempt of the same step (`retry`),
   record `flaky` instead of `success`.

### Retry

`retry` is the number of **extra** attempts after the first failure
(default `0`). Attempts stop when one succeeds. `continueOnFail: true`
**MUST** disable `retry` for that step (the first `failed` / `blocked`
outcome is kept and the run continues). A `blocked` `require` failure is
never retried, even when `retry` is set. Only the last attempt is kept in
the run's step list; a success after a failed attempt is `flaky`.

### Stop and alwaysRun

A runner **MUST** check for stop/cancel before each step. Stop/cancel
**MAY** also interrupt an in-flight UI wait or action; that interrupted
step is marked `skipped`. Remaining `alwaysRun: true` steps then run in
order (still evaluating `require` and `when`). Failures inside those
cleanup steps are recorded on the step and **MUST NOT** cancel the rest of
the drain. All other remaining steps are marked `skipped`.

## Step

| Key | Required | Default | Meaning |
| --- | --- | --- | --- |
| `id` | yes | | Unique within the flow (after expansion, ids may be prefixed) |
| `name` | yes | | Display name |
| `action` | yes | | Handler id |
| `params` | no | `{}` | Arguments and finders |
| `extract` | no | `{}` | Map of var name → path in the step result |
| `require` | no | `[]` | Pre-action assertions |
| `expect` | no | `[]` | Post-action assertions |
| `continueOnFail` | no | `false` | Continue after `failed` / `blocked` |
| `alwaysRun` | no | `false` | Run after stop / hard abort |
| `retry` | no | `0` | Extra attempts after failure |
| `timeoutSeconds` | no | none | Step deadline (fractional seconds allowed) |
| `group` | no | | Name used by `when.skipGroup` |
| `when` | no | | Gate |
| `repeat` | no | | Repeat the action |
| `caption` | no | | Demo subtitle; ignored outside demo |
| `extensions` | no | | Platform namespaces |

## Actions

### Portable

| Action | Behavior |
| --- | --- |
| `ui.tap` | Activate the matched element |
| `ui.doubleTap` | Activate the matched element twice |
| `ui.longPress` | Press and hold the matched element (`holdMs` optional) |
| `ui.enterText` | Type `params.text` into the matched field. `params.text` is the text to type, **not** a finder; the target element is given by the other finder fields |
| `ui.waitFor` | Wait until a match exists (and meets `visible` / `enabled`) |
| `ui.waitUntilGone` | Wait until no match remains |
| `ui.readText` | Read text under the match (`textIndex` selects among several) |
| `ui.scrollUntilVisible` | Scroll until the match is visible (`direction` optional) |
| `ui.swipe` | Swipe in `direction` (`up` / `down` / `left` / `right`; missing or unknown → `down`). Scrolls the nearest scrollable ancestor/container of the target, or the viewport/window when there is none (exact mechanics per runtime) |
| `ui.confirm` | Ask the person Yes/No (`message` required). No fails the step |
| `ui.ask` | Ask the person for text (`message` required). Result includes `value` |
| `ui.hideKeyboard` | Dismiss the on-screen keyboard |
| `ui.back` | Navigate back one level |
| `ui.screenshot` | Capture a named image (`name` required). When the host offers no way to capture the screen, the step result status **MUST** be `unsupported` |
| `ui.auditA11y` | Run accessibility checks |
| `ui.runFlow` | Inline another flow (expand-time; see below) |

Host actions use the `app.*` namespace. The host registers them; the format
only requires that unknown actions fail the step clearly.

### Flutter-specific

`ui.selectOption`, `ui.confirmDialog`, `ui.drag`, `ui.assertAbove`,
`ui.auditScreen`, and finders that need `ValueKey` / registered widget types
(`key`, `type`, `icon`, `withinKey`, `withinType`, `scopeType`, …) are
Flutter-specific. See the inventory.

## Finders

A finder is a set of constraints on the current screen. All listed
constraints must hold (AND). Nested `below` / `above` / `leftOf` / `rightOf`
are themselves finders. A widget with no checked or selected state matches
neither `true` nor `false`.

### Portable constraints

| Param | Default | Meaning |
| --- | --- | --- |
| `text` | | Visible text; substring match unless `exactText` |
| `textRegex` | | Regular expression on visible text or the accessibility label. An invalid pattern fails the step. |
| `checked` | | `true` or `false` checked state of a checkbox, switch, or radio |
| `selected` | | `true` or `false` selected state of a chip, tab, or list tile |
| `label` | | Accessibility label (or tooltip when label is empty) |
| `identifier` | | Accessibility identifier; exact match |
| `l10n` | | Translation key resolved by the host to a `text` value |
| `enabled` | | When `true`, wait until the element is enabled |
| `visible` | | When `true`, require the element to be visible |
| `ignoreCase` | `false` | Case-insensitive text / label compare |
| `exactText` | `false` | Whole-string text match |
| `timeoutSeconds` | runner default | How long to wait for a match (fractional seconds allowed) |
| `unique` | `false` | Fail unless exactly one match |
| `index` | | Which match to use when several qualify (0-based) |
| `below` / `above` | | Spatial relation to another finder |
| `leftOf` / `rightOf` | | Horizontal spatial relation to another finder |

### Matching order

1. Resolve `l10n` through the host into text, if present.
2. Collect every on-screen element that satisfies all constraints.
   `identifier` matches the accessibility identifier exactly.
3. If `visible` is required, keep only visible matches.
4. If `enabled` is required, keep only enabled matches.
5. If `unique` is true and more than one match remains, fail.
6. If `index` is set, pick that match; otherwise pick the first.

A wait (`ui.waitFor`, finder-driven actions) polls until success or
`timeoutSeconds` elapses, then fails with a message that names the finder.

### Visibility

Whether an element is **visible** is runtime-defined. Every runner **MUST**
treat an element as visible only when at least all of the following hold:

1. It is rendered in the current tree.
2. It has a non-zero size.
3. It is not hidden (for example off-stage, zero opacity, or otherwise
   suppressed by the host platform).

A runtime MAY apply stricter rules (on-screen bounds, hit-testability, and
so on).

## Variables and interpolation

Tokens may appear in step `params`, `when` / `repeat` finders, and assertion
fields that hold values.

| Token | Meaning |
| --- | --- |
| `$vars.name` | Value stored by an earlier `extract` |
| `$steps[N].name` | Value extracted by completed step `N` |
| `$params.name` | Value passed by the calling `ui.runFlow` (expand time) |
| `$today` | Local calendar date as `YYYY-MM-DD` (no time or zone) |
| `$today.iso` | Same as `$today`: local `YYYY-MM-DD` |
| `$today.day` | Day of month as an unpadded integer string (`1`–`31`) |
| `$today.month` | Month as an unpadded integer string (`1`–`12`) |
| `$today.year` | Year as an unpadded integer string (e.g. `2026`) |
| `$today+Nd` / `$today-Nd` | Date offset in local time; optional `.day`, `.month`, `.year`, `.iso` |
| `$timestamp` | One millisecond stamp for the whole run |
| `$random.uuid` | UUID from the run seed |
| `$random.email` | Email address from the run seed |
| `$random.int` | Integer from 0 to 999999 |
| `$random.digits` | Six decimal digits, as text |
| `$random.word` | One lowercase word |
| `$random.name` | A first name and a last name |

Rules:

- A token ends at the first character that cannot be part of it, so it may
  sit inside a longer string.
- A string that is exactly one token keeps the value's type
  (`"$vars.count"` may be a number). A token inside a longer string is
  stringified.
- Paths walk into maps and lists: `$vars.user.name`, `$steps[0].items[2].id`.
- A missing `$vars` / `$steps` / `$params` value fails the step (except a
  `require` path, which fails the rule with its own message).
- `$today` and `$today.iso` both resolve to the device's local calendar
  date as `YYYY-MM-DD` (zero-padded month and day). They never include a
  time-of-day or timezone suffix. `$today.day`, `$today.month`, and
  `$today.year` are unpadded integer strings in that same local calendar.
- Each run has a seed. With a seed set, `$random.*` values are
  **deterministic and repeatable within the same runtime**, in the order
  the tokens are resolved. The same seed is **not** required to produce
  identical values across different runtimes (for example Dart/Flutter vs
  JavaScript/Web). The seed is part of the run result.
- `extract` copies fields from the step result into `$vars`. Later extracts
  with the same name overwrite earlier ones. Null extracted values are not
  stored.

## Assertions

`require` runs before the action; `expect` runs on the step result. Every
field on a rule that is present must hold (AND). Rules run in order; the
first failure wins.

| Field | Passes when |
| --- | --- |
| `equals` | Value equals the given non-null value |
| `notEquals` | Value differs from the given non-null value |
| `notEmpty` | Value is present and non-empty (see below) |
| `min` / `max` | Value is a number within the bound |
| `oneOf` | Value is one of the listed values |
| `contains` | Text contains it, or any list entry does |
| `matches` | Value's text matches the regular expression |
| `message` | Replaces the generated failure text |

`equals` and `notEquals` require a non-null value (string, number, boolean,
array, or object). The schema rejects `equals: null` and `notEquals: null`.
To assert that a value is present and non-empty, use `notEmpty: true`.
Format 1.0 has no matcher that asserts a value is null or missing.

`notEmpty` (`true`):

- Fails for `null` or a missing path.
- On strings, trims whitespace first (`value.trim()`); whitespace-only
  strings such as `"   "` fail.
- Requires a non-empty array/list or object/map.
- Passes for numbers and booleans.

A `require` `path` must be one whole `$vars` or `$steps[N]` token. An
`expect` `path` is a dotted path into the step result.

## When

`when.visible`, `when.notVisible`, and `repeat.whileVisible` depend on the
UI runtime. All listed conditions are AND. `visible` and `notVisible` are
mutually exclusive: exactly one of them MAY be set, never both. At least
one of `platform`, `visible`, or `notVisible` is required.

| Field | Meaning |
| --- | --- |
| `platform` | Run only on these platforms (`ios`, `android`, `web`, `macos`, `windows`, `linux`) |
| `visible` | Finder that must be visible |
| `notVisible` | Finder that must not be visible |
| `timeoutSeconds` | Wait budget for the finder (default `0` = current frame; fractional seconds allowed) |
| `skipGroup` | When the gate fails, also skip later steps that share `group` |

Evaluation order:

1. Check `platform` first (no UI wait).
2. Then check `visible` / `notVisible` against the UI, honouring
   `timeoutSeconds`.

An unmet gate records `skipped` and does not run the action.

## Repeat

Exactly one of `times` or `whileVisible` is required.

| Field | Meaning |
| --- | --- |
| `times` | Run the action this many times (≥ 1) |
| `whileVisible` | Keep running while this finder is visible |
| `max` | Cap for `whileVisible` (default `20`) |

For `whileVisible`:

1. Interpolate the finder **once** before the loop.
2. Check visibility **before each** iteration, without waiting.
3. `max` defaults to `20`. Reaching `max` is **not** an error.
4. Zero iterations are allowed when the finder is already not visible.

The step result includes `iterations`. `ui.runFlow` must not carry `repeat`.

## Shared flows

`ui.runFlow` is expanded before the run:

1. Read `flowId`; other params become `$params` for the child.
2. Substitute `$params` in the child's steps.
3. Inline the child, prefixing step ids with `{callerId}__`.
4. Depth must not exceed 5; cycles are rejected.
5. The caller's `when`, when present, gates the first inlined step with
   `skipGroup: true` so a failed gate skips the whole fragment group.

## Timeouts

| Source | Applies to |
| --- | --- |
| Step `timeoutSeconds` | Whole handler (wins over the global default) |
| Global runner default | Every step without its own budget |
| Finder `timeoutSeconds` | Waiting for a match |
| `when.timeoutSeconds` | Waiting for a when finder |

Timeout fields that take seconds **MUST** accept fractional values (for
example `0.2`). Runners **MUST NOT** truncate fractions to whole seconds
when converting to a duration (convert via milliseconds, e.g. round
`seconds * 1000`).

`ui.confirm` and `ui.ask` have no step deadline. A deadline that elapses
fails the step and names the budget; the handler may still finish in the
background.

## Errors

- **blocked**: a `require` rule failed before the action.
- **failed**: the action threw, timed out, or an `expect` rule failed.
- **skipped**: `when` failed, the step was interrupted by stop/cancel, or
  the step was left unrun after a stop / skip-group / earlier hard failure.
- **flaky**: succeeded only after a `retry` attempt.

Reports **MUST** count every `failed` and `blocked` step even when
`continueOnFail` lets the flow end `pass`.

Failure messages should name the step, the rule or finder, and the value
observed when practical.

## Extensions

Platform-specific data lives under `extensions` at catalog, flow, or step
level:

```json
{
  "fannyFlow": "1.0",
  "extensions": {
    "flutter": { "assetBundle": "main" }
  },
  "flows": [
    {
      "id": "demo",
      "name": "Demo",
      "extensions": {
        "flutter": { "binding": "WidgetsFlutterBinding" }
      },
      "steps": [
        {
          "id": "tap",
          "name": "Tap",
          "action": "ui.tap",
          "params": { "text": "Go" },
          "extensions": {
            "flutter": { "forcePointer": true },
            "web": { "selector": "#go" }
          }
        }
      ]
    }
  ]
}
```

Rules:

1. Each key under `extensions` is a **platform namespace** (for example
   `flutter`, `web`, `ios`).
2. The value of a namespace is an object whose fields that platform defines.
3. A runner **must ignore** namespaces it does not implement, without
   failing the catalog.
4. A runner **must not** require an `extensions` block for 1.0 catalogs.
5. Portable keys stay at the top level of the flow or step; do not move
   them under `extensions`.

Fanny accepts any namespace and currently ignores all of them at run time.
Existing catalogs without `extensions` stay valid.

## Web runtime mapping

How format `1.0` maps when a runner targets the web (for example a
browser DOM host):

| Concern | Web behaviour |
| --- | --- |
| `identifier` | Matches the `data-testid` attribute by default. The host or SDK may configure a different attribute name. |
| `extensions.web.selector` | A CSS selector. When present on a step, it takes priority over other finders on web. |
| `ui.hideKeyboard` | Removes focus from the currently active element (`blur()`). |
| `ui.back` | Invokes `history.back()`. |
| Flutter-only finders | Finders that need Flutter (for example `type` / registered widget types, `key`, `icon`, `withinKey`, `withinType`, `scopeType`) report status `"unsupported"` on web. |
