#!/bin/bash
# Idempotent `defaults write` — re-runnable on every ./install.
#
# Every write is documented in the two comment lines above it:
#   1. where the setting lives, then Apple's default. A path starting with a
#      pane name is System Settings (e.g. "Desktop & Dock › Dock › <label>");
#      an app path names the app ("Finder › Settings › Advanced › <label>");
#      "hidden" means no UI exists for it. Labels are the ones the installed
#      macOS build shows (Apple's macOS 27 user guide and the build's own
#      Finder Localizable.strings).
#   2. what the value below does.
# An Apple key stays only while its name occurs in the macOS 27.0 binary that
# reads it (dyld shared cache, Dock, Finder, screencaptureui, sharingd, icdd,
# TMHelperAgent); a key absent from every binary is a no-op and is not here.
# mru-spaces is the one exception, kept on the strength of its Settings toggle.
#
# Spotlight indexing and its exclusions are mac/spotlight.sh (needs sudo).
#
# Every `defaults write` below runs through mac/defaults-lib.sh, which writes
# only a key whose live value differs and names every refused write, so a
# re-run touches nothing. `bash mac/defaults.sh --check` prints the keys whose
# live value differs from this file and writes nothing.
set -uo pipefail

check=false; [ "${1:-}" = --check ] && check=true
. "$(dirname "${BASH_SOURCE[0]}")/defaults-lib.sh"

# ─────────────────────────────────────────────────────────────────────────────
# Dock
# ─────────────────────────────────────────────────────────────────────────────
# Desktop & Dock › Dock › Size (slider, 16–128 px) · default 48
# Icon edge length in points.
defaults write com.apple.dock tilesize -int 42

# Desktop & Dock › Dock › "Automatically hide and show the Dock" · default off
# The Dock stays off-screen until the pointer reaches its edge; the two timing
# keys below shape that reveal.
defaults write com.apple.dock autohide -bool true

# hidden · default 0.2
# Seconds the pointer must rest at the screen edge before the hidden Dock slides in.
defaults write com.apple.dock autohide-delay -float 0

# hidden · default 0.5
# Duration in seconds of the Dock's slide-in/out animation (0 = instant).
defaults write com.apple.dock autohide-time-modifier -float 0.2

# Desktop & Dock › Dock › "Show suggested and recent apps in Dock" · default on
# Removes the recent-apps section at the Dock's right end.
defaults write com.apple.dock show-recents -bool false

# Desktop & Dock › Dock › "Animate opening applications" · default on
# No icon bounce while an app launches.
defaults write com.apple.dock launchanim -bool false

# Desktop & Dock › Dock › "Minimized windows animation" · default Genie
# Scale is the shorter animation. The third accepted value, suck, has no UI entry.
defaults write com.apple.dock mineffect -string "scale"

# ─────────────────────────────────────────────────────────────────────────────
# Mission Control & Spaces — AeroSpace owns window layout, so native tiling,
# edge triggers and Space reordering are all off.
# ─────────────────────────────────────────────────────────────────────────────
# Desktop & Dock › Mission Control › "Automatically rearrange Spaces based on most recent use" · default on
# Spaces keep a fixed order, so AeroSpace workspace ↔ Space mappings stay stable.
# The key name is not a literal in the Dock binary, so whether this write (as
# opposed to the toggle) still lands is unverified.
defaults write com.apple.dock mru-spaces -bool false

# Desktop & Dock › Mission Control › "Drag windows to top of screen to enter Mission Control" · default on
# A window dragged against the menu bar stays a plain drag.
defaults write com.apple.dock enterMissionControlByTopWindowDrag -bool false

# Desktop & Dock › Mission Control › "Displays have separate Spaces" · default on
# The key is the inverse of the checkbox: true = one Space across all displays.
# On: each monitor gets its own menu bar, and native fullscreen leaves the
# other monitor usable. Cost: the AeroSpace guide recommends off, because a
# window moved to another monitor crosses Spaces, which the public API
# AeroSpace uses does not know exist (wrong window focused across monitors,
# #101). Takes effect at next login.
defaults write com.apple.spaces spans-displays -bool false

# Desktop & Dock › Windows › "Drag windows to left or right edge of screen to tile" · default on
# Desktop & Dock › Windows › "Drag windows to menu bar to fill screen" · default on
# Desktop & Dock › Windows › "Hold ⌥ key while dragging windows to tile" · default on
# Desktop & Dock › Windows › "Tiled windows have margins" · default on
# Every native tiling trigger off, so a drag near an edge never fights AeroSpace.
defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool false
defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool false
defaults write com.apple.WindowManager EnableTilingOptionAccelerator -bool false
defaults write com.apple.WindowManager EnableTiledWindowMargins -bool false

