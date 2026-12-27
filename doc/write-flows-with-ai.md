<!-- Linked from README.md. -->

# Write a flow with AI

**You do not have to write the JSON yourself.** Describe the journey in plain
words and let a model turn it into a flow Fanny can run.

There are four routes. None of them asks you to integrate anything beyond one
call in your app, and they differ only in how much the model can see:

|  | [Agent in your editor](skills.md) | [Any chat model](ai-flow-prompt.md) | [Agent + running app](service-extensions.md) | [Agent over MCP (`fanny_mcp`)](mcp.md) |
| --- | --- | --- | --- | --- |
| Setup | one command, once | none | the one command, plus one call in your app | that one call, plus an `mcp.json` entry |
| Who fills the blanks | the skill, from your code | you, by hand | the skill, from your code **and** the live screen | the agent, from the live screen (and your code, with the skills) |
| Missing `ValueKey` | offers to add it | you add it | offers to add it | names it from the exact finder error |
| Checked before you restart | yes, by the linter | you check it | by the linter **and** by running the flow | by running the flow inline, then the linter |
| Sees the app on screen | no — you paste the outline | no — you paste the outline | yes, `ext.fanny.outline` | yes, one compact line per widget |
| Fixes its own failures | you paste the report back | you paste the report back | reads `ext.fanny.report` itself | reads the report and its `selectorRepair` patch |
| Works with | Claude Code, Cursor, Copilot, Codex, … | Claude, ChatGPT, Gemini, Grok, Copilot, local | any agent that can reach the Dart VM Service | any MCP client: Copilot, Cursor, Claude Code, Windsurf, … |

Why any of them beats recording a session: a recording only knows what your
finger touched. A model can use a `ValueKey` straight from your code, call
your own `app.*` handler for setup, reuse a fragment with `ui.runFlow`, and
add an `expect` so the step actually asserts something.

## Skills in your editor

**The skills ship inside the package**, so installing them is one command and
no file copying:

```sh
dart run fanny:fanny_skill --install
```

Claude Code can also install the same folders as a plugin:
[Claude Code plugin](claude-code-plugin.md). Use one install path, not both.

| Skill | Ask it for |
| --- | --- |
| [`fanny-flow`](../skills/fanny-flow) | A flow: write one, extend one, or fix a step from a failure report |
| [`fanny-setup`](../skills/fanny-setup) | Wiring Fanny into an app, or repairing a wiring that is already there |
| [`fanny-host-hooks`](../skills/fanny-host-hooks) | Teaching Fanny your design system when a step cannot reach a widget |
| [`fanny-migrate`](../skills/fanny-migrate) | Porting an `integration_test`, Patrol or Maestro suite into flows |

Then ask for a flow the way you would ask a colleague: *add a Fanny flow that
signs in and archives the inbox*. The skill reads your `ValueKey`s, your
registered types and your `app.*` handlers out of the source, writes the
catalog, and runs the linter before handing it back — see [skills.md](skills.md)
for the other agents it installs into, and [ai-flow-examples.md](ai-flow-examples.md)
for four journeys end to end, including a step that misses and gets fixed.

## Any chat model

**With no agent at all**, paste [one prompt](ai-flow-prompt.md) into the chat
you already have open, with the screen outline under it. Nothing to integrate:
no plugin, no API key, no "AI mode" in the package, and this route needs no
MCP server either. `dart run fanny:fanny_context` fills the prompt's blanks
from your source, and `dart run fanny:fanny_lint assets/dev_flows` checks the
reply before you restart.

## Agent + running app

**With the [service surface](service-extensions.md) registered**, the loop
closes: the agent reads the live screen, starts the flow, reads the failure
and fixes it without a person in the middle.

Prefer a standard MCP client? See
[Drive the app from an AI agent (MCP)](mcp.md).
