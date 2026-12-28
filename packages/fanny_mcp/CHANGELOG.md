## Unreleased

- Depends on Fanny ^1.8.0.
- README leads with “Explore with AI. Replay without it.” — the agent authors
  flows; HUD and CI replay them without a model.
- `fanny_recording` records the agent's `fanny_step` calls and exports them as
  a Fanny flow with `action: "export"`. `fanny_step` accepts `expect` checks.
- Tools return `structuredContent` with a declared `outputSchema`.

## 0.1.0

- Initial MCP stdio bridge for Fanny ^1.7.0, with compact screen outlines,
  read-only defaults, and support for rotating VM Service URI files.
