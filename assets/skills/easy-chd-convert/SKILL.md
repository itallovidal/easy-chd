---
name: easy-chd-convert
description: Convert PS2/PS1 disc images (.iso, .cue/.bin) to .chd with the Easy CHD app, through its easy-chd MCP tools. Use when the user asks to convert games, a folder of games or one game to CHD, or to compress their ISO/BIN files with Easy CHD.
argument-hint: "[folder or game path]"
allowed-tools: mcp__easy-chd__get_status, mcp__easy-chd__list_games, mcp__easy-chd__open_folder, mcp__easy-chd__open_game, mcp__easy-chd__set_options, mcp__easy-chd__start_conversion, mcp__easy-chd__wait_for_run, mcp__easy-chd__get_results
---

<!-- Installed by Easy CHD ("Agents (MCP)" → "Install skills"). Installing again replaces this file. -->

# Convert games with Easy CHD

Easy CHD is a desktop app the user is looking at. Its `easy-chd` MCP tools
drive the open window: whatever you do shows up on screen. Conversions take
a few minutes per game.

What to convert: $ARGUMENTS

## Steps

1. **Check the app.** Call `get_status`.
   - If the `easy-chd` tools are missing or the call fails, stop and use the
     `easy-chd-troubleshoot` skill.
   - If `chdman.found` is false, or `chdman.supportsIso` is false and there
     are `.iso` files, tell the user what to install (see
     `easy-chd-troubleshoot`) and stop.
   - If `phase` is `converting` or `paused`, a run is already going: do not
     start another one; follow it with the `easy-chd-monitor` skill.
2. **Open what to convert**, always with an **absolute** path:
   - a folder → `open_folder` (it includes every subfolder);
   - one `.iso` or `.cue` → `open_game`.
   - If the user did not say where the games are, ask. Do not guess paths.
3. **Show the list.** From the answer (or `list_games`), tell the user how
   many games `will_convert`, how many are `already_converted` (skipped) and
   which ones `cannot_convert` and why (`problem`). If nothing will convert,
   say so and stop.
4. **Options.** Leave them as they are unless the user asked:
   - `concurrency` 2 converts two games at once (good on fast disks).
   - `delete_originals`: **only** turn it on when the user clearly asked in
     this conversation to delete the original files. Even then, Easy CHD
     asks the user on screen before starting; tell them to look at the app.
     Never turn it on to save space on your own.
5. **Start.** Call `start_conversion`.
   - `started`: go on.
   - `awaiting_confirmation`: the app is asking the user about deleting the
     originals. Tell them, then keep going with `wait_for_run`.
   - `declined` / `changed_meanwhile`: the user said no or the list changed;
     report it and stop.
6. **Wait.** Call `wait_for_run` with `timeout_seconds: 120` again and again
   while `timedOut` is true. Between calls, give the user one short line
   (games done of total, percent, time left from
   `status.run.remainingSeconds`). Do not flood the chat.
   - If `status.phase` becomes `paused`, the user paused it in the app: say
     so and stop waiting.
7. **Report.** Call `get_results` and summarize: games converted, failed
   (with `reason`), skipped, space saved (`totals.savedBytes`,
   `totals.savedPercent`) and the time taken. Mention any `notes` such as
   fixed `.cue` files.

## Rules

- Never delete, move or rename the user's game files yourself; Easy CHD
  does all the file work.
- Do not change the folder or options while a run is going (the tools
  refuse it anyway).
- To pause, resume or cancel, use the `easy-chd-monitor` skill. Ask the user
  before cancelling.
