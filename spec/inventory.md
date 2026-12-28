# Flow Format 1.0 inventory

Every key a flow catalog accepts in format 1.0.

- **Portable**: meaningful to any runner that implements the format.
- **Flutter-specific**: depends on Flutter widgets, `ValueKey`s, or the
  host app that embeds Fanny.

## Catalog

| Key | Portability | Meaning |
| --- | --- | --- |
| `$schema` | Portable | JSON Schema URL for editor validation and autocompletion. |
| `fannyFlow` | Portable | Format version as `major.minor`; `1.0` when omitted. |
| `flows` | Portable | The flows in the catalog. |
| `extensions` | Portable | Platform namespaces; unknown ones are ignored. |

## Flow

| Key | Portability | Meaning |
| --- | --- | --- |
| `id` | Portable | Unique flow identifier. |
| `name` | Portable | Display name. |
| `description` | Portable | What the flow covers. |
| `domain` | Portable | Feature grouping. |
| `layer` | Portable | `ui` for interface flows, `mw` for handler flows. |
| `mutates` | Portable | Whether the flow changes data. |
| `excludeFromRunAll` | Portable | Leave the flow out of batch runs. |
| `hidden` | Portable | Fragment only reachable through `ui.runFlow`. |
| `tags` | Portable | Labels for filtering. |
| `steps` | Portable | Ordered steps. |
| `extensions` | Portable | Platform namespaces; unknown ones are ignored. |

## Step