# ─────────────────────────────────────────────────────────────────────────────
# Windows & animations
# ─────────────────────────────────────────────────────────────────────────────
# hidden · default 0.2
# Seconds AppKit animates a window resize and a sheet dropping from a title bar.
# AppKit only: SwiftUI-drawn windows ignore it. Takes effect at next login.
# Disabled: native animations are on trial; the key is deleted live, so
# re-enabling this line is all it takes to bring the override back.
# defaults write NSGlobalDomain NSWindowResizeTime -float 0.001

# hidden · default 0.5
# Seconds of hovering a window title before its draggable document icon appears.
defaults write NSGlobalDomain NSToolbarTitleViewRolloverDelay -float 0

# hidden · default off
# ⌃⌘-drag anywhere inside a window moves it (move only, no resize). Apps that
# draw their own chrome may ignore it. Takes effect at next login.
defaults write NSGlobalDomain NSWindowShouldDragOnGesture -bool true

# hidden · default on
# Master switch for AppKit's window open/close/zoom animations. AppKit only.
# Takes effect at next login.
# Disabled: native animations are on trial, same as NSWindowResizeTime above.
# defaults write NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false

# Desktop & Dock › Dock › "Window title bar double-click action" · default Zoom
# UI label → key value: Fill → Fill, Zoom → Maximize, Minimize → Minimize,
# No Action → None. Fill expands the window to the whole screen; Zoom only
# resizes to the app's preferred size.
defaults write NSGlobalDomain AppleActionOnDoubleClick -string "Fill"

# ─────────────────────────────────────────────────────────────────────────────
# Keyboard
# ─────────────────────────────────────────────────────────────────────────────
# hidden · default on
# Holding a key repeats it instead of opening the accent picker (é è ê).
# Per-app: an app already running keeps the old behaviour until relaunched.
defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false

# Keyboard › "Delay Until Repeat" (slider Long … Short) · default 68
# Ticks of 15 ms before a held key starts repeating. 15 is the slider's Short
# end (225 ms). Takes effect at next login.
defaults write NSGlobalDomain InitialKeyRepeat -int 15

# Keyboard › "Key Repeat Rate" (slider Slow … Fast) · default 6
# Ticks of 15 ms between repeats. 1 (15 ms) is below the slider's Fast end of
# 2; touching the slider rewrites it to 2. Takes effect at next login.
defaults write NSGlobalDomain KeyRepeat -int 1

# Keyboard › "Keyboard navigation" · default off (0)
# 2 = on: Tab and Shift-Tab reach every control, not only text fields and
# lists. 2 is the value the toggle itself writes. Distinct from Accessibility ›
# Keyboard › Full Keyboard Access. Apps read it at launch.
defaults write NSGlobalDomain AppleKeyboardUIMode -int 2

# Keyboard › Keyboard Shortcuts… › Spotlight › "Show Spotlight search" (⌘Space, id 64) · default on
# Keyboard › Keyboard Shortcuts… › Spotlight › "Show Finder search window" (⌥⌘Space, id 65) · default on
# Both unbound: Raycast owns ⌘Space. enabled=false is what turns a shortcut
# off; parameters are [ASCII code, virtual keycode, modifier mask] and
# 65535 = "no key". The write goes through `defaults` (cfprefsd), never
# PlistBuddy on the file: cfprefsd holds the domain cached and writes it back
# over a direct file edit, dropping `enabled`. activateSettings -u reloads the
# bindings without a logout.
for id in 64 65; do
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "$id" \
    '<dict><key>enabled</key><false/><key>value</key><dict><key>type</key><string>standard</string><key>parameters</key><array><integer>65535</integer><integer>65535</integer><integer>0</integer></array></dict></dict>'
done
case " $written " in *" com.apple.symbolichotkeys "*)
  /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u 2>/dev/null || true ;;
esac

# ─────────────────────────────────────────────────────────────────────────────
# Text input — substitution that corrupts code and config typed or pasted into
# native text fields. NSGlobalDomain is the fallback: an app whose Edit ›
# Substitutions menu was ever toggled keeps its own copy, and non-AppKit apps
# (Electron, Qt) ignore these entirely.
# ─────────────────────────────────────────────────────────────────────────────
# Keyboard › Text Input › Edit… › "Use smart quotes and dashes" · default on
# Straight quotes stay straight.
defaults write NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled -bool false

# Keyboard › Text Input › Edit… › "Use smart quotes and dashes" · default on
# "--" stays two hyphens instead of becoming an em dash.
defaults write NSGlobalDomain NSAutomaticDashSubstitutionEnabled -bool false

# Keyboard › Text Input › Edit… › "Add period with double-space" · default on
# Two spaces stay two spaces.
defaults write NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled -bool false

# Keyboard › Text Input › Edit… › "Capitalize words automatically" · default on
# No auto-capital at the start of a line — identifiers keep their case.
defaults write NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false

