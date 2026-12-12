# Releasing

How a new version of Easy CHD is built and published. Everything runs on
GitHub Actions: you only need to push a tag.

## Publish a version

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

## Continuous integration

Every push and pull request runs **CI** (`.github/workflows/ci.yml`):
`flutter analyze` and `flutter test`. Keep both green on `main`.

## Why the Linux build runs on Ubuntu 22.04

Binaries built on a newer system need a newer glibc and would not start on
Ubuntu 22.04-based distros (Zorin OS 17, Linux Mint 21 and others). Building
on the oldest supported system makes one binary that runs on all of them
(glibc 2.35 or newer, see [installation.md](installation.md#linux)). The
comments in `release.yml` have the details.
