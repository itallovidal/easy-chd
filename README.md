# Easy CHD

[![CI](https://github.com/itallovidal/easy-chd/actions/workflows/ci.yml/badge.svg)](https://github.com/itallovidal/easy-chd/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Easy CHD is a small desktop app for **Windows and Linux** that converts a whole
folder of disc images (`.iso` and `.cue`/`.bin`) to **`.chd`** in one go, using
MAME's `chdman`. CHD is a compressed, lossless format that PCSX2, DuckStation,
RetroArch and many other emulators load directly, so your library takes up a
lot less space and nothing is lost. Point Easy CHD at a folder, press
**Convert**, and go do something else.

> **Status: early development (v0.2).** The full flow works end to end in code
> (pick a folder → convert → results, with pause, cancel and a history of
> past runs), but it has had little testing on real machines so far,
> especially on Windows. Feedback and bug reports are very welcome.

## Why

Converting a big library by hand means running `chdman` once per game,
remembering the right command for DVDs and CDs, checking each result, and
fixing `.cue` files whose `.bin` was renamed. Scripts help, but they are easy
to get wrong and can freeze the PC while chdman uses every core. Easy CHD wraps
those lessons in a simple, safe app:

- one window, one folder, one button;
- the right command for each disc type;
- every `.chd` verified before it is trusted;
- the computer stays usable while it works.

## How it works

For every game found in the folder:

```mermaid
flowchart LR
    A[.iso / .cue found] --> B{.chd already exists?}
    B -- yes --> S[⏭️ Skipped]
    B -- no --> C{.cue points to a missing .bin?}
    C -- "fixable (exactly one .bin)" --> D[Fix the .cue, note it]
    C -- "not fixable" --> F[❌ Failed: missing track]
    C -- no --> E
    D --> E[chdman createdvd / createcd<br/>into a temporary file, low priority]
    E -- error / cancel --> G[Delete temporary file → ❌ Failed]
    E -- ok --> H[chdman verify the temporary file]
    H -- fails --> I[Delete it, keep original → ❌ Failed]
    H -- ok --> J[Rename to Game.chd → ✅ OK]
```

chdman always writes to `Game.chd.easychd-part` first. The file only gets its
real name after `chdman verify` succeeds, so a conversion interrupted by a
crash or a power cut can never be mistaken for a finished `.chd`. Only after
that, and only if **Delete originals after converting** is on, are the
original files deleted.

The logic lives in `lib/core/` and knows nothing about the UI, so it is unit
tested on its own. The screen (`lib/ui/`) only reads the state exposed by
`ConversionController` and calls its methods.

## Features

- **Drop a folder** onto the window, or pick one with the folder dialog.
- Finds every `.iso` and `.cue` in it, **including subfolders**, and shows
  their sizes.
- **Or convert a single game**: drop an `.iso` or `.cue` file (or click
  **Choose game…**) and only that game is listed and converted.
- **ISO** → `chdman createdvd -hs 2048` (the hunk size PCSX2 recommends).
  **CUE/BIN** → `chdman createcd`.
- Each `.chd` is saved **next to the original, with the same name**
  (`Game.iso` → `Game.chd`).
- **Skips** games that already have a `.chd`.
- **Verifies** every new `.chd` with `chdman verify`. If the check fails, the
  broken `.chd` is deleted and the original is kept.
- **Fixes broken `.cue` files**: when a `.cue` points to a `.bin` with the
  wrong name and the folder has exactly one `.bin`, the `.cue` is corrected
  automatically and the fix is recorded in the results.
- **"Delete originals after converting"** (off by default): deletes the
  `.iso`, or the `.cue` and its `.bin` files, but only after the new `.chd`
  passed `chdman verify`. Easy CHD asks you to confirm first. With the option
  off, your originals are never touched.
- **"At once": 1 or 2 conversions** at the same time. With 2, chdman's
  threads are split between them, so they share the CPU instead of fighting
  over it.
- **Pause / Resume**: Pause lets the game(s) being converted finish and
  doesn't start the next one; Resume carries on with the rest.
- **Cancel**: stops chdman, deletes its unfinished files and ends the run.
  Games that already finished are kept.
- **Elapsed time and estimated time left** while it works.
- Runs chdman at **low priority** (`BELOW_NORMAL` on Windows, `nice -n 10` on
  Linux), so your PC stays responsive while it works.
- **Results table** per game: original size, CHD size, space saved and time.
- **Open folder** when a run ends (and a folder button on every result row)
  shows the new `.chd` files in your file manager.
- **AI agents can drive the app** (MCP): Claude Code and other MCP clients
  can open a folder, convert, pause, cancel and read the results while you
  watch. One click installs **skills** that teach Claude Code how. See
  [Control Easy CHD from an AI agent](#control-easy-chd-from-an-ai-agent-mcp).
- **History** window listing your past runs with their results (saved as
  JSON in the app's support folder).
- Ignores Windows system folders (`$RECYCLE.BIN`, `System Volume Information`)
  and macOS `._*` metadata files left on USB drives.

## Roadmap (ideas for later)

- Remember the options (**At once**, **Delete originals after converting**)
  between runs.
- **GDI** support (Dreamcast games).
- **Translations** of the app.
- A **Windows installer**.

## Install and use on Windows

1. Download `easy-chd-<version>-windows-x64.zip` from the
   [Releases page](../../releases/latest).
2. Extract it (right-click → **Extract All…**). You get an `easy-chd` folder.
3. Get `chdman.exe` from the official MAME build:
   - Open <https://www.mamedev.org/release.html> and download the
     **Windows x64 binaries** (a file named like `mame0xxxb_x64.exe`).
   - Run it: it's a self-extracting archive. Extract it to any folder.
   - Copy `chdman.exe` from there into the `easy-chd` folder, **next to
     `easy_chd.exe`**.

   Alternatively, put `chdman.exe` in a folder that's in your `PATH`, or click
   **Locate chdman…** in the app and select it (Easy CHD remembers it).
4. Run `easy_chd.exe`.

> **SmartScreen warning:** the app isn't code-signed, so Windows may show
> "Windows protected your PC". Click **More info** → **Run anyway**.

## Install and use on Linux

Works on x64 distros with glibc 2.35 or newer: Ubuntu 22.04+ and distros based
on it (Zorin OS 17+, Linux Mint 21+), Debian 12+, Fedora and others.

The [Releases page](../../releases/latest) has two Linux downloads with the
same app inside. Pick one, then install chdman.

### Option 1: AppImage (a single file)

1. Download `easy-chd-<version>-linux-x86_64.AppImage`.
2. Make it executable and run it:

   ```sh
   chmod +x easy-chd-*-linux-x86_64.AppImage
   ./easy-chd-*-linux-x86_64.AppImage
   ```

   Or, in your file manager: right-click the file → **Properties** →
   **Permissions** → allow running it as a program, then double-click it.

> **If the AppImage doesn't start:** AppImages use FUSE, which desktop distros
> normally include. If yours is missing it, install it with
> `sudo apt install fuse3`. Older AppImages needed `libfuse2` (`libfuse2t64`
> on Ubuntu 24.04); this one doesn't. Without FUSE at all, you can still run
> it with `./easy-chd-*-linux-x86_64.AppImage --appimage-extract-and-run`, or
> use the tar.gz below.

### Option 2: tar.gz (a folder)

1. Download `easy-chd-<version>-linux-x64.tar.gz` and extract it:

   ```sh
   tar -xzf easy-chd-*-linux-x64.tar.gz
   ```

2. Run the app:

   ```sh
   cd easy-chd
   ./easy_chd
   ```

Keep the `lib/` and `data/` folders next to `easy_chd`; the app needs them.

### Install chdman

Both options need chdman (it comes in the `mame-tools` package):

```sh
sudo apt install mame-tools   # Debian, Ubuntu, Zorin OS, Linux Mint
```

Other distros usually have a `mame-tools` package too.

> **ISO images need chdman 0.255 or newer** (that's when `createdvd` was
> added). Check yours with `chdman | head -1`. Ubuntu 24.04 and Debian 13
> ship a new enough version, but **Ubuntu 22.04 and distros based on it
> (Zorin OS 17, Linux Mint 21) ship 0.242**. There, add the MAME PPA first:
>
> ```sh
> sudo add-apt-repository ppa:c.falco/mame
> sudo apt update && sudo apt install mame-tools
> ```
>
> With an older chdman, Easy CHD shows a warning and still converts
> CUE/BIN games.

> **Folder dialog:** the folder picker uses your desktop's standard file
> dialog through `xdg-desktop-portal`, which comes preinstalled on Ubuntu,
> Zorin OS, Linux Mint and other desktop distros. If the dialog doesn't open,
> install a portal backend (`sudo apt install xdg-desktop-portal-gtk`) or just
> drag the folder onto the window.

## Usage

1. **Drop a folder** onto the window (or click **Choose folder…**). Easy CHD
   scans it and all its subfolders. To convert just one game, drop its
   `.iso` or `.cue` file instead (or click **Choose game…**).
2. **Review the list**: every game found, with its size. Games that already
   have a `.chd` will be skipped, and games that can't be converted (for
   example a `.cue` whose `.bin` is missing) show the reason.
3. Choose the options: **At once** (1 or 2 games at the same time) and, if
   you want, **Delete originals after converting**.
4. Click **Convert**. You see the progress of each game being converted, the
   elapsed time and an estimate of the time left. **Pause** lets the current
   game(s) finish and then waits until you click **Resume**; **Cancel** stops
   chdman right away and deletes its unfinished files (finished games are
   kept).
5. Check the **results**: status, sizes, space saved, time and notes (like an
   auto-fixed `.cue`) for every game, plus totals. **Open folder** shows the
   new `.chd` files in your file manager. Earlier runs are in the
   **History** window.

Settings (`settings.json`) and history (`history.json`) live in the app's
support folder. By default that's
`%APPDATA%\io.github.easychd\Easy CHD\` on Windows and
`~/.local/share/io.github.easychd.easy_chd/` on Linux. If one of these files
is damaged (not valid JSON anymore, for example after a bad manual edit),
Easy CHD doesn't throw it away: it renames it to a backup such as
`history.json.corrupt-20261210-153000` and starts a fresh one.

## Control Easy CHD from an AI agent (MCP)

While Easy CHD is open, AI agents can control it through the
[Model Context Protocol](https://modelcontextprotocol.io/) (MCP): open a
folder or a game, change the options, convert, pause, resume, cancel and
read the results and the history. Everything an agent does shows up in the
window, and a line at the top says what it did.

To connect [Claude Code](https://claude.com/claude-code):

1. Click the robot icon (**Agents (MCP)**) at the top right of Easy CHD.
2. Click **Copy command** and run it once in a terminal. It looks like:

   ```sh
   claude mcp add --transport http easy-chd http://127.0.0.1:47823/mcp \
     --header "Authorization: Bearer <your token>"
   ```

3. Optional but handy: click **Install skills** in the same dialog (see
   below).
4. In Claude Code, ask something like *"Use easy-chd to convert the games in
   ~/Games/PS2"*. Easy CHD must be open.

### Skills for Claude Code

Skills are short instructions that teach Claude Code how to use Easy CHD
well: the order of the steps, what to tell you while it waits, and the
safety rules (for example, it never turns on **Delete originals** unless you
asked). **Install skills** in the **Agents (MCP)** dialog copies them to
Claude Code's skills folder, `~/.claude/skills/` (`%USERPROFILE%\.claude\skills\`
on Windows, or `$CLAUDE_CONFIG_DIR/skills/` when that variable is set).

| Skill | Use it to | Example |
|---|---|---|
| `/easy-chd-convert` | Open a folder or a game, convert it, follow the run and sum it up | *"Convert the games in D:\PS2 with Easy CHD"* |
| `/easy-chd-monitor` | See how a run is going; pause, resume or cancel it | *"How is the conversion going?"* |
| `/easy-chd-history` | Report on past runs: games converted, space saved, failures and why | *"How much space has Easy CHD saved me?"* |
| `/easy-chd-troubleshoot` | Find out why Claude Code cannot reach Easy CHD, or why a game won't convert | *"Claude can't connect to Easy CHD"* |

Type the command, or just ask: Claude Code picks the right skill on its own.
Each skill only lets Claude use Easy CHD's own tools without asking. When a
new version of Easy CHD comes with newer skills, the dialog offers
**Update skills**. A skill with the same name that you wrote yourself is
never replaced. The skills live in [`assets/skills/`](assets/skills/).

The tools: `get_status`, `list_games`, `open_folder`, `open_game`,
`set_options`, `start_conversion`, `wait_for_run`, `pause`, `resume`,
`cancel`, `get_results` and `get_history`.

How it is kept safe:

- The server only listens on `127.0.0.1`, so other computers can't reach it,
  and it refuses requests from web pages (it checks the `Host` and `Origin`
  headers).
- Every request needs the secret token from the command. It is created the
  first time Easy CHD starts and saved as `mcpToken` in `settings.json`.
  **New token** in the same dialog replaces it (then run the new command).
- An agent can turn on **Delete originals after converting**, but the
  conversion only starts after **you** confirm it in Easy CHD's window.

The port is 47823. If another program uses it, set another one as `mcpPort`
in `settings.json` and restart Easy CHD. Only one Easy CHD window at a time
can accept agents.

## Build from source

### Requirements

- **Flutter**, stable channel: <https://docs.flutter.dev/get-started/install>
- **Linux** desktop build tools:

  ```sh
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libstdc++-12-dev
  ```

- **Windows**: Visual Studio 2022 or newer (Visual Studio, not VS Code) with
  the **Desktop development with C++** workload.
- `chdman` to actually convert anything (see the install sections above).

### The platform folders

The `windows/` and `linux/` folders (the C++ code that opens the app's
window, which Flutter generates) are in the repository, so a fresh clone
builds as is. If they are missing, or you want to generate them again with a
newer Flutter (delete them first), use this script; it works on Linux and in
Git Bash on Windows:

```sh
bash tool/setup_platforms.sh
```

What it does:

1. Runs `flutter create` for the platform folders that are missing.
   `flutter create` never overwrites existing files, and `--empty` stops it
   from adding the template's sample widget test.
2. Changes the window title from `easy_chd` to **Easy CHD** (Windows and
   Linux), and the `.exe`'s description and product name (shown in its
   **Properties** and in Task Manager).
3. Copies the app icon, `assets/icon/app_icon.ico`, into
   `windows/runner/resources/`.

It's safe to run again: every step is skipped when it's already done. If a
future Flutter version changes the generated files so that a change can't be
applied, it stops with an error that names the file. After generating them
again, commit the result:

```sh
git add windows linux .metadata pubspec.lock
git commit -m "build: regenerate the Windows and Linux platform folders"
```

The release workflow runs the same script, so a release still works if these
folders are ever missing.

### First time only: add a test game

To try the app you need a real game to convert. Create a `test-games/` folder
at the root of the repository and put at least one game in it: an `.iso`, or
a `.cue` together with its `.bin` files. A subfolder per game is fine, since
Easy CHD scans subfolders too:

```text
test-games/
  My Game (USA)/
    My Game (USA).iso
  Another Game (Europe)/
    Another Game (Europe).cue
    Another Game (Europe).bin
```

`test-games/` is in `.gitignore`, so game images are never committed. Whenever
you test a change, run the app and drop `test-games/` onto the window (or
click the drop area and choose it).

- Leave **Delete originals after converting** off while testing with your
  games: it deletes the original `.iso` or `.cue`/`.bin` once the `.chd`
  passes `chdman verify`.
- A successful run leaves `My Game (USA).chd` next to the original, and the
  next scan marks that game as skipped. Delete the `.chd` to convert it again.

### The app icon

The icon is drawn by a small script that only needs Python 3 (no extra
packages). After changing it, regenerate the files in `assets/icon/` and copy
the new `.ico` into `windows/`:

```sh
python3 -I tool/make_icon.py
bash tool/setup_platforms.sh
```

### Everyday commands

```sh
flutter pub get
flutter run -d linux          # or: flutter run -d windows
flutter test
flutter analyze
flutter build linux --release     # → build/linux/x64/release/bundle/
flutter build windows --release   # → build\windows\x64\runner\Release\
```

A Windows `.exe` can only be built on Windows, and the Linux build only on
Linux; Flutter can't cross-compile desktop apps. You don't need both machines:
the GitHub Actions release workflow builds both for you.

## Releasing

1. Bump `version:` in `pubspec.yaml` (for example `0.1.0+1` → `0.2.0+2`),
   commit and push.
2. Create and push a tag that starts with `v`:

   ```sh
   git tag v0.2.0 && git push origin v0.2.0
   ```

3. The **Release** workflow (`.github/workflows/release.yml`) builds the app
   on Windows and Linux and publishes a GitHub Release with three files and
   auto-generated release notes:
   - `easy-chd-v0.2.0-windows-x64.zip`
   - `easy-chd-v0.2.0-linux-x64.tar.gz`
   - `easy-chd-v0.2.0-linux-x86_64.AppImage` (built with
     [appimagetool](https://github.com/AppImage/appimagetool) from the same
     files as the tar.gz, plus `packaging/linux/easy_chd.desktop` and the
     icon)

   Follow it in the **Actions** tab.

The Linux build runs on Ubuntu 22.04 on purpose, so the binary also runs on
older distros. The comments in `release.yml` explain why.

Every push and pull request also runs **CI** (`.github/workflows/ci.yml`):
`flutter analyze` and `flutter test`.

## Project structure

```text
lib/
  main.dart                    App entry point
  conversion_controller.dart   Screen state (ChangeNotifier): folder, games, progress, results
  agent/                       Lets AI agents control the app over MCP
    agent_tools.dart           What an agent can do, on the same controller as the window
    agent_server.dart          The MCP server (Streamable HTTP on 127.0.0.1, token)
    skill_installer.dart       Installs the skills for Claude Code (assets/skills/)
  core/                        All the logic, without any UI (unit-tested)
    models.dart                Shared data types (Game, ConversionResult, ...)
    game_scanner.dart          Finds .iso / .cue files recursively
    cue_sheet.dart             Reads, checks and fixes .cue sheets
    chdman.dart                Runs chdman (create, verify) and reports progress
    progress_parser.dart       Parses chdman's progress output
    converter.dart             Converts one game: fix .cue → create → verify
    app_storage.dart           settings.json (chdman path, agent token) and history.json
    format.dart                Human-friendly sizes, durations, percentages
    platform_utils.dart        The ONLY OS-specific file (finding chdman, low priority, file manager, skills folder)
  ui/                          Widgets
test/                          Unit tests
tool/
  setup_platforms.sh           Creates windows/ and linux/ and applies Easy CHD's changes (title, icon)
  make_icon.py                 Draws the app icon into assets/icon/ (Python 3, no extra packages)
assets/icon/                   App icon: easy_chd.png (512 px), easy_chd_256.png, app_icon.ico (Windows)
assets/skills/                 Skills for Claude Code (one folder per skill, each with a SKILL.md)
packaging/linux/               easy_chd.desktop, the menu entry inside the AppImage
.github/workflows/             ci.yml (analyze + test), release.yml (builds + GitHub Release)
docs/                          Architecture, agents (MCP) and skills, development
test-games/                    Your own games for manual testing (git-ignored, you create it)
```

## Design decisions

- **`-hs 2048` for ISOs.** PCSX2 recommends a 2048-byte hunk size (one DVD
  sector) for `createdvd`: each random read decompresses less data, which
  makes loading smoother at the cost of slightly larger files.
- **Always `chdman verify`.** A `.chd` is only trusted after chdman read it
  back successfully. Nothing is ever deleted based on an unverified file.
- **Low priority.** chdman uses every core; at normal priority it can freeze
  the desktop (and this app's own window). On Linux it runs through
  `nice -n 10`; on Windows its process is lowered to `BELOW_NORMAL` right after
  it starts (`SetPriorityClass`, called through `dart:ffi`).
- **One OS-specific file.** Everything that differs between Windows and Linux
  (finding chdman, lowering the priority, opening the file manager, finding
  Claude Code's skills folder) lives in `lib/core/platform_utils.dart`.
- **Simple state.** A single `ChangeNotifier` plus `ListenableBuilder`, no
  state-management framework.
- **Linux builds on Ubuntu 22.04.** Binaries built on a newer system need a
  newer glibc and would not start on Ubuntu 22.04/24.04-based distros.

## Documentation

More in [`docs/`](docs/README.md):

- [Architecture](docs/architecture.md): the layers, the controller, what
  happens during a run, the files on disk, how the tests work.
- [Agents (MCP) and skills](docs/agents.md): every tool an agent can use,
  the safety rules, and how the skills for Claude Code are installed and
  added.
- [Development](docs/development.md): setup, running, tests and the
  project's rules.

## Contributing

Issues and pull requests are welcome; [docs/development.md](docs/development.md)
explains how to work on the code. Before opening a PR, run:

```sh
flutter analyze
flutter test
```

and convert the games in your `test-games/` folder with the app (see
[First time only: add a test game](#first-time-only-add-a-test-game)).

Please test with real folder names containing spaces, accents and apostrophes
(for example `Onimusha 2 - Samurai's Destiny`), since those are common in game
libraries.

## License

Easy CHD is released under the [MIT License](LICENSE).

`chdman` is part of [MAME](https://www.mamedev.org/) and is not included in
the Easy CHD downloads; you install it separately and Easy CHD runs it.