# Keyboard › Text Input › Edit… › "Correct spelling automatically" · default on
# No silent autocorrect of words it does not recognise.
defaults write NSGlobalDomain NSAutomaticSpellingCorrectionEnabled -bool false

# Keyboard › Text Input › Edit… › "Show inline predictive text" · default on
# No grey ghost-text word prediction ahead of the cursor.
defaults write NSGlobalDomain NSAutomaticInlinePredictionEnabled -bool false

# ─────────────────────────────────────────────────────────────────────────────
# Accessibility — motion & transparency: UI only, never scripted
# ─────────────────────────────────────────────────────────────────────────────
# Accessibility › Display › "Reduce motion" and "Reduce transparency" are set by
# hand. ~/Library/Preferences/com.apple.universalaccess.plist carries the
# com.apple.macl TCC attribute, so cfprefsd rejects a `defaults write` from any
# process without Full Disk Access ("Could not write domain"), and granting FDA
# to the terminal hands it to everything the terminal runs.

# ─────────────────────────────────────────────────────────────────────────────
# Trackpad
# ─────────────────────────────────────────────────────────────────────────────
# Trackpad › Point & Click › "Tap to click" · default off
# Three stores back the one checkbox: the built-in trackpad driver, the
# Bluetooth (Magic Trackpad) driver, and the per-host flag the checkbox itself
# reflects. The per-host one must be written with -currentHost; without it the
# write lands in a store nothing reads. May need a logout to become live.
defaults write com.apple.AppleMultitouchTrackpad Clicking -bool true
defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking -bool true
defaults -currentHost write NSGlobalDomain com.apple.mouse.tapBehavior -int 1

# Trackpad › Scroll & Zoom › "Natural scrolling" · default on
# Off: content moves opposite to the fingers, scroll-wheel style.
defaults write NSGlobalDomain com.apple.swipescrolldirection -bool false

# ─────────────────────────────────────────────────────────────────────────────
# Sound
# ─────────────────────────────────────────────────────────────────────────────
# Sound › "Play feedback when volume is changed" · default on
# No pop sound on each volume key press.
defaults write NSGlobalDomain com.apple.sound.beep.feedback -bool false

# ─────────────────────────────────────────────────────────────────────────────
# Save dialogs
# ─────────────────────────────────────────────────────────────────────────────
# hidden · default on
# A new document's first Save panel points at a local folder, not iCloud Drive.
# NSDocument-based apps only.
defaults write NSGlobalDomain NSDocumentSaveNewDocumentsToCloud -bool false

# hidden (the panel's own disclosure triangle) · default off
# Save panels open expanded, with the full file browser and sidebar. AppKit
# reads one of the two spellings depending on the panel; both are set. An app
# whose triangle was ever clicked keeps its own copy.
defaults write NSGlobalDomain NSNavPanelExpandedStateForSaveMode -bool true
defaults write NSGlobalDomain NSNavPanelExpandedStateForSaveMode2 -bool true

# ─────────────────────────────────────────────────────────────────────────────
# Screenshots — read by screencaptureui at each capture, no restart needed.
# ─────────────────────────────────────────────────────────────────────────────
# hidden (⇧⌘5 › Options has no format entry) · default png
# File format. Also accepted: pdf, tiff, heic, gif, bmp, psd, tga.
defaults write com.apple.screencapture type jpg

# ⇧⌘5 › Options › Save to · default Desktop
# The folder must exist, or captures fall back to the Desktop.
mkdir -p "$HOME/Screenshots"
defaults write com.apple.screencapture location "$HOME/Screenshots"

# ─────────────────────────────────────────────────────────────────────────────
# Finder
# ─────────────────────────────────────────────────────────────────────────────
# Finder › View › as List · default icnv (Icons)
# View for folders with no saved view of their own. icnv Icons, Nlsv List,
# clmv Columns, glyv Gallery.
defaults write com.apple.finder FXPreferredViewStyle -string "Nlsv"

# Finder › Settings › Advanced › Keep folders on top: "In windows when sorting by name" · default off
# Folders sort above files.
defaults write com.apple.finder _FXSortFoldersFirst -bool true

# Finder › Settings › Advanced › "Show warning before changing extension" · default on
# No confirmation dialog when renaming changes an extension.
defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false

# Finder › Settings › Advanced › "When performing a search:" · default SCev (Search This Mac)
# SCcf Search the Current Folder, SCsp Use the Previous Search Scope.
defaults write com.apple.finder FXDefaultSearchScope -string "SCcf"

# hidden · default off
# The window title shows the folder's full POSIX path instead of its name.
defaults write com.apple.finder _FXShowPosixPathInTitle -bool true

# Finder › Settings › General › "New Finder windows show:" · default Recents
# PfHm Home, PfDe Desktop, PfDo Documents, PfCm Computer, PfVo a volume,
# PfLo another folder (then NewWindowTargetPath holds its file:// URL).
defaults write com.apple.finder NewWindowTarget -string "PfHm"

