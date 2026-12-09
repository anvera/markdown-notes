#!/bin/bash
# Builds Markdown Notes and installs (or updates) it in /Applications.
#
# Usage: scripts/install.sh [--open]
#   --open   launch the app after installing, even if it wasn't running
#
# Environment:
#   INSTALL_DIR   where to install (default: /Applications)
#
# If the installed copy is running, it is asked to quit first, so you get the usual prompt
# to save unsaved changes. Cancelling that prompt stops the install. If it was running,
# it is relaunched afterwards.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Markdown Notes.app"
BUNDLE_ID="app.markdownnotes.MarkdownNotes"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
DEST="$INSTALL_DIR/$APP_NAME"
BUILT="$ROOT/build/$APP_NAME"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

OPEN_AFTER=false
for arg in "$@"; do
    case "$arg" in
        --open) OPEN_AFTER=true ;;
        -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; exit 64 ;;
    esac
done

step() { printf '\n==> %s\n' "$1"; }

cd "$ROOT"

if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
    echo "Note: the working tree has uncommitted changes; they will be included in this install."
fi

# Don't replace something that isn't this app.
if [ -d "$DEST" ]; then
    existing_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DEST/Contents/Info.plist" 2>/dev/null || true)"
    if [ "$existing_id" != "$BUNDLE_ID" ]; then
        echo "Error: $DEST exists but its bundle identifier is '${existing_id:-unknown}', not $BUNDLE_ID." >&2
        echo "Refusing to replace it." >&2
        exit 1
    fi
fi

step "Building release version"
"$ROOT/scripts/build-app.sh" release

# Is the installed copy running? (Only that exact copy is quit, not ones run from elsewhere.)
running_pid() { pgrep -f "^$DEST/Contents/MacOS/" || true; }

WAS_RUNNING=false
if [ -n "$(running_pid)" ]; then
    WAS_RUNNING=true
    step "Quitting the running app"
    # Ask that exact process to quit (by PID, so a copy run from elsewhere with the same bundle
    # ID is left alone). This goes through the app's own quit handling, including the prompt
    # to save unsaved changes.
    for pid in $(running_pid); do
        osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).terminate" >/dev/null 2>&1 || true
    done
    for _ in $(seq 1 60); do
        [ -z "$(running_pid)" ] && break
        sleep 1
    done
    if [ -n "$(running_pid)" ]; then
        echo "Error: the app is still running (was quitting cancelled, or is a save dialog open?)." >&2
        echo "Nothing was installed. Quit the app and run this script again." >&2
        exit 1
    fi
fi

step "Installing to $DEST"
STAGING="$INSTALL_DIR/.$APP_NAME.installing"
rm -rf "$STAGING"
ditto "$BUILT" "$STAGING"
codesign --verify --deep --strict "$STAGING"
# Swap the new copy in as one step, so there's never a half-copied app at $DEST.
rm -rf "$DEST"
mv "$STAGING" "$DEST"
touch "$DEST" # nudges Finder and the Dock to pick up a changed icon

step "Registering with macOS"
# Make Finder's "Open With" and the icon point at the installed copy, not the build folder.
"$LSREGISTER" -u "$BUILT" >/dev/null 2>&1 || true
"$LSREGISTER" -f "$DEST"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DEST/Contents/Info.plist")"
COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
step "Installed Markdown Notes $VERSION (commit $COMMIT)"

if $WAS_RUNNING || $OPEN_AFTER; then
    open "$DEST"
    echo "Relaunched."
fi
