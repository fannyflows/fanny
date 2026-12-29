## 0.1.3

- Adds the `test-automation` topic on pub.dev.

## 0.1.2

- Pubspec description and documentation URL point at Fanny Flows docs.
- No longer depends on fanny, so it installs as a plain Dart package.

## 0.1.1

- Depends on Fanny ^1.8.0.
- README leads with “Explore with AI. Replay without it.” — the agent authors
  flows; HUD and CI replay them without a model.
- `fanny_recording` records the agent's `fanny_step` calls and exports them as
  a Fanny flow with `action: "export"`. `fanny_step` accepts `expect` checks.
- Tools return `structuredContent` with a declared `outputSchema`.
- Add a package example, document the public VM client API, and enforce
  `dart format` in CI.

## 0.1.0

- Initial MCP stdio bridge for Fanny ^1.7.0, with compact screen outlines,
  read-only defaults, and support for rotating VM Service URI files.
- After the first screen, `fanny_step` returns an outline diff (`+` added,
  `-` removed, `~` changed). `fanny_outline` and `outline: "full"` still
  return the full outline. `fanny_close` clears the stored screen.
- Text taken from the running app is marked as untrusted data, not
  instructions, in tool responses and in the server instructions.