# Finder › Settings › Advanced › "Show all filename extensions" · default off
# Every file shows its extension, overriding per-file "hide extension".
defaults write NSGlobalDomain AppleShowAllExtensions -bool true

# Finder › View › Show Path Bar (⌥⌘P) · default off
# Breadcrumb bar at the bottom of each window.
defaults write com.apple.finder ShowPathbar -bool true

# Finder › View › Show Status Bar (⌘/) · default off
# Item count and free space at the bottom of each window.
defaults write com.apple.finder ShowStatusBar -bool true

# hidden · default off
# Adds Finder › Quit Finder (⌘Q). Quitting Finder also hides the desktop icons.
defaults write com.apple.finder QuitMenuItem -bool true

# Finder › Settings › Advanced › "Remove items from the Trash after 30 days" · default off
# Trash empties itself of anything older than 30 days.
defaults write com.apple.finder FXRemoveOldTrashItems -bool true

# Finder › Settings › Sidebar › Recent Tags · default on
# No "Recent Tags" section in the sidebar.
defaults write com.apple.finder ShowRecentTags -bool false

# hidden · default off
# No .DS_Store files on network volumes (SMB/AFP/NFS). Local and USB volumes
# still get them; no key covers USB on this build.
defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true

# ─────────────────────────────────────────────────────────────────────────────
# Spotlight — what the search window shows. Indexing and its exclusions are
# mac/spotlight.sh. Each pane toggle that is off is one entry in
# EnabledPreferenceRules — an app's bundle id, a file kind as Domain.<KIND>, a
# system source as System.<name>, Show Related Content as
# Custom.relatedContents — and a toggle that is on has no entry, so the array
# is the whole off-list and a write replaces it. The pane's own writes take
# effect with no relaunch.
# ─────────────────────────────────────────────────────────────────────────────
# Spotlight › "Show Related Content" · default on
# Spotlight › Results from Apps › each app · default on
# Spotlight › Results from System › "iPhone Apps" · default on
# No Apple-partner content, no content from the listed apps (Books is
# iBooksX, Calendar iCal, Contacts AddressBook, Messages MobileSMS, Phone
# mobilephone, Reminders reminders), no iPhone apps. Notes, System Settings and the
# Apps, Files, Folders and Menu Items sources stay on.
defaults write com.apple.Spotlight EnabledPreferenceRules -array \
  Custom.relatedContents \
  com.apple.AppStore com.apple.iBooksX com.apple.calculator com.apple.iCal \
  com.apple.AddressBook com.apple.Dictionary com.apple.games com.apple.mail \
  com.apple.Maps com.apple.MobileSMS com.apple.Music com.apple.mobilephone \
  com.apple.Photos com.apple.podcasts com.apple.reminders com.apple.Safari com.apple.shortcuts \
  com.apple.stocks com.apple.tips com.apple.VoiceMemos net.whatsapp.WhatsApp \
  System.iphoneApps

# Spotlight › Results from System › Files ⓘ › Documents (each kind) · default on
# Spotlight › Results from System › Files ⓘ › Hidden File Types · default none
# Every file kind shown. The pane derives this UTI list from the kind toggles
# (Movies off puts public.movie and its siblings here) and rewrites it only
# when one is flipped, so a list from a macOS whose pane had the kind toggles
# outlives the upgrade; this empties it.
defaults write com.apple.Spotlight DisabledUTTypes -array

# Spotlight › "Results from Clipboard" · default off until the first ⌘4 Clipboard search's Allow prompt
# No clipboard history kept by Spotlight.
defaults write com.apple.Spotlight PasteboardHistoryEnabled -bool false

# ─────────────────────────────────────────────────────────────────────────────
# Networking
# ─────────────────────────────────────────────────────────────────────────────
# hidden · default off
# sharingd browses AirDrop peers on every interface, wired Ethernet included,
# not only Wi-Fi/AWDL.
defaults write com.apple.NetworkBrowser BrowseAllInterfaces -bool true

# ─────────────────────────────────────────────────────────────────────────────
# Safari — sandboxed, so its preferences live in its container, and the
# container is TCC-protected: the writes below need the terminal to hold Full
# Disk Access and fail loudly (counted) without it. The bare domain
# `com.apple.Safari` is worse: without FDA it silently lands in
# ~/Library/Preferences, which Safari never reads, and reads back as if it
# had worked. Safari picks the values up through cfprefsd while running.
# ─────────────────────────────────────────────────────────────────────────────
SAFARI="$HOME/Library/Containers/com.apple.Safari/Data/Library/Preferences/com.apple.Safari"

