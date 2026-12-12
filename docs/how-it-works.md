# How it works

What Easy CHD does with each game, and why it makes the choices it makes.
How the code is organized is in [architecture.md](architecture.md).

## One game, step by step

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

1. **Already done?** If `Game.chd` is already next to the game, it is
   skipped.
2. **Fix the `.cue` if needed.** A `.cue` lists the `.bin` files of the
   disc. When it names a `.bin` that is not there (usually because the files
   were renamed) and the folder has exactly one `.bin`, the `.cue` is
   corrected and the fix is noted in the results. With no `.bin`, or several
   to choose from, the game can't be converted ("Missing track file(s): …")
   and nothing is changed.
3. **Convert.** ISO images go through `chdman createdvd -hs 2048`, CUE/BIN
   games through `chdman createcd`. chdman writes to
   `Game.chd.easychd-part`, a temporary file.
   An ISO with a chdman older than 0.255 fails here: it has no `createdvd`.
4. **Verify.** `chdman verify` reads the new file back. If that fails, the
   temporary file is deleted and the original is kept.
5. **Finish.** Only then does the file get its real name, `Game.chd`, next
   to the original.
6. **Delete the originals**, only if **Delete originals after converting**
   is on: the `.iso`, or the `.cue` and every `.bin` it lists.

Because of the temporary name, a conversion stopped by **Cancel**, a crash
or a power cut can never be mistaken for a finished `.chd`. Unfinished
files are deleted when a run is cancelled or the app closes.

## Several games

Games are converted one at a time, or two at a time with **At once: 2**.
Two games that would write the same `.chd` (`Game.iso` and `Game.cue` in the
same folder) never run at the same time. The progress bar is weighted by
size, so a 4 GB game counts more than a 700 MB one.

When the run ends, it is saved to the history first, and then the folder is
scanned again, so the games just converted show as **Already converted**.

## Why it works this way

- **`-hs 2048` for ISOs.** PCSX2 recommends a 2048-byte hunk size (one DVD
  sector) for `createdvd`: each random read decompresses less data, which
  makes loading smoother at the cost of slightly larger files.
- **Always `chdman verify`.** A `.chd` is only trusted after chdman read it
  back successfully. Nothing is ever deleted based on an unverified file.
- **Low priority.** chdman uses every core; at normal priority it can freeze
  the desktop (and this app's own window). On Linux it runs through
  `nice -n 10`; on Windows its process is lowered to `BELOW_NORMAL` right
  after it starts.
- **Threads split between conversions.** With **At once: 2**, each chdman
  gets half of the processor's threads, so the two share the CPU instead of
  fighting over it.
- **Next to the original, same name.** Emulators and front-ends find
  `Game.chd` where `Game.iso` was, and you always know which file came from
  which.
- **Originals are yours.** They are only deleted when you turn the option
  on, confirm it, and the `.chd` passed `chdman verify`. An AI agent can
  never skip that confirmation (see [agents.md](agents.md#safety)).
