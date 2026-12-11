#!/usr/bin/env bash
# Creates the windows/ and linux/ platform folders (only the missing ones) and
# applies Easy CHD's small changes to Flutter's generated code:
#   - the window title is "Easy CHD" instead of "easy_chd" (Windows and Linux);
#   - the .exe's "File description" and "Product name" are "Easy CHD";
#   - the .exe uses Easy CHD's icon (assets/icon/app_icon.ico).
#
# Usage, from anywhere inside the repository:
#     bash tool/setup_platforms.sh
#
# Works on Linux (Ubuntu, Zorin OS, ...) and in Git Bash on Windows. It is safe
# to run again: existing files are never overwritten by `flutter create`, and
# every change is skipped when it's already in place.
#
# If Flutter ever changes the text this script looks for, it stops with an
# error instead of silently building an app called "easy_chd". Then open the
# file it names, make the change by hand and update the text in this script.

# Stop at the first error (-e), on unset variables (-u) and when any command
# in a pipe fails (-o pipefail).
set -euo pipefail

# Work from the repository root (the folder above tool/), wherever the script
# was started from.
cd "$(dirname "${BASH_SOURCE[0]}")/.."

TITLE="Easy CHD"      # the name people see
PROJECT="easy_chd"    # Flutter's project name (also the executable's name)
ORG="io.github.easychd"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

# replace_text FILE OLD NEW
#   Replaces the text OLD with NEW everywhere in FILE.
#   - OLD found: replace it.
#   - Only NEW found: the file was already patched, nothing to do.
#   - Neither found: Flutter's template changed, so stop with an error.
#   perl is used instead of `sed -i` because it behaves the same on Linux,
#   macOS and Git Bash. \Q...\E makes perl treat OLD as plain text, not as a
#   regular expression.
replace_text() {
  local file=$1 old=$2 new=$3
  [[ -f $file ]] || fail "$file is missing. Was the platform folder created?"
  if grep -qF -- "$old" "$file"; then
    # An explicit backup suffix (then removed): the perl shipped with Git Bash
    # would otherwise leave a ".bak" copy next to the file.
    OLD=$old NEW=$new perl -pi.orig -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' "$file"
    rm -f "$file.orig"
    grep -qF -- "$new" "$file" || fail "Could not patch $file."
    echo "  patched       $file: $new"
  elif grep -qF -- "$new" "$file"; then
    echo "  already done  $file: $new"
  else
    fail "Could not find '$old' in $file. Flutter's template has probably" \
      "changed: make the change by hand and update tool/setup_platforms.sh."
  fi
}

# ---------------------------------------------------------------------------
# 1. Create the missing platform folders.
# ---------------------------------------------------------------------------
# A platform counts as missing when its folder has no CMakeLists.txt.
missing=()
for platform in windows linux; do
  [[ -f $platform/CMakeLists.txt ]] || missing+=("$platform")
done

if ((${#missing[@]} > 0)); then
  command -v flutter >/dev/null ||
    fail "Flutter isn't installed (or isn't in PATH): https://docs.flutter.dev/get-started/install"
  platforms=$(IFS=,; echo "${missing[*]}")  # e.g. "windows,linux"
  echo "Creating the platform folders: $platforms"
  # --empty: don't add the template's sample widget test.
  flutter create --platforms="$platforms" --project-name "$PROJECT" --org "$ORG" --empty .
else
  echo "windows/ and linux/ already exist, nothing to create."
fi

# ---------------------------------------------------------------------------
# 2. Windows: window title, .exe properties and icon.
# ---------------------------------------------------------------------------
echo "Applying Easy CHD's changes:"

# The title shown in the window's title bar.
replace_text windows/runner/main.cpp "window.Create(L\"$PROJECT\"," "window.Create(L\"$TITLE\","

# The names shown in the .exe's Properties > Details tab and in Task Manager.
# InternalName and OriginalFilename stay "easy_chd" (they describe the file).
replace_text windows/runner/Runner.rc "VALUE \"FileDescription\", \"$PROJECT\"" \
  "VALUE \"FileDescription\", \"$TITLE\""
replace_text windows/runner/Runner.rc "VALUE \"ProductName\", \"$PROJECT\"" \
  "VALUE \"ProductName\", \"$TITLE\""

# The icon compiled into easy_chd.exe (taskbar, Explorer, title bar).
# Regenerate it with: python3 -I tool/make_icon.py
[[ -f assets/icon/app_icon.ico ]] || fail "assets/icon/app_icon.ico is missing."
[[ -d windows/runner/resources ]] || fail "windows/runner/resources/ is missing."
cp assets/icon/app_icon.ico windows/runner/resources/app_icon.ico
echo "  copied        assets/icon/app_icon.ico -> windows/runner/resources/app_icon.ico"

# ---------------------------------------------------------------------------
# 3. Linux: window title.
# ---------------------------------------------------------------------------
app=linux/runner/my_application.cc
replace_text "$app" "gtk_window_set_title(window, \"$PROJECT\")" \
  "gtk_window_set_title(window, \"$TITLE\")"
# Older Flutter templates also put the title in a GNOME header bar. Current
# ones don't, so this one is only patched when it's there.
if grep -qF "gtk_header_bar_set_title(header_bar, \"$PROJECT\")" "$app"; then
  replace_text "$app" "gtk_header_bar_set_title(header_bar, \"$PROJECT\")" \
    "gtk_header_bar_set_title(header_bar, \"$TITLE\")"
fi

echo "Done."