# Safari › Settings › Advanced › "Use advanced tracking and fingerprinting protection" · default "in Private Browsing"
# Both true = "in all browsing": strips click IDs (gclid, fbclid) from links
# and blocks known tracker loads everywhere. Breaks the odd analytics-gated site.
defaults write "$SAFARI" EnableEnhancedPrivacyInPrivateBrowsing -bool true
defaults write "$SAFARI" EnableEnhancedPrivacyInRegularBrowsing -bool true

# Safari › View › Show Status Bar · default off
# Hovering a link shows its destination URL at the bottom of the window.
defaults write "$SAFARI" ShowOverlayStatusBar -bool true

# ─────────────────────────────────────────────────────────────────────────────
# Mail — sandboxed like Safari; same container-path rule.
# ─────────────────────────────────────────────────────────────────────────────
MAIL="$HOME/Library/Containers/com.apple.mail/Data/Library/Preferences/com.apple.mail"

# Mail › Settings › General › "Check for new messages:" · default Automatically
# String, as Mail itself writes it: -1 Automatically (push / as mail arrives);
# 1, 5, 15, 30, 60 are minutes. Opening the pane rewrites any other value.
defaults write "$MAIL" PollTime -string "-1"

# ─────────────────────────────────────────────────────────────────────────────
# App Store
# ─────────────────────────────────────────────────────────────────────────────
# App Store › Settings › "In-App Ratings & Reviews" · default on
# App Store apps cannot raise "Enjoying this app? Rate it" prompts. Domain is
# case-sensitive to UserDefaults; the plist on disk is com.apple.AppStore.
defaults write com.apple.AppStore InAppReviewEnabled -int 0

# ─────────────────────────────────────────────────────────────────────────────
# Time Machine
# ─────────────────────────────────────────────────────────────────────────────
# hidden (the prompt's own "Don't Ask Again") · default off
# No "use this disk for Time Machine?" prompt when an unknown volume mounts.
# Read by TMHelperAgent from this user domain.
defaults write com.apple.TimeMachine DoNotOfferNewDisksForBackup -bool true

# ─────────────────────────────────────────────────────────────────────────────
# Privacy — advertising, analytics and online suggestions. The two switches
# with no user-writable key (Share Mac Analytics, Share with App Developers)
# are root-owned plist writes at the end of ./install; the toggles with no key
# at all are listed there under "Needs you"; Spotlight's internet results are
# mac/profiles/privacy-restrictions.mobileconfig.
# ─────────────────────────────────────────────────────────────────────────────
# Privacy & Security › Apple Advertising › "Personalized Ads" · default on
# Apple's ads in App Store, News and Stocks are not targeted from account data.
defaults write com.apple.AdLib allowApplePersonalizedAdvertising -int 0

# Privacy & Security › Analytics & Improvements › "Improve Siri & Dictation" · default on
# 2 = opted out: no Siri or Dictation audio and transcripts kept for review.
# Independent of the Siri on/off switch.
defaults write com.apple.assistant.support "Siri Data Sharing Opt-In Status" -int 2

# Spotlight › "Help Apple Improve Search" · default on
# 2 = opted out: Safari, Siri, Spotlight, Look Up and #images queries are not
# stored by Apple.
defaults write com.apple.assistant.support "Search Queries Data Sharing Status" -int 2

# Privacy & Security › Analytics & Improvements › "Improve Assistive Voice Features" · default on
# No Voice Control and Vocal Shortcuts audio donated. The domain carries the
# TCC attribute, so this is one of the writes the counter below may report.
defaults write com.apple.Accessibility AXSAudioDonationSiriImprovementEnabled -bool false

# hidden · default off
# Look Up (three-finger tap, Force click) consults only local dictionaries;
# the query plus a rotating identifier is not sent to Apple's suggestion service.
defaults write com.apple.lookup.shared LookupSuggestionsDisabled -bool true

# ─────────────────────────────────────────────────────────────────────────────
# Image Capture
# ─────────────────────────────────────────────────────────────────────────────
# hidden · default off
# Photos does not launch when a camera, iPhone or SD card is connected. Read by
# icdd from the per-host store, so -currentHost is mandatory.
defaults -currentHost write com.apple.ImageCapture disableHotPlug -bool true

# ─────────────────────────────────────────────────────────────────────────────
# System
# ─────────────────────────────────────────────────────────────────────────────
# hidden · default crashreport (dialog shown)
# No Problem Reporter dialog after an app crash; logs are still written.
# Separate from Privacy & Security › Analytics & Improvements, which governs
# sending reports to Apple.
defaults write com.apple.CrashReporter DialogType -string "none"

# ─────────────────────────────────────────────────────────────────────────────
# TextEdit — a plain-text scratch pad
# ─────────────────────────────────────────────────────────────────────────────
# TextEdit › Settings › New Document › Format: Plain text · default Rich text
defaults write com.apple.TextEdit RichText -bool false

