# Development

How to work on Easy CHD: setting up, running, testing and the project's
rules. The requirements and build commands are in
[building.md](building.md); how the code is
organized is in [architecture.md](architecture.md).

## Setting up

1. Install Flutter (stable) and the desktop build tools, as in
   [Requirements](building.md#requirements).
2. Install chdman 0.255 or newer (`sudo apt install mame-tools` on Ubuntu
   24.04+ and Debian 13+). Older versions cannot convert `.iso` files.
3. `flutter pub get`.
4. Create `test-games/` with at least one real game (see
   [add a test game](building.md#add-a-test-game)). It is
   git-ignored: game images are never committed.

## Running

```sh
flutter run -d linux       # or: -d windows
```

To test a change, drop `test-games/` (or one game in it) onto the window
and convert it. **Keep "Delete originals after converting" off** with your
test games: it deletes the `.iso` / `.cue`+`.bin` after the `.chd` is
verified. To convert a game again, delete its `.chd`.

The app writes its settings and history to its support folder
(`~/.local/share/io.github.easychd.easy_chd/` on Linux,
`%APPDATA%\io.github.easychd\Easy CHD\` on Windows). Delete `history.json`
there for an empty History window, or `settings.json` to start over (this
also makes a new agent token).

### With an agent

With the app running, click the robot icon and copy the `claude mcp add`
command into a terminal to let Claude Code drive your development build.
See [agents.md](agents.md) for the tools and for trying the server with
`curl`.

## Tests

```sh
flutter analyze   # must say "No issues found!"
flutter test      # every test must pass
```

CI runs both on every push and pull request.

| File | What it covers |
|---|---|
| `game_scanner_test`, `cue_sheet_test`, `chdman_info_test`, `progress_parser_test`, `converter_test`, `format_test`, `app_storage_test` | `lib/core/`, one file per module, with real files in temporary folders |
| `conversion_controller_test` | The screen state: opening, the scheduler, pause, cancel, history. Uses a fake converter that the test finishes by hand |
| `widget_test` | The widgets and `HomePage` |
| `agent_tools_test` | Every agent tool, on a real controller with a fake converter |
| `agent_server_test` | The MCP server over real HTTP (port 0): token, Origin check, both protocol versions, and that the skills only name real tools |
| `skill_installer_test` | The bundled skills are well formed; install, update, never replace someone else's skill |

Tips:

- Nothing in the tests runs the real chdman: the controller takes a
  `converterFactory`, a `probe` and a `finder` (see
  [architecture.md](architecture.md#testing)). `converter_test` uses a fake
  chdman script.
- Widget tests run in a fake clock, where real file access does not finish
  by itself. Wrap it in `tester.runAsync(...)`, or pump in a loop with short
  `runAsync` delays until the widget shows what you expect (see `waitFor`
  in the `AgentDialog` tests).
- Never test with your only copy of a game. The tests use temporary
  folders; manual tests use `test-games/`.

## Rules of the project

- **Only `lib/core/platform_utils.dart` checks the operating system**
  (`Platform.isWindows`, `isLinux`, `isMacOS`). Everything else calls it.
- **`lib/core/` has no widgets.** Logic goes there and gets unit tests; the
  UI only reads the controller and calls its methods.
- **The controller is the single source of truth.** Widgets and agents
  change things only through `ConversionController`, so the window and the
  agents always agree.
- **Never lose the user's files.** Nothing is deleted unless chdman verified
  the `.chd` and the user asked for it; unfinished files are cleaned up;
  settings and history are written atomically and kept when damaged.
- **Documentation in the code.** Start every file with a comment that says
  what it is for, and give every class and public method a `///` comment
  that says what it does, in plain words (editors show it on hover).
  Explain the non-obvious *why* in ordinary comments next to the code. When
  a change affects how things fit together, the tools agents see or how to
  work on the project, update the matching page in `docs/`.
- **Plain English** in the UI, code, comments and docs: short sentences,
  everyday words.
- **Formatting.** Keep the layout of the code around your change. Do not run
  `dart format` over the whole project: it would rewrite files you did not
  touch and bury the real change in the diff.
- **Small commits, one per feature or fix**, each one passing
  `flutter analyze` and `flutter test`, with its tests and its part of the
  docs in the same commit.

## Contributing

Issues and pull requests are welcome. Before opening a PR:

1. Run `flutter analyze` and `flutter test`.
2. Convert the games in your `test-games/` folder with the app.
3. Test with real folder names containing spaces, accents and apostrophes
   (for example `Onimusha 2 - Samurai's Destiny`), since those are common
   in game libraries.

## Releasing

See [releasing.md](releasing.md).
