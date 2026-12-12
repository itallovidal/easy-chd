# Usage

How to convert games with Easy CHD, step by step, and what every option
does. Not installed yet? See [installation.md](installation.md).

- [1. Open a folder or a game](#1-open-a-folder-or-a-game)
- [2. Review the list](#2-review-the-list)
- [3. Choose the options](#3-choose-the-options)
- [4. Convert](#4-convert)
- [5. Check the results](#5-check-the-results)
- [History](#history)
- [Where your settings and history are kept](#where-your-settings-and-history-are-kept)

## 1. Open a folder or a game

- **A folder:** drop it onto the window, or click **Choose folder…**. Easy
  CHD finds every `.iso` and `.cue` in it, **including all its subfolders**.
- **One game:** drop its `.iso` or `.cue` file onto the window, or click
  **Choose game…**. Only that game is listed and converted.

Windows system folders (`$RECYCLE.BIN`, `System Volume Information`) and the
`._*` files macOS leaves on USB drives are ignored.

## 2. Review the list

Every game found is listed with its size. The mark next to it says what
will happen:

| Mark | Meaning |
|---|---|
| none | It will be converted. |
| **Already converted** | A `.chd` with the same name is already next to it: it is skipped. |
| red error icon | It can't be converted. Hover over the icon for the reason (for example, a `.cue` whose `.bin` is missing). |
| yellow warning icon | Its `.cue` points to a `.bin` with the wrong name, and its folder has exactly one `.bin`. Easy CHD fixes the `.cue` when it converts the game (hover to see the fix) and notes it in the results. |

The **Convert** button says how many games will be converted.

## 3. Choose the options

- **At once: 1 or 2.** How many games are converted at the same time. With
  2, chdman's threads are split between them, so they share the CPU instead
  of fighting over it. 2 helps most on fast disks (SSD).
- **Delete originals after converting** (off by default). Deletes the
  `.iso`, or the `.cue` and its `.bin` files, but only after the new `.chd`
  passed `chdman verify`. Easy CHD asks you to confirm before it starts. With
  the option off, your originals are never touched.

## 4. Convert

Click **Convert**. While it works you see:

- the progress of each game being converted (compressing, then verifying);
- the elapsed time and an estimate of the time left (it appears after a few
  seconds, once there is enough to go on).

chdman runs at **low priority**, so your computer stays usable.

- **Pause** lets the game(s) being converted finish and then doesn't start
  the next one; **Resume** carries on with the rest.
- **Cancel** stops chdman right away, deletes its unfinished files and ends
  the run. Games that already finished are kept, and so are the originals.

Each `.chd` is saved **next to the original, with the same name**
(`Game.iso` → `Game.chd`). What happens to each game is explained in
[how-it-works.md](how-it-works.md).

## 5. Check the results

When the run ends, the results table shows, for every game: the original
size, the CHD size, the space saved, the time, and the status: **✅ OK**,
**❌ Failed** or **⏭️ Skipped** (hover over it for the reason). An ⓘ icon
next to the status holds notes such as an auto-fixed `.cue` or "Originals
deleted". The **Total** row adds it all up.

- **Open folder** (next to **Convert**) shows the new `.chd` files in your
  file manager.
- The folder button at the start of each row opens that game's own folder,
  handy for games in subfolders.

To convert what failed again, fix the cause and click **Convert** again:
games that are done are skipped.

## History

The **History** button (top right) opens a window that lists your past runs, newest first, with
their results and totals. It is kept between sessions.

## Where your settings and history are kept

In the app's support folder:

- Windows: `%APPDATA%\io.github.easychd\Easy CHD\`
- Linux: `~/.local/share/io.github.easychd.easy_chd/`

| File | What it holds |
|---|---|
| `settings.json` | The chdman you chose by hand (**Locate chdman…**), and the agents' token and port (see [agents.md](agents.md)) |
| `history.json` | Your past runs |

If one of these files is damaged (not valid JSON anymore, for example after
a bad manual edit), Easy CHD doesn't throw it away: it renames it to a
backup such as `history.json.corrupt-20261210-153000` and starts a fresh
one.

## Next

- [Agents (MCP)](agents.md): let Claude Code do all of this for you.
- [Troubleshooting](troubleshooting.md): when something doesn't work.