# hidden · default on
# ⌘N and launch give a blank untitled document instead of the Open panel.
defaults write com.apple.TextEdit NSShowAppCentricOpenPanelInsteadOfUntitledFile -bool false

# ─────────────────────────────────────────────────────────────────────────────
# noTunes — keys read from UserDefaults in the app's AppDelegate.swift
# ─────────────────────────────────────────────────────────────────────────────
# noTunes README · default none (Music is blocked, nothing opens instead)
# App or URL launched whenever Apple Music tries to open.
defaults write digital.twisted.noTunes replacement /Applications/Spotify.app

# noTunes menu bar icon › right-click › Hide Icon · default off
# The key the menu item writes; no menu bar icon, blocking stays active.
defaults write digital.twisted.noTunes hideIcon -bool true

# ─────────────────────────────────────────────────────────────────────────────
# Cask app defaults
# Transmission: every key below exists in upstream macosx/Defaults.plist
#   https://raw.githubusercontent.com/transmission/transmission/main/macosx/Defaults.plist
# Sparkle: SUSendProfileInfo per sparkle-project.org/documentation/customization.
#
# Transmission rewrites its plist on exit, so a write made while it runs is
# clobbered when it next quits: defaults-lib's quit_first stops it before the
# first differing key, and it is relaunched at the end if it was running.
# WhatsApp is never force-killed (interrupting a session); its key is read on
# next launch.
# ─────────────────────────────────────────────────────────────────────────────

# Transmission (cask: transmission) — defaults IS the config mechanism. The
# listening port (BindPort) is per-machine state the app writes into this same
# domain; it must be forwarded on the router by hand (Settings › Network shows
# "Port is open") when the router offers neither UPnP nor NAT-PMP.
TRANSMISSION=org.m0k.transmission
# Transmission › Settings › Transfers › Adding › "Default location:" (chosen folder) · default ~/Downloads
# ~/Movies/Shows and ~/Movies/Films are the Plex libraries' folders; the add window
# below opens on Shows and its location button switches a film to Films.
defaults write "$TRANSMISSION" DownloadFolder -string "$HOME/Movies/Shows"
# Transmission › Settings › Transfers › "Keep incomplete files in:" (checkbox, chosen folder) · default off, ~/Downloads
# Outside both Plex library folders, so Plex lists an episode only once it is complete.
mkdir -p "$HOME/Movies/Shows" "$HOME/Movies/Films" "$HOME/Movies/Incomplete"
defaults write "$TRANSMISSION" UseIncompleteDownloadFolder -bool true
defaults write "$TRANSMISSION" IncompleteDownloadFolder -string "$HOME/Movies/Incomplete"
# Transmission › Settings › Transfers › Adding › "Default location:" popup · default "Same as torrent file" (false)
# true selects the fixed folder above (PrefsController.mm setDownloadLocation:).
defaults write "$TRANSMISSION" DownloadLocationConstant -bool true
# Transmission › Settings › Transfers › Adding › "Display a window when opening a torrent file" · default on
# The window is where each download picks Shows or Films.
defaults write "$TRANSMISSION" DownloadAsk -bool true
# Transmission › Settings › Transfers › Adding › "Display a window when opening a magnet link" · default on
# Only unlockable while the location popup is a fixed folder.
defaults write "$TRANSMISSION" MagnetOpenAsk -bool true
# Transmission › Settings › Transfers › Management › "Append .part to incomplete files" · default on
defaults write "$TRANSMISSION" RenamePartialFiles -bool true
# Transmission › Settings › Transfers › Adding › "Trash original torrent files" · default off
defaults write "$TRANSMISSION" DeleteOriginalTorrent -bool true
# Transmission › Settings › Transfers › Adding › "Start transfers when added" · default on
defaults write "$TRANSMISSION" AutoStartDownload -bool true
# Transmission › Settings › Transfers › Management › "Stop seeding at ratio:" · default off, 2
# Peers unchoke uploaders first, so a client that never seeds is served last;
# 1.0 gives back what was taken, then stops.
defaults write "$TRANSMISSION" RatioCheck -bool true
defaults write "$TRANSMISSION" RatioLimit -float 1.0
# Transmission › Settings › Peers › Connections › "Global maximum connections:" · default 200
# A fiber line saturates only with a wide swarm; small swarms need every reachable peer.
defaults write "$TRANSMISSION" PeersTotal -int 500
# Transmission › Settings › Peers › Connections › "Maximum connections for new transfers:" · default 60
defaults write "$TRANSMISSION" PeersTorrent -int 120
# Transmission › Settings › Bandwidth › Global bandwidth limits: › "Upload rate:" (KB/s) · default off, 50
# A seed left uncapped fills the uplink and lags every other device on the LAN
# (bufferbloat); 11000 is ~85% of the uplink `networkQuality` measures, re-derived
# when the line changes.
defaults write "$TRANSMISSION" CheckUpload -bool true
defaults write "$TRANSMISSION" UploadLimit -int 11000
# Transmission › View › Compact View · default off
defaults write "$TRANSMISSION" SmallView -bool false
# Transmission › View › Show Filter Bar · default off
defaults write "$TRANSMISSION" FilterBar -bool true
# Transmission › View › Sort Transfers By › Queue Order · default Order
defaults write "$TRANSMISSION" Sort -string Order
# Transmission status bar › ratio/transfer label › session transfer · default RatioTotal
defaults write "$TRANSMISSION" StatusLabel -string TransferSession
# Transmission › Window › Inspector › selected tab · default Info
defaults write "$TRANSMISSION" InspectorSelected -string Files
# Transmission › Settings › General › "Automatically size window to fit all transfers" · default off
defaults write "$TRANSMISSION" AutoSize -bool true
# Transmission › Settings › General › "Automatically check daily" (updates) · default on
defaults write "$TRANSMISSION" SUEnableAutomaticChecks -bool false
# Transmission › Settings › General › "Notifications:" · default on
# macOS notification when a transfer completes.
defaults write "$TRANSMISSION" DisplayNotifications -bool true
# Transmission › Settings › General › Prompt user for: › "Quit with active transfers" · default on
defaults write "$TRANSMISSION" CheckQuit -bool false
# First-launch legal alert, and the donate alert's "don't show again" · default shown
defaults write "$TRANSMISSION" WarningLegal -bool false
defaults write "$TRANSMISSION" WarningDonate -bool false

