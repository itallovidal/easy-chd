# Troubleshooting

Common problems and how to fix them. If yours is not here, please
[open an issue](https://github.com/itallovidal/easy-chd/issues).

- [chdman not found](#chdman-not-found)
- [ISO files can't be converted](#iso-files-cant-be-converted)
- [A game can't be converted](#a-game-cant-be-converted)
- [Windows says "Windows protected your PC"](#windows-says-windows-protected-your-pc)
- [The AppImage doesn't start](#the-appimage-doesnt-start)
- [The folder dialog doesn't open (Linux)](#the-folder-dialog-doesnt-open-linux)
- [My history or settings are gone](#my-history-or-settings-are-gone)
- [An AI agent can't connect](#an-ai-agent-cant-connect)

## chdman not found

Easy CHD shows a banner when it can't find chdman. It looks next to
`easy_chd.exe` / `easy_chd`, then in every folder of your `PATH`. Either
install chdman (see [installation.md](installation.md)), or click
**Locate chdman…** in the banner and choose the file: Easy CHD remembers it.

## ISO files can't be converted

Your chdman is older than 0.255, which added `createdvd`. Easy CHD shows a
warning and still converts `.cue`/`.bin` games. Install a newer chdman: see
[Which chdman version?](installation.md#which-chdman-version).

## A game can't be converted

Hover over the red icon next to the game for the reason. The most common
one is a `.cue` that lists a `.bin` that isn't there. Easy CHD fixes that by
itself when the folder has exactly one `.bin`; with none, or several, put
the right `.bin` next to the `.cue` (or fix the name inside the `.cue` with
a text editor) and open the folder again.

A game that **failed** during the run has its reason on the status in the
results (hover over **❌ Failed**). Check that the disk has room for the
new `.chd`: the original stays until the `.chd` is finished and verified.

## Windows says "Windows protected your PC"

That's SmartScreen: the app isn't code-signed. Click **More info** → **Run
anyway**.

## The AppImage doesn't start

AppImages use FUSE, which desktop distros normally include. If yours is
missing it, install it with `sudo apt install fuse3`. Older AppImages needed
`libfuse2` (`libfuse2t64` on Ubuntu 24.04); this one doesn't. Without FUSE
at all, you can still run it with
`./easy-chd-*-linux-x86_64.AppImage --appimage-extract-and-run`, or use the
[tar.gz](installation.md#option-2-targz-a-folder) instead.

## The folder dialog doesn't open (Linux)

The folder picker uses your desktop's standard file dialog through
`xdg-desktop-portal`, which comes preinstalled on Ubuntu, Zorin OS, Linux
Mint and other desktop distros. If the dialog doesn't open, install a portal
backend (`sudo apt install xdg-desktop-portal-gtk`), or just drag the folder
onto the window.

## My history or settings are gone

If `history.json` or `settings.json` is damaged (not valid JSON anymore, for
example after a bad manual edit), Easy CHD renames it to a backup such as
`history.json.corrupt-20261210-153000` and starts a fresh one. The backup is
in the same folder (see
[where they are kept](usage.md#where-your-settings-and-history-are-kept));
you can fix it and rename it back while the app is closed.

## An AI agent can't connect

Click the robot icon (**Agents (MCP)**): it says whether agents can connect,
and why not. The usual causes are a second Easy CHD window holding the port,
and a token that changed after **New token**. Fixes for each case are in
[agents.md](agents.md#connection-problems), and the
`/easy-chd-troubleshoot` skill (see [skills.md](skills.md)) checks them for
you.
