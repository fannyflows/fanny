<!-- Linked from README.md. Companion detail lives in packages/fanny_mcp. -->

# Drive the app from an AI agent (MCP)

Some tools put a model in every run: you pay per execution, and the same
journey can behave differently each time. Fanny uses the agent to
[author and repair](recording.md) flows, then replays them as plain JSON —
deterministic, with no model and no per-run cost. Recording and exporting a
flow from an agent needs **fanny 1.8.0 or later**.

[**`fanny_mcp`**](../packages/fanny_mcp) is Fanny's companion package. It
turns the [service surface](service-extensions.md) into a standard
[MCP](https://modelcontextprotocol.io) server, so Copilot, Cursor, Claude Code
or any MCP client can work on the app you already have running, the same way
your QA team does. It runs as a **separate executable**: Fanny keeps its
zero-dependency footprint, and nothing from `fanny_mcp` ships in your build.

## What an agent can do with it

- **See the screen.** `fanny_outline` returns one compact line per widget,
  such as `type=AppButton text="Sign in" key=signInButton`, instead of raw
  JSON, so it costs far fewer tokens.
- **Act, and wait for the UI to settle.** `fanny_step` runs one `ui.*` action
  and returns a *stable* snapshot of the screen that follows, so the client
  does not guess when an animation or navigation has finished. The first
  snapshot is the full outline. Later steps return a diff (`+` added, `-`
  removed, `~` changed). `fanny_outline`, or `outline: "full"`, returns the
  whole screen again.
- **Treat app text as data.** Labels, values, logs, errors and outline rows
  from the running app are wrapped as untrusted data. They are not
  instructions.
- **Write a flow and prove it.** `fanny_run` runs the JSON the agent just drafted
  inline, and `fanny_report` says which step passed. Only a flow that ran
  green reaches `assets/dev_flows/`.
- **Fix a broken flow.** A failed step keeps its exact finder error (`exists=0`
  vs. ambiguous) and the deterministic
  [`selectorRepair`](selector-repair.md) patch, so the agent repairs the
  selector instead of guessing. In the HUD, **Apply & rerun** applies that
  suggestion to a session copy of the flow.
- **Record its own steps as a flow.** `fanny_recording` captures the agent's
  `fanny_step` calls and exports a lint-clean flow with stable finders. See
  [Record a flow and export it](../packages/fanny_mcp/README.md#6-record-a-flow-and-export-it).
  Results also come as
  [structured content](../packages/fanny_mcp/README.md#structured-results).
- **Check a release.** It can run the **Run All** catalog and capture
  screenshots with `fanny_shot`.

## Try it in three steps

1. Register the surface next to your other Fanny wiring with
   `registerFannyServiceExtensions();`.
2. Run the app and write its VM Service URI to a file the bridge rereads on
   every restart:
   `flutter run --vmservice-out-file=.fanny-vm-uri`. Add `.fanny-vm-uri` to
   your `.gitignore`, because it holds the local VM Service token.
3. Use Dart **3.8 or newer**. Install the bridge once, then register it with
   your agent:

   ```sh
   dart pub global activate fanny_mcp
   ```

   For Copilot in VS Code, put this in `.vscode/mcp.json`:

   ```json
   {
     "servers": {
       "fanny": {
         "type": "stdio",
         "command": "fanny_mcp",
         "args": [
           "--vm-service-uri-file",
           "${workspaceFolder}/.fanny-vm-uri"
         ]
       }
     }
   }
   ```

   Then ask: *"Use `fanny_ping` and tell me which actions and flows the app has."*

   To run the bridge from a local checkout instead of pub.dev:

   ```sh
   dart pub global activate --source path /path/to/fanny/packages/fanny_mcp
   ```

   Or, from the repository root, resolve dependencies with
   `cd packages/fanny_mcp && dart pub get` and point the client at
   `dart run bin/fanny_mcp.dart` with `cwd` set to `packages/fanny_mcp`.

**Safe by default.** The bridge starts **read-only**: it can inspect, but it
cannot tap, type or run flows until you add `--allow-mutations`. `fanny_ping`
tells the agent which mode it is in and how to change it. It only connects to
a loopback VM Service, it opens no port, and it sends nothing to the cloud.

The [`fanny_mcp` README](../packages/fanny_mcp) has the setup for Cursor,
Claude Code and other clients, every tool and option, troubleshooting, and
**eight recipes on the example app**:

- [Write and validate a flow](../packages/fanny_mcp/README.md#3-write-a-new-flow-and-validate-it)
- [Explore the app](../packages/fanny_mcp/README.md#1-explore-the-app)
- sign in by prompt
- diagnose a failure
- Run All
- [Record and export a flow](../packages/fanny_mcp/README.md#6-record-a-flow-and-export-it)
- review screenshots
- read-only mode
