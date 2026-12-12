# Building from source

How to build and run Easy CHD from the code. For working on it (tests,
rules), see [development.md](development.md); for publishing a version, see
[releasing.md](releasing.md).

- [Requirements](#requirements)
- [Add a test game](#add-a-test-game) (first time only)
- [Everyday commands](#everyday-commands)
- [The platform folders](#the-platform-folders)
- [The app icon](#the-app-icon)

## Requirements

- **Flutter**, stable channel: <https://docs.flutter.dev/get-started/install>
- **Linux** desktop build tools:

  ```sh
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libstdc++-12-dev
  ```

- **Windows**: Visual Studio 2022 or newer (Visual Studio, not VS Code) with
  the **Desktop development with C++** workload.
- `chdman` to actually convert anything (see [installation.md](installation.md)).

## Add a test game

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

## Everyday commands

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

## The platform folders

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

## The app icon

The icon is drawn by a small script that only needs Python 3 (no extra
packages). After changing it, regenerate the files in `assets/icon/` and copy
the new `.ico` into `windows/`:

```sh
python3 -I tool/make_icon.py
bash tool/setup_platforms.sh
```
