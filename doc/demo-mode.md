# Demo mode

Demo is a third run pace beside **Follow** and **Fast**. It plays the same
QA flows as a polished live demo: human typing, visible taps, smooth
scrolling, a short pause after each action, and a lower-third subtitle —
without changing the flow JSON.

## Turn it on

- **HUD:** Tools → Pace → **Demo** (next to Follow and Fast).
- **Code:** set `UiFlowConfig.pace.value = UiFlowPace.demo` (or pass
  `pace: UiFlowPace.demo` to `UiFlowConfig.configure`) before you launch
  the flow.

Follow and Fast stay exactly as they are.

## What you see

| Cue | Behaviour |
| --- | --- |
| Typing | Characters appear one by one |
| Tap / long-press | Finger dot and ripple at the target |
| Scrolling | Smooth `ensureVisible` motion |
| Dwell | Short pause after each action so the result is readable |
| Subtitle | Lower-third text for the current step |

While Demo is running, the HUD chrome is hidden so the screen is clean for
recording. To stop:

- Tap the screen to reveal **Stop demo**, then tap the pill
- Android system back
- Escape
- Long-press the top safe strip

When the run ends or is stopped, the HUD comes back.

## Subtitles

Demo narrates each step’s `name` by default. Add an optional step field
`caption` when you want different subtitle copy in Demo only — Follow and
Fast ignore it.

```json
{
  "id": "open_board",
  "name": "Open the board",
  "caption": "Here’s the field board",
  "action": "ui.tap",
  "params": { "key": "boardTab" }
}
```

## Loop

Set `UiFlowConfig.demoLoop = true` (or `demoLoop: true` on
`UiFlowConfig.configure`) before launching. When the flow finishes — or a
step fails quietly — Demo starts again from the first step. Stop ends the
loop. Flow files do not need a loop flag.

## Failures

Demo does not show a red failure report on screen. A failing step is
recorded in the run results as usual, then skipped so the demo can continue;
with `demoLoop`, the loop restarts instead. Assertions and non-visual steps
still run the same as in Follow and Fast.
