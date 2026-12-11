---
name: easy-chd-monitor
description: Follow or control a conversion that is running in the Easy CHD app (progress, time left, pause, resume, cancel) through its easy-chd MCP tools. Use when the user asks how the Easy CHD conversion is going, or to pause, resume, stop or cancel it.
argument-hint: "[status | pause | resume | cancel | wait]"
allowed-tools: mcp__easy-chd__get_status, mcp__easy-chd__wait_for_run, mcp__easy-chd__get_results, mcp__easy-chd__pause, mcp__easy-chd__resume
---

<!-- Installed by Easy CHD ("Agents (MCP)" → "Install skills"). Installing again replaces this file. -->

# Follow and control an Easy CHD conversion

The user asked: $ARGUMENTS

Start with `get_status`. If the `easy-chd` tools are missing or fail, use
the `easy-chd-troubleshoot` skill.

## How it is going

`phase` says where the app is:

| `phase` | Meaning |
|---|---|
| `noFolder`, `ready` | Nothing is running. `ready`: games are open and waiting. |
| `scanning` | Looking for games in a folder. |
| `converting` | A run is going. |
| `paused` | Paused: the running games finished; the rest wait for resume. |
| `finished` | The last run ended (finished or cancelled). |

During a run, `run` has `completed` / `total` games, `percent`,
`elapsedSeconds`, `remainingSeconds` (null for the first seconds, until there
is an estimate) and `converting`: each game in progress with its `step`
(`compressing` or `verifying`) and `percent`. `awaitingConfirmation` true
means the app is asking the user to confirm deleting originals: tell them to
answer in the app.

Answer in one or two lines: e.g. "3 of 8 games done (41%), about 12 minutes
left; now compressing Game X (63%)".

## Pause, resume, cancel

- **Pause** → `pause`. The games being converted **finish first**; no new
  game starts. Tell the user it may take a few minutes to really stop.
- **Resume** → `resume`.
- **Cancel** → first confirm with the user: it stops chdman at once and
  deletes the unfinished `.chd` files (finished games and the original files
  are kept). Only after their "yes", call `cancel`.

## Wait until it ends

Call `wait_for_run` with `timeout_seconds: 120` while `timedOut` is true,
with one short progress line between calls. When the run ends, call
`get_results` and summarize: converted, failed (with `reason`), skipped,
space saved and time.