# IINA (cask: iina) — defaults IS the config mechanism; every key below is in
# upstream iina/Preference.swift `defaultPreference`:
#   https://github.com/iina/iina/blob/develop/iina/Preference.swift
# IINA reads through cfprefsd and observes changes live, so no quit is needed.
# Labels are the installed build's Pref*ViewController.strings.
IINA=com.colliderli.iina
# IINA › Preferences › Subtitle › "Preferred language:" · default "" (none)
# Comma-separated language codes, passed to mpv as slang: an English embedded or
# sidecar track is selected on open. Also the language OpenSubtitles searches are made in.
defaults write "$IINA" subLang -string "eng,en"
# IINA › Preferences › Subtitle › "Search online subtitles automatically" · default off
defaults write "$IINA" autoSearchOnlineSub -bool true
# IINA › Preferences › Video/Audio › "Preferred language:" (audio) · default "" (none)
defaults write "$IINA" audioLanguage -string "en,eng"
# IINA › Preferences › Video/Audio › "Maximum volume:" · default 100
defaults write "$IINA" maxVolume -int 150
# IINA › Preferences › Video/Audio › "Enable tone mapping" · default on
defaults write "$IINA" enableToneMapping -bool false
# IINA › Preferences › General › "At launch:" · default Show welcome window (0)
# 0 welcome window, 1 open panel, 2 do nothing.
defaults write "$IINA" actionAfterLaunch -int 2
# IINA › Preferences › General › "Allow multiple player windows" · default on
defaults write "$IINA" alwaysOpenInNewWindow -bool false
# IINA › Preferences › General › "Keep window open after playback finishes" · default on
defaults write "$IINA" keepOpenOnFileEnd -bool false
# IINA › Preferences › General › "Pause/resume when:" › "Window becomes inactive/active" and "Minimized/un-minimized" · default off
defaults write "$IINA" pauseWhenInactive -bool true
defaults write "$IINA" pauseWhenMinimized -bool true
# IINA › Preferences › General › "Check for updates" · default on
defaults write "$IINA" SUEnableAutomaticChecks -bool false
# IINA › Preferences › UI › "On Screen Controller:" · default Floating (0)
# 0 floating, 1 top, 2 bottom.
defaults write "$IINA" oscPosition -int 2
# IINA › Preferences › UI › "Auto hide after:" (seconds) · default 2.5
defaults write "$IINA" controlBarAutoHideTimeout -float 2
# IINA › Preferences › UI › "Toolbar:" · default plugins, PiP, playlist, settings
# ToolBarButton raw values: 5 subtitle track, 3 full screen.
defaults write "$IINA" controlBarToolbarButtons -array '<integer>5</integer>' '<integer>3</integer>'
# IINA › Preferences › UI › "Resize window to:" · default 1x video size (2)
# 0 fit screen, 1 0.5x, 2 1x, 3 1.5x, 4 2x.
defaults write "$IINA" resizeWindowOption -int 0
# IINA › Preferences › UI › "Resize the window to fit video size:" · default when media is opened manually (1)
# 0 always, 1 when media is opened manually, 2 never.
defaults write "$IINA" resizeWindowTiming -int 0
# IINA › Preferences › UI › "Show chapter position in progress bar" · default off
defaults write "$IINA" showChapterPos -bool true
# IINA › Preferences › UI › Thumbnail Preview › "Maximum cache size:" (MB) · default 500
defaults write "$IINA" maxThumbnailPreviewCacheSize -int 1000
# IINA › Preferences › General › "Resume last playback position" · default on
defaults write "$IINA" resumeLastPosition -bool true
# IINA › Preferences › General › "Quit after all windows are closed" · default off
# No windowless IINA left in ⌘-Tab after the last player closes.
defaults write "$IINA" quitWhenNoOpenedWindow -bool true
# IINA › Preferences › UI › "Theme:" · default Dark (0)
# 0 Dark, 2 Light, 4 System.
defaults write "$IINA" themeMaterial -int 0
# IINA › Preferences › General › "Screenshots:" folder · default ~/Pictures/Screenshots
# Same folder com.apple.screencapture writes to above.
defaults write "$IINA" screenShotFolder -string "$HOME/Screenshots"
# IINA › Preferences › Plugins › each plugin's "Enabled" · default on once installed
# The bundled plugins each raise a standalone window alongside the player window
# (OpenSubtitles' search window, User Scripts' script manager), and Online Media
# only matters for URL playback.
defaults write "$IINA" "PluginEnabled.io.iina.opensub" -bool false
defaults write "$IINA" "PluginEnabled.io.iina.user-script" -bool false
defaults write "$IINA" "PluginEnabled.io.iina.ytdl" -bool false