| Key | Portability | Meaning |
| --- | --- | --- |
| `id` | Portable | Step identifier, unique within the flow. |
| `name` | Portable | Display name. |
| `caption` | Portable | Subtitle shown in demo mode. |
| `action` | Portable | Action to run. See [Actions](#actions). |
| `params` | Portable | Arguments for the action. See [Params and finders](#params-and-finders). |
| `extract` | Portable | Map of variable name to a path in the step result. |
| `require` | Portable | Assertions checked before the step runs. |
| `expect` | Portable | Assertions checked on the step result. |
| `continueOnFail` | Portable | Keep going after a failed or blocked step. |
| `alwaysRun` | Portable | Run even after a stop or abort. |
| `retry` | Portable | Extra attempts after a failure. |
| `timeoutSeconds` | Portable | Deadline for the step. |
| `group` | Portable | Group name used by `when.skipGroup`. |
| `when` | Portable | Condition for running the step. |
| `repeat` | Portable | Run the action more than once. |
| `extensions` | Portable | Platform namespaces; unknown ones are ignored. |

## Params and finders

| Key | Portability | Meaning |
| --- | --- | --- |
| `text` | Portable | Finder text, or for `ui.enterText` the string to type (not a finder). |
| `key` | Flutter-specific | Flutter `ValueKey` value. |
| `type` | Flutter-specific | Widget type registered by the host. |
| `icon` | Flutter-specific | Icon name resolved by the host. |
| `label` | Portable | Accessibility label or tooltip. |
| `identifier` | Portable | Accessibility identifier. Exact match. |
| `below` | Portable | Finder for an element this one sits below. |
| `above` | Portable | Finder for an element this one sits above. |
| `leftOf` | Portable | Finder for an element this one sits to the left of. |
| `rightOf` | Portable | Finder for an element this one sits to the right of. |
| `textRegex` | Portable | Regular expression matched against visible text and the accessibility label. |
| `checked` | Portable | Match a checkbox, switch, or radio by checked state. |
| `selected` | Portable | Match a chip, tab, or list tile by selected state. |
| `withinKey` | Flutter-specific | Search inside the widget with this `ValueKey`. |
| `withinType` | Flutter-specific | Search inside a widget of this registered type. |
| `enabled` | Portable | Wait until the element is enabled. |
| `visible` | Portable | Require the element to be visible. |
| `ignoreCase` | Portable | Case-insensitive text match. |
| `exactText` | Portable | Whole-string text match. |
| `timeoutSeconds` | Portable | How long to wait for the element (fractional seconds allowed). |
| `unique` | Portable | Fail unless exactly one element matches. |
| `force` | Flutter-specific | Skip the Flutter hit-test check for covered targets. |
| `index` | Portable | Which match to use. |
| `message` | Portable | Prompt body for `ui.confirm` and `ui.ask`. |
| `title` | Portable | Prompt title. |
| `yes` | Portable | Confirm button label. |
| `no` | Portable | Decline button label. |
| `hint` | Portable | Input hint for `ui.ask`. |
| `initial` | Portable | Initial input for `ui.ask`. |
| `l10n` | Portable | Translation key resolved by the host. |
| `flowId` | Portable | Flow to inline with `ui.runFlow`. |
| `fromKey` | Flutter-specific | `ValueKey` of the widget to drag. |
| `toKey` | Flutter-specific | `ValueKey` of the drop target. |
| `placement` | Portable | Drop position relative to the target. |
| `holdMs` | Portable | Press-and-hold duration. |
| `settleMs` | Portable | Pause after a drop. |
| `direction` | Portable | Swipe or scroll direction. |
| `dialogType` | Flutter-specific | Registered widget type of a dialog. |
| `primaryType` | Flutter-specific | Registered widget type of the primary button. |
| `secondaryType` | Flutter-specific | Registered widget type of the secondary button. |
| `button` | Portable | Which dialog button to press. |
| `thanKey` | Flutter-specific | `ValueKey` of the widget that must sit lower. |
| `textIndex` | Portable | Which text inside the element to read. |
| `scopeType` | Flutter-specific | Registered widget type bounding the search. |
| `ignoreWhileLoading` | Flutter-specific | Keep waiting while the scope shows a host-defined loader. |
| `failOnError` | Portable | Fail the audit step when issues are found. |
| `failOnIssues` | Portable | Alias of `failOnError` for `ui.auditA11y`. |
| `minTargetSize` | Portable | Minimum touch target size. |
| `checkContrast` | Portable | Whether to check text contrast. |
| `checks` | Portable | Accessibility checks to run. |
| `name` | Portable | Name of a `ui.screenshot` capture. |
| `caption` | Portable | Caption stored with a capture. |
| `pixelRatio` | Portable | Capture scale. |
| Other keys | Flutter-specific | Passed through to `app.*` host handlers, or to a `ui.runFlow` fragment as `$params`. |

## Nested finders

| Key | Portability | Meaning |
| --- | --- | --- |
| `text` | Portable | Visible text. |
| `key` | Flutter-specific | Flutter `ValueKey` value. |
| `type` | Flutter-specific | Widget type registered by the host. |
| `icon` | Flutter-specific | Icon name resolved by the host. |
| `label` | Portable | Accessibility label or tooltip. |
| `identifier` | Portable | Accessibility identifier. Exact match. |
| `l10n` | Portable | Translation key resolved by the host. |
| `textRegex` | Portable | Regular expression matched against visible text and the accessibility label. |
| `checked` | Portable | Match by checked state. |
| `selected` | Portable | Match by selected state. |

## Assertions

| Key | Portability | Meaning |
| --- | --- | --- |
| `path` | Portable | Token (`require`) or result path (`expect`). |
| `equals` | Portable | Value must equal the given non-null value. |
| `notEquals` | Portable | Value must differ from the given non-null value. |
| `notEmpty` | Portable | Value must be present and non-empty (strings trimmed; numbers/booleans pass). |
| `min` | Portable | Lower bound. |
| `max` | Portable | Upper bound. |
| `contains` | Portable | Substring or list member. |
| `oneOf` | Portable | Allowed values. |
| `matches` | Portable | Regular expression. |
| `message` | Portable | Custom failure text. |

## When

| Key | Portability | Meaning |
| --- | --- | --- |
| `platform` | Portable | Platforms the step runs on. |
| `visible` | Portable | Run only if this element is visible. |
| `notVisible` | Portable | Run only if this element is not visible. |
| `skipGroup` | Portable | Also skip later steps in the same `group`. |
| `timeoutSeconds` | Portable | How long to wait for the condition. |

## Repeat

| Key | Portability | Meaning |
| --- | --- | --- |
| `times` | Portable | Fixed number of runs. |
| `whileVisible` | Portable | Repeat while this element is visible. |
| `max` | Portable | Upper limit for `whileVisible`. |

## Variables

| Token | Portability | Meaning |
| --- | --- | --- |
| `$vars.name` | Portable | Value stored by an earlier `extract`. |
| `$steps[N].name` | Portable | Value extracted by step `N`. |
| `$params.name` | Portable | Value passed by the calling `ui.runFlow` step. |
| `$today`, `$today.iso`, `$today+Nd`, `$today-Nd` | Portable | Local `YYYY-MM-DD`; optional `.day`, `.month`, `.year` (unpadded) or `.iso`. |
| `$timestamp` | Portable | Millisecond stamp shared by the whole run. |
| `$random.uuid` | Portable | UUID from the run seed. |
| `$random.email` | Portable | Email address from the run seed. |
| `$random.int` | Portable | Integer from 0 to 999999, from the run seed. |
| `$random.digits` | Portable | Six decimal digits from the run seed, as text. |
| `$random.word` | Portable | One lowercase word from the run seed. |
| `$random.name` | Portable | A first name and a last name from the run seed. |
| `name.field`, `name[0]` | Portable | Path into an object or list value. |

## Actions

| Action | Portability | Meaning |
| --- | --- | --- |
| `ui.tap` | Portable | Tap an element. |
| `ui.doubleTap` | Portable | Double tap an element. |
| `ui.longPress` | Portable | Long press an element. |
| `ui.enterText` | Portable | Type into a text field. |
| `ui.waitFor` | Portable | Wait for an element. |
| `ui.waitUntilGone` | Portable | Wait for an element to disappear. |
| `ui.readText` | Portable | Read text from an element. |
| `ui.selectOption` | Flutter-specific | Open a dropdown by `ValueKey` and pick an option. |
| `ui.confirmDialog` | Flutter-specific | Answer a dialog found by registered widget types. |
| `ui.confirm` | Portable | Ask the person to confirm. |
| `ui.ask` | Portable | Ask the person for text. |
| `ui.scrollUntilVisible` | Portable | Scroll until an element is visible. |
| `ui.drag` | Flutter-specific | Drag between two `ValueKey`s. |
| `ui.swipe` | Portable | Swipe in a direction. |
| `ui.auditScreen` | Flutter-specific | Report Flutter layout overflows and framework errors. |
| `ui.auditA11y` | Portable | Check accessibility. |
| `ui.assertAbove` | Flutter-specific | Check the vertical order of two `ValueKey`s. |
| `ui.hideKeyboard` | Portable | Dismiss the keyboard. |
| `ui.back` | Portable | Go back. |
| `ui.screenshot` | Portable | Capture a named screenshot. |
| `ui.runFlow` | Portable | Inline another flow. |
| `app.*` | Flutter-specific | Handler registered by the host app. |
