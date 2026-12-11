# Architecture

How Easy CHD is put together: the layers, who talks to whom, and what
happens during a run. For *what* the app does, see the
[README](../README.md); for working on the code, see
[development.md](development.md).

## The layers

```mermaid
flowchart TB
    subgraph UI["lib/ui/ (widgets)"]
        Home[HomePage]
        Drop[FolderDropZone]
        Tables[GameList / ResultsTable / ProgressPanel]
        AgentDlg[AgentDialog]
    end
    subgraph Agent["lib/agent/ (MCP)"]
        Server[AgentServer]
        Tools[AgentTools]
        Skills[SkillInstaller]
    end
    Controller[ConversionController<br/>lib/conversion_controller.dart]
    subgraph Core["lib/core/ (no UI, unit tested)"]
        Scanner[game_scanner]
        Cue[cue_sheet]
        Converter[converter]
        Chdman[chdman + progress_parser]
        Storage[app_storage]
        Platform[platform_utils]
    end

    Home --> Controller
    Drop --> Home
    Tables --> Home
    AgentDlg --> Server
    AgentDlg --> Skills
    Server --> Tools --> Controller
    Controller --> Scanner --> Cue
    Controller --> Converter --> Chdman --> Platform
    Controller --> Storage
```

- **`lib/core/`** holds all the logic and knows nothing about Flutter
  widgets: finding games, reading and fixing `.cue` sheets, running chdman,
  parsing its progress, converting one game, the JSON files. Every file is
  unit tested on its own.
- **`ConversionController`** is the single source of truth for the screen.
  It is a `ChangeNotifier`: widgets read its getters and call its methods;
  it calls `notifyListeners()` when something changes. The live progress of
  a run (several updates per second) has its own `ValueListenable`
  (`controller.live`) so only the progress widgets rebuild for it.
- **`lib/ui/`** only reads the controller and calls it. No widget runs
  chdman or touches files itself (opening the file manager goes through
  `platform_utils.dart`).
- **`lib/agent/`** lets AI agents drive the app over MCP. `AgentTools` calls
  the *same* controller as the window, so whatever an agent does shows on
  screen. See [agents.md](agents.md).
- **`platform_utils.dart`** is the only file that checks
  `Platform.isWindows` / `isLinux`: finding chdman, lowering its priority,
  opening the file manager, finding the Claude Code skills folder.

## Start and exit

```mermaid
sequenceDiagram
    participant main
    participant C as ConversionController
    participant S as AgentServer
    main->>C: init() (settings, find chdman)
    main->>S: start() after init (token from settings.json)
    Note over main: the window opens right away, it does not wait
    main->>S: stop() when the window closes
    main->>C: shutdown(): cancel the run, wait until the history is saved
```

`HomePage` handles the "may the app close?" question
(`AppLifecycleListener.onExitRequested`): it stops the agent server first,
so no agent can start anything, then lets the controller kill chdman and
delete its unfinished files.

## Opening a folder or a game

`openPath(path)` decides what the user dropped:

- a folder → `openFolder` → `scanFolder` (recursive; skips `$RECYCLE.BIN`,
  `System Volume Information`, symbolic links and macOS `._*` files);
- an `.iso` / `.cue` → `openGameFile` → `scanGameFile` (only that game);
- anything else → a message.

Both end in `_openSource`, which resets the screen and lists the games. A
scan that finishes after a newer one started is thrown away (`_scanId`).

## A run

```mermaid
stateDiagram-v2
    [*] --> noFolder
    noFolder --> scanning: open a folder / game
    scanning --> ready
    ready --> converting: Convert / start_conversion
    converting --> paused: Pause (running games finish first)
    paused --> converting: Resume
    converting --> finished: last game done, or Cancel
    paused --> finished: Cancel
    finished --> scanning: open another folder / game
    finished --> converting: Convert again (retries what failed)
```

- **Starting.** `requestStart()` is used by the Convert button *and* by
  agents. With "Delete originals after converting" on, it first asks the
  user through the `DeleteConfirmer` that `HomePage` registers, and only
  starts if the same folder and games are still shown. So an agent can never
  delete originals without the user's "yes" on screen.
- **The scheduler** (`_pump`) starts games from a queue while fewer than
  `concurrency` (1 or 2) are running. Two games that would write the same
  `.chd` (`X.iso` and `X.cue` in one folder) never run at the same time.
  chdman gets `cores ÷ concurrency` threads, so two conversions share the CPU.
- **One game** is converted by `Converter.convert`: fix the `.cue` if
  needed → `chdman createdvd/createcd` into `Game.chd.easychd-part` →
  `chdman verify` → rename to `Game.chd` → delete the originals only if
  asked. See the diagram in the README ("How it works").
- **Progress.** Every chdman progress line updates `live`; a 1-second timer
  keeps the elapsed and remaining times moving. The overall fraction is
  weighted by game size; the estimate waits 15 s before it says anything.
- **The end.** `_finishRun` saves the run to `history.json` first (so it is
  kept even if the app closes now), then scans the same folder (or game)
  again so converted games show as already converted.

## Files on disk

In the app's support folder (`~/.local/share/io.github.easychd.easy_chd/`
on Linux, `%APPDATA%\io.github.easychd\Easy CHD\` on Windows):

| File | Keys / contents |
|---|---|
| `settings.json` | `chdmanPath` (chosen by hand), `mcpToken` (the agents' secret), `mcpPort` (optional, default 47823) |
| `history.json` | one entry per run, oldest first |

`AppStorage` never loses these files: writes are atomic and one at a time,
a file that cannot be read is never written over, and a damaged file is
renamed to `<name>.corrupt-<date>` before a new one is started.

## Testing

Everything the controller needs from the outside is injected through its
constructor, so tests replace it with fakes:

| Parameter | Real thing | In tests |
|---|---|---|
| `converterFactory` | `Converter(Chdman(path))` | a fake converter the test finishes by hand |
| `probe` | `probeChdman` (runs `chdman`) | returns a fixed version |
| `finder` | `findChdman` (PATH lookup) | returns a fixed path |
| `openStorage` | `AppStorage.open` | a temporary folder, or an in-memory storage |

`HomePage` also takes `openFolder` (the file manager) and `AgentServer` is
started on port 0 in tests. The test files mirror `lib/`: one file per
core module, `conversion_controller_test.dart`, `widget_test.dart`, and
`agent_tools_test.dart` / `agent_server_test.dart` (real HTTP and a real
MCP client).
