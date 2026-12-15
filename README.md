# Spirited Away

A small macOS menu bar app that automatically **hides** applications you haven't
used for a while. It never quits them: it just hides them, as ⌘H would.

This re-creates the classic *Spirited Away* utility, which stopped being updated
around 2009, as a modern Swift app.

## Features

- A ghost in the menu bar. It is dimmed while hiding is paused.
- **Hide After**: choose how long an app may sit in the background before it is
  hidden. Presets run from 15 seconds to 1 hour, and you can enter a custom
  number of minutes.
- **Never Hide**: a list of running apps, each with a live "hides in m:ss"
  countdown. Check an app to exclude it. You can also add apps that aren't
  running.
- **Hide Inactive Apps Now** (⌘H while the menu is open).
- **Pause / Resume**.
- **Launch at Login**, which uses `SMAppService`. The app has to be in
  `/Applications` for this to work.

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

The app is ad-hoc signed ("Sign to Run Locally"). To sign with your own
Developer ID, pick a team under *Signing & Capabilities*. It needs no special permissions, because hiding other
apps uses the public `NSRunningApplication.hide()` API.

## How it works

`AppHider` listens to `NSWorkspace` activate, deactivate and launch
notifications and records when each app was last frontmost. A one-second timer
hides every regular app that is not active, not already hidden, not excluded,
and has been in the background longer than the timeout.

Settings are stored in the `local.SpiritedAway` defaults domain.
