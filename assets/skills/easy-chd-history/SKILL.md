---
name: easy-chd-history
description: Report on past Easy CHD conversions (games converted, space saved, failures and why) from the app's history, through its easy-chd MCP tools. Use when the user asks what Easy CHD has converted, how much space it saved, or why games failed.
argument-hint: "[number of runs, default 10]"
allowed-tools: mcp__easy-chd__get_history, mcp__easy-chd__get_results, mcp__easy-chd__get_status
---

<!-- Installed by Easy CHD ("Agents (MCP)" → "Install skills"). Installing again replaces this file. -->

# Report on Easy CHD's history

Runs to include: $ARGUMENTS (when empty, the last 10; at most 50).

1. Call `get_history` with `limit`. It gives runs **newest first**; each has
   `startedAt`, `folder`, `totals` and `results`. If the `easy-chd` tools
   are missing or fail, use the `easy-chd-troubleshoot` skill.
2. Add the runs up with the **exact numbers**, never by parsing the
   human-readable sizes:
   - games: `totals.ok`, `totals.failed`, `totals.skipped`;
   - space: sum `totals.originalBytes`, `totals.chdBytes` and
     `totals.savedBytes` (these count only games converted with success);
     the saved percent is `savedBytes / originalBytes`;
   - time: sum `totals.seconds`.
3. Write a short report:
   - one line with the overall numbers (runs, games converted, GB saved and
     percent, total time);
   - a small table, one row per run: date, folder, ok / failed / skipped,
     saved;
   - **failures**: each failed game with its `reason`, grouped when several
     share the same cause, and what the user can do about it (for example:
     an old chdman cannot convert `.iso`; a missing `.bin` next to a `.cue`;
     not enough disk space);
   - notes worth knowing, such as `.cue` files that were fixed or originals
     that were deleted (`notes` of each result).
4. If a game was converted several times, count it once in "games
   converted" and say so.

Use sizes in GB with one decimal, counted like the app does
(1 GB = 1024 × 1024 × 1024 bytes). Dates in the user's language and time zone.

For the run that is open in the app right now, `get_results` gives the same
fields as one history entry.
