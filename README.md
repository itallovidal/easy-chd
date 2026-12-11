# Easy CHD

[![CI](https://github.com/itallovidal/easy-chd/actions/workflows/ci.yml/badge.svg)](https://github.com/itallovidal/easy-chd/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Easy CHD is a small desktop app for **Windows and Linux** that converts a whole
folder of disc images (`.iso` and `.cue`/`.bin`) to **`.chd`** in one go, using
MAME's `chdman`. CHD is a compressed, lossless format that PCSX2, DuckStation,
RetroArch and many other emulators load directly, so your library takes up a
lot less space and nothing is lost. Point Easy CHD at a folder, press
**Convert**, and go do something else.

> **Status: early development (v0.1, first MVP).** The core flow works end to
> end in code (pick a folder → convert → results table), but there is no
> released build yet and it has not been tested on Windows. Feedback and bug
> reports are very welcome.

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
crash or a power cut can never be mistaken for a finished `.chd`.

The logic lives in `lib/core/` and knows nothing about the UI, so it is unit
tested on its own. The screen (`lib/ui/`) only reads the state exposed by
`ConversionController` and calls its methods.

## Features

- **Drop a folder** onto the window, or pick one with the folder dialog.
- Finds every `.iso` and `.cue` in it, **including subfolders**, and shows
  their sizes.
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
- Runs chdman at **low priority** (`BELOW_NORMAL` on Windows, `nice -n 10` on
  Linux), so your PC stays responsive while it works.
- **Results table** per game: original size, CHD size, space saved and time.
- **History** of every run, saved as JSON in the app's support folder.
- Your originals are kept: Easy CHD doesn't delete your `.iso` or `.bin`
  files.
- Ignores Windows system folders (`$RECYCLE.BIN`, `System Volume Information`)
  and macOS `._*` metadata files left on USB drives.

## Roadmap (coming next)

- Option to **delete the originals** after a verified conversion (for a CUE,
  this also deletes the `.bin` files it references).
- Run **1 or 2 conversions at once**.
- **Pause** and **Cancel**.
- **Elapsed and remaining time**.
- **History viewer** inside the app.
- **AppImage** for Linux.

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

1. Download `easy-chd-<version>-linux-x64.tar.gz` from the
   [Releases page](../../releases/latest) and extract it:

   ```sh
   tar -xzf easy-chd-*-linux-x64.tar.gz
   ```

2. Install chdman (it comes in the `mame-tools` package):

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
3. Run the app:

   ```sh
   cd easy-chd
   ./easy_chd
   ```

Keep the `lib/` and `data/` folders next to `easy_chd`; the app needs them.

> **Folder dialog:** the folder picker uses your desktop's standard file
> dialog through `xdg-desktop-portal`, which comes preinstalled on Ubuntu,
> Zorin OS, Linux Mint and other desktop distros. If the dialog doesn't open,
> install a portal backend (`sudo apt install xdg-desktop-portal-gtk`) or just
> drag the folder onto the window.

## Usage

1. **Drop a folder** onto the window (or pick one). Easy CHD scans it and all
   its subfolders.
2. **Review the list**: every game found, with its size. Games that already
   have a `.chd` will be skipped, and games that can't be converted (for
   example a `.cue` whose `.bin` is missing) show the reason.
3. Click **Convert**. Games are converted one at a time, with progress for
   the current one.
4. Check the **results**: status, sizes, space saved, time and notes (like an
   auto-fixed `.cue`) for every game, plus totals.

Settings (`settings.json`) and history (`history.json`) live in the app's
support folder. By default that's
`%APPDATA%\io.github.easychd\easy_chd\` on Windows and
`~/.local/share/io.github.easychd.easy_chd/` on Linux.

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

### First time only: create the platform folders

The repository doesn't contain the `windows/` and `linux/` folders yet. Create
them once (this works on any OS) and commit them:

```sh
flutter create --platforms=windows,linux --project-name easy_chd --org io.github.easychd --empty .
git add windows linux .metadata
git commit -m "Add Windows and Linux platform folders"
```

`flutter create` never overwrites existing files, and `--empty` stops it from
adding the template's sample widget test.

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
   git tag v0.1.0 && git push origin v0.1.0
   ```

3. The **Release** workflow (`.github/workflows/release.yml`) builds the app
   on Windows and Linux and publishes a GitHub Release with
   `easy-chd-v0.1.0-windows-x64.zip`, `easy-chd-v0.1.0-linux-x64.tar.gz` and
   auto-generated release notes. Follow it in the **Actions** tab.

The Linux build runs on Ubuntu 22.04 on purpose, so the binary also runs on
older distros. The comments in `release.yml` explain why.

Every push and pull request also runs **CI** (`.github/workflows/ci.yml`):
`flutter analyze` and `flutter test`.

## Project structure

```text
lib/
  main.dart                    App entry point
  conversion_controller.dart   Screen state (ChangeNotifier): folder, games, progress, results
  core/                        All the logic, without any UI (unit-tested)
    models.dart                Shared data types (Game, ConversionResult, ...)
    game_scanner.dart          Finds .iso / .cue files recursively
    cue_sheet.dart             Reads, checks and fixes .cue sheets
    chdman.dart                Runs chdman (create, verify) and reports progress
    progress_parser.dart       Parses chdman's progress output
    converter.dart             Converts one game: fix .cue → create → verify
    app_storage.dart           settings.json and history.json
    format.dart                Human-friendly sizes, durations, percentages
    platform_utils.dart        The ONLY OS-specific file (finding chdman, low priority)
  ui/                          Widgets
test/                          Unit tests
.github/workflows/             ci.yml (analyze + test), release.yml (builds + GitHub Release)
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
  (finding chdman, lowering the priority) lives in
  `lib/core/platform_utils.dart`.
- **Simple state.** A single `ChangeNotifier` plus `ListenableBuilder`, no
  state-management framework.
- **Linux builds on Ubuntu 22.04.** Binaries built on a newer system need a
  newer glibc and would not start on Ubuntu 22.04/24.04-based distros.

## Contributing

Issues and pull requests are welcome. Before opening a PR, run:

```sh
flutter analyze
flutter test
```

Please test with real folder names containing spaces, accents and apostrophes
(for example `Onimusha 2 - Samurai's Destiny`), since those are common in game
libraries.

## License

Easy CHD is released under the [MIT License](LICENSE).

`chdman` is part of [MAME](https://www.mamedev.org/) and is not included in
the Easy CHD downloads; you install it separately and Easy CHD runs it.
