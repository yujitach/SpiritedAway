# Spirited Away

A small macOS menu bar app that automatically **hides** applications you haven't
used for a while. It never quits them: it just hides them, as ⌘H would.

This re-creates the classic *Spirited Away* utility, which stopped being updated
around 2009, as a modern Swift app.

## Features

- A ghost in the menu bar. It is dimmed while hiding is paused.
- **Hide After**: choose how long an app may sit in the background before it is
  hidden. The default is 10 minutes. Presets run from 15 seconds to 1 hour, and
  you can enter a custom number of minutes. An app that is on top on one of your
  displays is kept, even if you are working on another display.
- **Hide Even When Frontmost**: turn this on to hide such apps too, so that only
  the active app is kept. Off by default.
- **Never Hide**: a list of running apps, each with a live "hides in m:ss"
  countdown. Check an app to exclude it. You can also add apps that aren't
  running.
- **Duplicate Finder Windows**: when several Finder windows show the same
  folder, the one you used most recently is kept. The others are closed once
  they have been unused longer than a limit, 1 hour by default, adjustable from
  15 minutes to 1 day. *Close Duplicates Now* does it at once. Windows that
  don't show a real folder (Recents, AirDrop, searches) are never touched.
- **Hide Inactive Apps Now** (⌘H while the menu is open). This hides everything
  but the active app, including apps on top on other displays.
- **Pause / Resume**.
- **Launch at Login**, which uses `SMAppService`. The app has to be in
  `/Applications` for this to work.

## Localization

The app is in English and Japanese. Strings live in two String Catalogs:
`Sources/SpiritedAway/Localizable.xcstrings` for the UI, and `InfoPlist.xcstrings`
for the permission prompt text. Edit them in Xcode's catalog editor. New
`String(localized:)` strings are added to the catalog automatically when you
build. To try Japanese without changing the system language, set *Edit
Scheme ▸ Run ▸ Options ▸ App Language* to Japanese.

## Building

Requires Xcode 16 or later. The app runs on macOS 13+.

Open `SpiritedAway.xcodeproj` and build the **SpiritedAway** scheme. To get the
app, use *Product ▸ Archive* (then *Distribute App ▸ Copy App*), or *Product ▸
Show Build Folder in Finder* after a Release build. Swift files added to
`Sources/SpiritedAway/` are picked up automatically, because the folder is synced.

You can also build from the command line:

```bash
./build.sh            # builds build/Spirited Away.app (Release, universal)
./build.sh install    # also copies it to /Applications
```

The app icon is the menu bar ghost on a colored tile. After changing
`GhostIcon.swift` or `Resources/make-icon.swift`, run `./make-icon.sh` to redraw it.

The app is ad-hoc signed ("Sign to Run Locally"). To sign with your own
Developer ID, pick a team under *Signing & Capabilities*.

Hiding apps needs no special permission, because it uses the public
`NSRunningApplication.hide()` API. Closing duplicate Finder windows talks to
Finder via AppleScript. macOS asks once whether Spirited Away may control
Finder; the answer lives in *System Settings ▸ Privacy & Security ▸
Automation*. The app has the `com.apple.security.automation.apple-events`
entitlement for this.

## How it works

`AppHider` listens to `NSWorkspace` activate, deactivate and launch
notifications and records when each app was last frontmost. A one-second timer
hides every regular app that is not active, not on top on any display
(unless *Hide Even When Frontmost* is on), not already hidden, not excluded, and has been in the background longer than the
timeout. `TopApps` finds the top app on each display from the front-to-back
window list (`CGWindowListCopyWindowInfo`), which needs no permission as long as
window titles aren't read. Once an app gets covered, its countdown starts over.

`FinderWindowCloser` asks Finder for its windows every 30 seconds, and whenever
Finder comes to or leaves the front. A window counts as used when it is the
front Finder window while Finder is active, or when it is browsed to another
folder. All AppleScript runs on one background thread (`FinderScripting`),
using bulk queries (a few Apple events per check), so the menu never waits on
Finder. Debug builds log what they see under the subsystem
`local.SpiritedAway`:

```bash
log stream --level debug --predicate 'subsystem == "local.SpiritedAway"'
```

Settings are stored in the `local.SpiritedAway` defaults domain.
