<p align="center">
  <img src="assets/icon/easy_chd_256.png" alt="Easy CHD" width="128">
</p>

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

## Highlights

- **A whole folder, subfolders included, or a single game.** Drop it onto the
  window or choose it.
- **The right command for each disc:** ISO → `chdman createdvd -hs 2048`,
  CUE/BIN → `chdman createcd`. Each `.chd` is saved next to the original,
  with the same name.
- **Safe:** every `.chd` passes `chdman verify` before it gets its name.
  Your originals are only deleted if you turn that option on and confirm it.
- **Fixes broken `.cue` files** whose `.bin` was renamed, and **skips** games
  that are already converted.
- **1 or 2 games at once**, with **pause**, **resume**, **cancel** and the
  time left. chdman runs at low priority, so the PC stays usable.
- **Results** with the space saved, **Open folder** to see the new files, and
  a **history** of past runs.
- **AI agents** (MCP): Claude Code can drive the app while you watch, and one
  click installs **skills** that teach it how.

## Quick start

1. Download Easy CHD from the
   [Releases page](https://github.com/itallovidal/easy-chd/releases/latest):
   a `.zip` for Windows, an AppImage or a `.tar.gz` for Linux.
2. Install chdman: on Windows, put `chdman.exe` from the official MAME build
   next to `easy_chd.exe`; on Linux, `sudo apt install mame-tools`. ISO images
   need chdman 0.255 or newer.
3. Open Easy CHD, drop your games folder onto the window and click
   **Convert**.

Step by step: [installation](docs/installation.md) and [usage](docs/usage.md).

## Documentation

Each topic has its own page in [`docs/`](docs/README.md).

**Using Easy CHD**

| Page | What's in it |
|---|---|
| [Installation](docs/installation.md) | Windows, Linux (AppImage or tar.gz), installing chdman, which version ISOs need |
| [Usage](docs/usage.md) | Opening a folder or a game, the options, converting, the results, the history, where settings are kept |
| [How it works](docs/how-it-works.md) | What happens to each game, step by step, and why it works this way |
| [Troubleshooting](docs/troubleshooting.md) | chdman not found or too old, games that won't convert, AppImage, folder dialog, lost history |

**AI agents**

| Page | What's in it |
|---|---|
| [Agents (MCP)](docs/agents.md) | Connecting Claude Code, safety, port and token, connection problems, and every tool an agent can use |
| [Skills for Claude Code](docs/skills.md) | The four skills, installing and using them, adding a new one |

**Working on the code**

| Page | What's in it |
|---|---|
| [Building from source](docs/building.md) | Requirements, a test game, everyday commands, platform folders, the app icon |
| [Development](docs/development.md) | Running, tests, the project's rules, contributing |
| [Architecture](docs/architecture.md) | The layers, where things are, what happens during a run, design decisions |
| [Releasing](docs/releasing.md) | Publishing a version, CI, why Linux builds on Ubuntu 22.04 |

## Roadmap (ideas for later)

- Remember the options (**At once**, **Delete originals after converting**)
  between runs.
- **GDI** support (Dreamcast games).
- **Translations** of the app.
- A **Windows installer**.

## Contributing

Issues and pull requests are welcome. See
[Development](docs/development.md#contributing) for how to work on the code
and what to check before opening a PR.

## License

Easy CHD is released under the [MIT License](LICENSE).

`chdman` is part of [MAME](https://www.mamedev.org/) and is not included in
the Easy CHD downloads; you install it separately and Easy CHD runs it.