# Spotify (cask: spotify) — settings are key=value lines in the per-user prefs
# file, which appears only after the first login and which Spotify rewrites on
# quit, so it is edited only while Spotify is not running. Spotify stores a key
# only once it differs from the default. --check does not compare this file.
# Spotify › Settings › "Streaming quality" (metered and unmetered) and download quality · value 5
# Spotify › Settings › "Normalize volume" · default on
if ! $check && ! pgrep -xq Spotify; then
  for prefs in "$HOME/Library/Application Support/Spotify/Users/"*-user/prefs; do
    [ -f "$prefs" ] || continue
    for kv in audio.play_bitrate_enumeration=5 audio.play_bitrate_non_metered_enumeration=5 \
              audio.sync_bitrate_enumeration=5 audio.normalize_v2=false; do
      awk -F= -v k="${kv%%=*}" '$1 != k' "$prefs" > "$prefs.tmp" &&
        echo "$kv" >> "$prefs.tmp" && mv "$prefs.tmp" "$prefs"
    done
  done
fi

# Rex (cask: rex-app) — the Settings window's store; Rex documents none of these
# keys, and its init.lua (`rex.set`) covers only resume rules. Read live, so no
# quit is needed. The theme is an import, applied by install.conf.yaml.
REX=com.superlogical.rex
# Rex › Settings › General › Client Info › "Remote Control" · default off
# Lets `rex do` act on the app; the theme step in install.conf.yaml needs it.
defaults write "$REX" rex.client.remoteControl -bool true
# Rex › Settings › Terminal › Selection › "Copy on selection" · default on
defaults write "$REX" Workspace.terminalCopyOnSelect -bool true
# Rex › Settings › Terminal › Typography › "Terminal font"
defaults write "$REX" Workspace.terminalFontName -string "JetBrainsMono Nerd Font Mono"

# Karabiner-Elements (cask: karabiner-elements) — real config is
# ~/.config/karabiner/karabiner.json (defaults holds only window geometry).

# Sparkle telemetry opt-out (telemetry ONLY — auto-update left enabled).
# SUSendProfileInfo controls the anonymous system-profile payload Sparkle appends
# to each appcast request. Every domain that carries Sparkle's own
# SUEnableAutomaticChecks key is a Sparkle app, so the set is discovered live
# rather than listed here.
while IFS= read -r d; do
  defaults read "$d" SUEnableAutomaticChecks >/dev/null 2>&1 || continue
  defaults write "$d" SUSendProfileInfo -bool false
done < <(defaults domains | tr ',' '\n' | sed 's/^ //')

if $check; then
  [ "$drift" = 0 ] && echo "macOS defaults match."
  exit $((drift > 0))
fi

for app in $relaunch; do open -a "$app" 2>/dev/null || true; done

# Dock and Finder read their domains at launch; everything else above is
# picked up live through cfprefsd or at the next login.
case " $written " in
  *" com.apple.dock "*|*" com.apple.spaces "*|*" com.apple.finder "*|*" com.apple.desktopservices "*|*" NSGlobalDomain "*)
    killall Dock Finder 2>/dev/null || true ;;
esac

if [ -n "$failed" ]; then
  printf 'macOS defaults applied with failed writes:\n%s' "$failed" >&2
  case "$failed" in */Library/Containers/*) echo "  a container write needs Full Disk Access for the terminal" >&2 ;; esac
  exit 1
fi
echo "macOS defaults applied, $(( $(wc -w <<<"$written") )) key(s) written."
