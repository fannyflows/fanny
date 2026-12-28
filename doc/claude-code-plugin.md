<!-- Linked from README.md. Installing Fanny's skills as a Claude Code plugin. -->

# Claude Code plugin

Fanny's four skills install from this repository as one Claude Code plugin.
They are the same skills as [`skills/`](../skills).

## Install

In a Claude Code session:

```
/plugin marketplace add lovemydocs/fanny
/plugin install fanny@fanny
```

On Claude Code 2.1.275 or later, one command adds the marketplace and
installs the plugin:

```
/plugin install fanny --marketplace lovemydocs/fanny
```

Or from a shell:

```sh
claude plugin marketplace add lovemydocs/fanny
claude plugin install fanny@fanny
```

The marketplace name and the plugin name are both `fanny`. After install,
the skills are available as `/fanny:fanny-flow`, `/fanny:fanny-setup`,
`/fanny:fanny-host-hooks`, and `/fanny:fanny-migrate`.

| Skill | Ask it for |
| --- | --- |
| `fanny-flow` | A flow: write one, extend one, or fix a step from a failure report |
| `fanny-setup` | Wiring Fanny into an app, or repairing a wiring that is already there |
| `fanny-host-hooks` | Teaching Fanny your design system when a step cannot reach a widget |
| `fanny-migrate` | Porting an `integration_test`, Patrol or Maestro suite into flows |

`dart run fanny:fanny_skill --install` still copies the same folders into
`.claude/skills/`. Use one install path, not both, so a skill is not loaded
twice. The installer and the other editors are on [Skills](skills.md).

## Update

```
/plugin marketplace update fanny
```

A new session, or `/reload-plugins`, picks up the updated skills.
