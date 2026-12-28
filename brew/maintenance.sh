#!/bin/bash

# Homebrew Maintenance Script — plus `npm cache verify`, the one language-tool
# cache nothing else trims (drops corrupt and expired entries; a missing entry
# only costs a re-download); skipped when npm is absent. uv's cache is pruned
# by uv/tools-update.sh, after its upgrade orphans the old wheels.
#
# Runs non-interactively: upgrade steps pass `--yes` so brew's confirmation
# prompt never blocks an unattended run.
#
# The formula step is scoped with `--formula` — a bare `brew upgrade` takes
# casks too, which would route them past the cask step's flags. Every cask
# therefore upgrades under `--no-quit`: a running app is left alone, and serves
# its old binary until quit by hand. The exception is an upgraded app whose
# Info.plist marks it menu-bar or background-only (LSUIElement /
# LSBackgroundOnly): when running, it is restarted onto the new binary, since
# such an app holds no user work to lose, and one that holds Accessibility
# access (BetterCmdTab, AeroSpace) stops seeing other apps' windows once its
# files on disk no longer match the running process. Casks upgrade one per
# brew call and each helper restarts right after its own upgrade, so a later
# cask that hangs (an installer's dialog waiting for a click) never leaves an
# Accessibility helper running a binary that is gone from disk.
#
# A cask that installs through a .pkg, or through an installer script brew
# runs with sudo, runs `sudo` on every upgrade. With no
# terminal on stdin and no cached sudo ticket (the daily run), those casks are
# left out of the upgrade, since the password prompt can only fail there. One
# marked auto_updates is left to its own updater; any other is named in a warning with the command to run by
# hand. A terminal run upgrades them all and brings brew's record level with
# what the app updated itself to.
#
# Continues on per-step failure and reports at the end. `brew update` failure
# is special: it doesn't abort, but flags the run STALE because all later
# steps would be operating on out-of-date tap metadata.
#
# After `brew update`, HOMEBREW_NO_AUTO_UPDATE holds the whole run to that one
# snapshot. Without it, any step starting 450s later (the API refresh interval —
# a run the Mac sleeps through is hours of wall time) refetches metadata, so a
# version published mid-run lands after its upgrade step: skipped, then flagged
# by cleanup, and missing from the Upgraded diff.
#
# An upgrade step's verdict is what it leaves outdated of what it was asked to
# upgrade (everything of its kind when it names nothing), not brew's exit code:
# brew exits non-zero when a download fails once even though its retry
# installs the package. Pinned formulae are held back by intent and don't count.
#
# The drift check reads every Brewfile under ~/.config/homebrew/Brewfile.d/ as
# one set (each layer links its own there; this repo's is 00-base), because a
# formula one layer declares is drift against the other layer's file alone.
# `bundle cleanup` runs without --force and with stdin closed, so it lists what
# no Brewfile declares and removes nothing.
#
# Runs daily as a job of mac/daily.sh, whose end banner
# is the closing outcome line written to $DAILY_SUMMARY.

# A step's verdict is its own exit status, never that of the `tail` trimming
# its output.
set -o pipefail

STALE=0
FAILURES=()
WARNINGS=()

list_outdated() {
    brew outdated --greedy --quiet "$@" 2>/dev/null
}

upgrade() {
    local kind=$1 outdated left targets
    shift
    brew upgrade "$kind" --yes --quiet "$@" && return
    if ! outdated=$(list_outdated "$kind"); then
        FAILURES+=("brew upgrade $kind")
        return
    fi
    targets=$(printf '%s\n' "$@" | grep -v '^-')
    [ -n "$targets" ] && outdated=$(comm -12 <(sort <<<"$outdated") <(sort <<<"$targets"))
    left=$(comm -23 <(sort <<<"$outdated") <({ brew list --pinned; echo "$DEFERRED"; } | sort) | paste -sd' ' -)
    if [ -n "$left" ]; then
        FAILURES+=("brew upgrade $kind: $left")
    else
        echo "  (brew exited non-zero, but nothing is left outdated)"
    fi
}

echo "========================================"
echo "  Homebrew Maintenance Script"
echo "  $(date)"
echo "========================================"
echo

is_helper_app() {
    local key
    for key in LSUIElement LSBackgroundOnly; do
        /usr/libexec/PlistBuddy -c "Print :$key" "$1/Contents/Info.plist" 2>/dev/null | grep -qxiE 'true|1|yes' && return
    done
    return 1
}

