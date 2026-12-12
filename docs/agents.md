# Agents (MCP)

While Easy CHD is open, AI agents such as [Claude Code](https://claude.com/claude-code)
can control it through the [Model Context Protocol](https://modelcontextprotocol.io/)
(MCP): open a folder or a game, change the options, convert, pause, resume,
cancel, and read the results and the history. Everything an agent does
shows up in the window, and the message line at the top says what it did.

- [Connect Claude Code](#connect-claude-code)
- [Safety](#safety)
- [Port and token](#port-and-token)
- [Connection problems](#connection-problems)
- [Reference](#reference): how it is built, every tool and its answers

To teach Claude Code how to use Easy CHD well, also install the skills: see
[skills.md](skills.md).

## Connect Claude Code

1. Open Easy CHD and click the robot icon (**Agents (MCP)**) at the top
   right.
2. Click **Copy command** and run it once in a terminal. It looks like:

   ```sh
   claude mcp add --transport http easy-chd http://127.0.0.1:47823/mcp \
     --header "Authorization: Bearer <your token>"
   ```

3. Optional but handy: click **Install skills** in the same dialog (see
   [skills.md](skills.md)).
4. In Claude Code, ask something like *"Use easy-chd to convert the games in
   ~/Games/PS2"*. Easy CHD must be open.

The command contains a secret token: whoever has it can control Easy CHD on
your computer, so don't share it.

## Safety

1. **Local only.** It listens on `127.0.0.1`, never on the network.
2. **Token.** Every request needs `Authorization: Bearer <token>`. The token
   is 32 random bytes (`Random.secure`, base64url), made at the first start
   and saved as `mcpToken` in `settings.json`. **New token** replaces it.
   The comparison takes the same time wherever the texts differ.
3. **No web pages.** `mcp_dart` refuses requests whose `Host` or `Origin` is
   not localhost (DNS rebinding protection).
4. A wrong or missing token, or a foreign `Origin`, gets **403**. (A 401
   would make Claude Code start an OAuth login, which this server does not
   have.)
5. **Originals.** An agent may turn on `delete_originals`, but the run only
   starts after the user's **yes in the app's own dialog**: both the Convert
   button and `start_conversion` go through
   `ConversionController.requestStart()`, which asks through the
   `DeleteConfirmer` that `HomePage` registers. Without a screen to ask on,
   the answer is no.
6. While a run is going (or the question is on screen), agents cannot open
   another folder or change the options, just like the user.

## Port and token

- The server listens on `http://127.0.0.1:47823/mcp`. If another program
  uses that port, set another one as `"mcpPort": <number>` in
  `settings.json` (see [where it is](usage.md#where-your-settings-and-history-are-kept)),
  restart Easy CHD and add the server to Claude Code again with the new
  command from the dialog.
- Only one Easy CHD window at a time can accept agents.
- **New token** in the dialog makes a new token and saves it. The old
  command stops working: run `claude mcp remove easy-chd`, then the new
  command.

## Connection problems

The dialog says whether agents can connect, and why not.

- **"Port … is already in use"**: another Easy CHD window is open (close
  it), or another program uses the port (change it, see above).
- **Claude Code says easy-chd failed, or gets 403**: the token changed.
  Remove the server and add it again with the command from the dialog.
- **The tools don't show up in Claude Code**: Easy CHD must be open when
  the Claude Code session starts; otherwise run `/mcp` in Claude Code to
  reconnect.
- **`000` from the [`curl` check](#trying-it-by-hand)**: Easy CHD is not
  running, or it uses another port.

The `/easy-chd-troubleshoot` skill goes through all of this for you.

## Reference

For developers and the curious. Code: [`lib/agent/`](../lib/agent/) and
[`lib/ui/agent_dialog.dart`](../lib/ui/agent_dialog.dart).

### The pieces

| File | What it does |
|---|---|
| `agent_tools.dart` | `AgentTools`: what an agent can do, as plain Dart methods that return JSON-ready maps. No HTTP, no MCP: easy to test. |
| `agent_server.dart` | `AgentServer`: the MCP server ([`mcp_dart`](https://pub.dev/packages/mcp_dart), Streamable HTTP). Publishes `AgentTools` as MCP tools, checks the token, keeps its status for the dialog. |
| `skill_installer.dart` | `SkillInstaller`: copies the skills in `assets/skills/` to Claude Code's skills folder. |
| `ui/agent_dialog.dart` | The **Agents (MCP)** dialog (robot icon): server status, the `claude mcp add` command, **New token**, **Install skills**. |

`AgentTools` works on the **same `ConversionController` as the window**.
So whatever an agent does shows up on screen at once, and the agent sees
whatever the user does. After each action an agent takes, the message line
says so ("An agent started the conversion."), unless an error is showing.

### Start and stop

- `main.dart` starts the server after `controller.init()` (it needs the
  settings storage). It never blocks the window.
- It listens on `http://127.0.0.1:47823/mcp`. `"mcpPort": <number>` in
  `settings.json` changes the port; tests use port 0 (any free port).
- If the port is taken (usually a second Easy CHD window), the status is
  `failed` and the dialog says why. The rest of the app works normally.
- `HomePage` stops the server first when the app closes, so no agent can
  start anything while chdman is being stopped.

### The tools

Every answer is JSON text. Errors come back as an MCP error result
(`isError: true`) whose text says what went wrong and usually what to do.

| Tool | Arguments | Read-only | What it does |
|---|---|---|---|
| `get_status` | – | yes | Everything about the app now (see below). |
| `list_games` | – | yes | The open games with their status. |
| `open_folder` | `path` (absolute) | | Opens a folder; scans its subfolders too. Answers like `list_games` plus `canStart`. |
| `open_game` | `path` (absolute `.iso`/`.cue`) | | Opens a single game. Same answer. |
| `set_options` | `concurrency` (1–2), `delete_originals` (bool) | | Changes the options; arguments left out keep their value. |
| `start_conversion` | – | | Starts the run and returns at once (see below). |
| `wait_for_run` | `timeout_seconds` (0–120, default 60) | yes | Waits until nothing is being converted or scanned and no question is on screen. Returns `{timedOut, status}`. |
| `pause` / `resume` | – | | Like the buttons. Pause lets the running games finish. |
| `cancel` | – | (destructive) | Stops chdman and deletes its unfinished files. Finished games and originals are kept. |
| `get_results` | – | yes | Results of the current or last run, with totals. |
| `get_history` | `limit` (1–50, default 10) | yes | Past runs, newest first. |

#### `get_status`

```jsonc
{
  "phase": "converting",        // noFolder | scanning | ready | converting | paused | finished
  "folder": "/home/me/Games",   // null when nothing is open
  "singleGame": null,           // the game's path when one game was opened
  "message": null,              // the text the app is showing, if any
  "chdman": { "found": true, "path": "/usr/bin/chdman", "version": "0.264", "supportsIso": true },
  "options": { "concurrency": 1, "deleteOriginals": false, "threadsPerConversion": 8 },
  "games": { "total": 3, "toConvert": 2, "alreadyConverted": 1, "cannotConvert": 0, "totalSize": "7.4 GB" },
  "run": {                      // null unless converting, paused or finished
    "completed": 1, "total": 2, "percent": 63.5,
    "elapsedSeconds": 312, "remainingSeconds": 180,   // null until there is an estimate
    "pausing": false, "cancelling": false,
    "converting": [ { "game": "Game B.iso", "step": "compressing", "percent": 27.1 } ]
  },
  "awaitingConfirmation": false,  // the "Delete originals?" question is on screen
  "canStart": false, "canPause": true, "canResume": false, "canCancel": true
}
```

#### Games (`list_games`, `open_folder`, `open_game`)

Each game has `name` (relative to the folder), `path`, `kind` (`iso` or
`cue`), `size` / `sizeBytes`, `status` (`will_convert`, `already_converted`,
`cannot_convert`), `problem` (why it cannot be converted), `cueFix` (the fix
the `.cue` will get) and `chdPath`.

#### `start_conversion`

- `{"result": "started", "status": {...}}`
- `{"result": "awaiting_confirmation", "note": ...}` when "delete
  originals" is on: the user is being asked. Follow it with `get_status`
  (`awaitingConfirmation`) or `wait_for_run`, which also waits for the
  answer.
- `declined` (the user said no), `changed_meanwhile` (the folder or games
  changed while the question was open), `unavailable` (nothing to start).
- Errors: chdman not found, a run already going, nothing to convert, a
  question already waiting.

#### Results (`get_results`, `get_history`)

Each result: `name`, `path`, `status` (`ok`, `failed`, `skipped`),
`originalSize` / `originalBytes`, `chdSize` / `chdBytes`, `savedPercent`,
`seconds`, `reason` (for failed or skipped) and `notes` (for example a fixed
`.cue`, or "Originals deleted").

Totals: `ok`, `failed`, `skipped`, `originalSize` / `originalBytes`,
`chdSize` / `chdBytes`, `savedBytes`, `savedPercent`, `seconds`. Sizes and
`savedBytes` only count games converted with success. History runs also
have `startedAt` (ISO 8601) and `folder`.

### Adding a tool

1. Add the method to `AgentTools` (and test it in `agent_tools_test.dart`
   with the fake converter).
2. Register it in `AgentServer._buildMcpServer` with a description written
   for the agent, its JSON schema and the right `readOnly` / `destructive`
   hints.
3. Add it to the list in `agent_server_test.dart`, to the table above and,
   if a skill should use it, to that skill.

### Trying it by hand

With the app running, these `curl` calls need no token and change nothing:

```sh
# 403: the server is up and refuses requests without the token.
curl -s -o /dev/null -w "%{http_code}\n" -X POST http://127.0.0.1:47823/mcp
# 403 too: a request from a web page.
curl -s -o /dev/null -w "%{http_code}\n" -X POST -H "Origin: https://example.com" http://127.0.0.1:47823/mcp
```

`000` means the app is not running (or uses another port). To call tools by
hand, use an MCP client such as Claude Code (`claude mcp add` from the
dialog, then `/mcp`) or the MCP Inspector; keep the token out of shared
logs and screenshots.
