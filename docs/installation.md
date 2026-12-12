# Installation

Easy CHD runs on **Windows** and **Linux** (x64). It needs `chdman`, the
converter that comes with MAME, which you install separately. Downloads are
on the [Releases page](https://github.com/itallovidal/easy-chd/releases/latest).

- [Windows](#windows)
- [Linux](#linux): [AppImage](#option-1-appimage-a-single-file) or
  [tar.gz](#option-2-targz-a-folder), then [install chdman](#install-chdman)
- [Which chdman version?](#which-chdman-version)

Something went wrong? See [troubleshooting.md](troubleshooting.md).

## Windows

1. Download `easy-chd-<version>-windows-x64.zip` from the
   [Releases page](https://github.com/itallovidal/easy-chd/releases/latest).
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

## Linux

Works on x64 distros with glibc 2.35 or newer: Ubuntu 22.04+ and distros based
on it (Zorin OS 17+, Linux Mint 21+), Debian 12+, Fedora and others.

The [Releases page](https://github.com/itallovidal/easy-chd/releases/latest)
has two Linux downloads with the same app inside. Pick one, then
[install chdman](#install-chdman).

### Option 1: AppImage (a single file)

1. Download `easy-chd-<version>-linux-x86_64.AppImage`.
2. Make it executable and run it:

   ```sh
   chmod +x easy-chd-*-linux-x86_64.AppImage
   ./easy-chd-*-linux-x86_64.AppImage
   ```

   Or, in your file manager: right-click the file → **Properties** →
   **Permissions** → allow running it as a program, then double-click it.

If it doesn't start, see
[The AppImage doesn't start](troubleshooting.md#the-appimage-doesnt-start).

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

## Which chdman version?

**ISO images need chdman 0.255 or newer** (that's when `createdvd` was
added); `.cue`/`.bin` games work with older versions too. Easy CHD shows the
version it found, and a warning when it is too old for ISOs. On Linux, check
yours with `chdman | head -1`.

Ubuntu 24.04 and Debian 13 ship a new enough version, but **Ubuntu 22.04 and
distros based on it (Zorin OS 17, Linux Mint 21) ship 0.242**. There, add the
MAME PPA first:

```sh
sudo add-apt-repository ppa:c.falco/mame
sudo apt update && sudo apt install mame-tools
```

The official Windows build from mamedev.org is always recent.

## Next

- [Usage](usage.md): convert your first folder.
- [Agents (MCP)](agents.md): let Claude Code drive the app.
