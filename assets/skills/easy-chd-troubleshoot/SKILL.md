---
name: easy-chd-troubleshoot
description: Find out why Claude cannot connect to the Easy CHD app (app closed, MCP server not added, wrong token, port in use) or why it cannot convert (chdman missing or too old, games with problems), and tell the user how to fix it. Use when the easy-chd tools are missing or fail, or the user says Easy CHD and Claude do not work together.
allowed-tools: mcp__easy-chd__get_status, mcp__easy-chd__list_games
---

<!-- Installed by Easy CHD ("Agents (MCP)" → "Install skills"). Installing again replaces this file. -->

# Troubleshoot Easy CHD and its agent connection

Go down the list and stop at the first problem you find. Explain the fix in
plain words; the user does the steps in the app.

**Never show the token** (the long text after `Bearer`) in your answers or
in commands you print: refer to it as "the token".

## 1. Do the tools work?

If `mcp__easy-chd__get_status` is available, call it.

- It answers → the connection is fine. Go to step 4.
- The tools are not there, or the call fails → step 2.

## 2. Is Easy CHD added to Claude Code?

Run `claude mcp list` and look for `easy-chd`.

- **Not listed**: the user must open Easy CHD, click the robot icon
  (**Agents (MCP)**) at the top right, click **Copy command** and run that
  command in a terminal. Then start a new Claude Code session (or run
  `/mcp`).
- **Listed but failed / not connected** → step 3.

## 3. Can Claude Code reach the app?

Run (no token needed):

```
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:47823/mcp
```

(On Windows use `curl.exe`. If the user changed the port with `mcpPort` in
Easy CHD's settings.json, use that port, as shown in the Agents dialog.)

- `000` (no answer): **Easy CHD is not open**, or it uses another port. Ask
  the user to open it. If it is open, the Agents dialog says why agents
  cannot connect:
  - "Port … is already in use": another Easy CHD window is open (close the
    extra one), or another program uses that port. The port can be changed
    with `"mcpPort": <number>` in settings.json (Linux:
    `~/.local/share/io.github.easychd.easy_chd/settings.json`, Windows:
    `%APPDATA%\io.github.easychd\Easy CHD\settings.json`); then add the
    server again with the new command from the dialog.
- `403`: the app is running, so the problem is **the token**. It happens
  after "New token" was clicked in the Agents dialog. Fix:
  `claude mcp remove easy-chd`, then run the command copied from the dialog
  again, and start a new session (or `/mcp`).
- Anything else: show the code and the output of `claude mcp list` to the
  user.

## 4. Can the app convert?

From `get_status`:

- `chdman.found` false: chdman (from MAME) is missing.
  - Linux: `sudo apt install mame-tools` (Ubuntu 24.04+, Debian 13+).
  - Windows: copy `chdman.exe` from the official MAME build (mamedev.org)
    next to `easy_chd.exe`.
  - Or the user chooses the chdman file in the app (the button in the
    "chdman not found" banner).
- `chdman.supportsIso` false: this chdman is older than 0.255 and cannot
  convert `.iso` (`.cue/.bin` still work). On Ubuntu 22.04-based systems,
  add the MAME PPA (`sudo add-apt-repository ppa:c.falco/mame`) and install
  `mame-tools` again.
- `message`: the app is showing an error; read it to the user.

## 5. Games that will not convert

Call `list_games`. Each game with `status: cannot_convert` has a `problem`
(for example a `.cue` whose `.bin` is missing). `already_converted` means a
`.chd` with the same name is already there; it is skipped, not an error.