# Restarts each running menu-bar/background app installed by the given casks.
relaunch_helpers() {
    local name app pattern pids
    [ $# -gt 0 ] || return 0
    while IFS= read -r name; do
        app="/Applications/$name"
        [ -d "$app" ] && is_helper_app "$app" || continue
        pattern="^$app/Contents/MacOS/"
        pids=$(pgrep -f "$pattern") || continue
        echo "  relaunching $name"
        kill $pids
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            pgrep -f "$pattern" >/dev/null || break
            sleep 1
        done
        pids=$(pgrep -f "$pattern") && kill -9 $pids
        open "$app" || WARNINGS+=("relaunch failed, start it by hand: $name")
    done < <(brew info --cask --json=v2 "$@" | jq -r '.casks[].artifacts[] | objects | .app? // empty | .[] | if type == "object" then .target // empty else . end | split("/") | last')
}

echo "→ Updating Homebrew..."
if ! brew update; then
    STALE=1
    FAILURES+=("brew update")
fi
export HOMEBREW_NO_AUTO_UPDATE=1
OUTDATED_BEFORE=$(list_outdated)
echo

echo "→ Upgrading formulae..."
upgrade --formula
echo

echo "→ Upgrading casks (--greedy)..."
if [ ! -t 0 ] && ! sudo -n true 2>/dev/null; then
    pkg_casks=$(brew info --cask --json=v2 --installed | jq -c '[.casks[] | select(any(.artifacts[]; has("pkg") or any(.installer[]?; .script.sudo? == true)))]')
    DEFERRED=$(jq -r '.[].token' <<<"$pkg_casks")
    NOT_SELF_UPDATING=$(jq -r '.[] | select(.auto_updates | not) | .token' <<<"$pkg_casks")
fi
read -ra CASKS <<<"$(comm -23 <(list_outdated --cask | sort) <(sort <<<"$DEFERRED") | paste -sd' ' -)"
if [ ${#CASKS[@]} -gt 0 ]; then
    for cask in "${CASKS[@]}"; do
        upgrade --cask --greedy --no-quit "$cask"
        list_outdated --cask | grep -qxF "$cask" || relaunch_helpers "$cask"
    done
else
    echo "  (nothing to upgrade unattended)"
fi
NEEDS_TERMINAL=$(comm -12 <(list_outdated --cask | sort) <(sort <<<"$NOT_SELF_UPDATING") | paste -sd' ' -)
[ -n "$NEEDS_TERMINAL" ] && WARNINGS+=("casks that install with sudo, run in a terminal:brew upgrade --cask $NEEDS_TERMINAL")
UPGRADED=$(comm -23 <(sort <<<"$OUTDATED_BEFORE") <(list_outdated | sort) | paste -sd' ' -)
echo

echo "→ Removing unused dependencies..."
brew autoremove || FAILURES+=("brew autoremove")
echo

echo "→ Cleaning up old versions and cache..."
brew cleanup --prune=all || FAILURES+=("brew cleanup")
echo

echo "→ Running brew doctor..."
brew doctor
DOCTOR_EXIT=$?
[ "$DOCTOR_EXIT" -ne 0 ] && WARNINGS+=("brew doctor reported issues (exit $DOCTOR_EXIT)")
echo

echo "→ npm cache verify..."
if command -v npm >/dev/null 2>&1; then
    npm cache verify 2>&1 | tail -3 || WARNINGS+=("npm cache verify failed")
else
    echo "  (npm not on PATH — skipped)"
fi
echo

echo "→ Brewfile drift, every layer's Brewfile as one set (informational)..."
brewfiles=("$HOME"/.config/homebrew/Brewfile.d/*)
if [ -e "${brewfiles[0]}" ]; then
    union=$(mktemp)
    cat "${brewfiles[@]}" > "$union"
    if ! brew bundle check --verbose --file "$union"; then
        WARNINGS+=("declared in a Brewfile but not installed")
    fi
    cleanup_report=$(brew bundle cleanup --file "$union" </dev/null 2>&1)
    case "$cleanup_report" in
        *"Would "*) printf '%s\n' "$cleanup_report"; WARNINGS+=("installed but declared in no Brewfile") ;;
        *) echo "  (nothing installed outside the Brewfiles)" ;;
    esac
    rm -f "$union"
else
    echo "  (no Brewfiles under ~/.config/homebrew/Brewfile.d — run ./install)"
fi
echo

echo "========================================"
echo "  Upgraded: ${UPGRADED:-nothing}"
if [ "$STALE" -eq 1 ]; then
    echo "  ⚠️  STALE METADATA: brew update failed"
    echo "      Results are incomplete."
fi
if [ ${#WARNINGS[@]} -gt 0 ]; then
    echo "  Warnings:"
    printf '    - %s\n' "${WARNINGS[@]}"
fi
if [ ${#FAILURES[@]} -gt 0 ]; then
    echo "  Step failures:"
    printf '    - %s\n' "${FAILURES[@]}"
else
    echo "  Maintenance complete — no step failures"
fi
echo "========================================"

if [ ${#FAILURES[@]} -gt 0 ]; then
    OUTCOME="❌ Failed: $(IFS=,; echo "${FAILURES[*]}")"
elif [ ${#WARNINGS[@]} -gt 0 ]; then
    OUTCOME="⚠️ ${#WARNINGS[@]} warning(s)"
else
    OUTCOME="✅ Clean"
fi
[ -n "${DAILY_SUMMARY:-}" ] && echo "$OUTCOME · upgraded: ${UPGRADED:-nothing}" >"$DAILY_SUMMARY"

[ ${#FAILURES[@]} -gt 0 ] && exit 1
exit 0
