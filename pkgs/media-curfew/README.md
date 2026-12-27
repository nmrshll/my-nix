# Media Curfew

Native macOS agent that closes Preview and Quick Look from **20:00 to 05:00**,
and mpv and VLC from **22:00 to 05:00**, every day in the current local time zone.
ChatGPT is hidden from **22:20 to 05:00** while its process stays running.
Zed, Visual Studio Code and Void close from **22:30 to 05:00**, including on
relaunch. Matching uses the app bundle ID or, when unavailable, the exact main
executable path within the named app. Save edits before 22:30. Editors receive
SIGTERM and then SIGKILL after two seconds if still running.
Reactivating or reopening ChatGPT hides it again through the same launch,
activation and timer checks. The agent does not send ChatGPT termination signals.
Start times are inclusive and 05:00 is exclusive. Preview includes PDFs and
Quick Look includes all file types shown through Finder’s Space-bar preview. The policy is in
`Policy.swift`; the Nix package is exposed as `pkgs.own.media-curfew`.

The AppKit notice has one action, **Back to other apps**. It dismisses the notice
without changing enforcement. There is no snooze, extra time, unlock or quit
control. The program requires neither Accessibility nor Screen Recording access.

Launch and activation notifications trigger immediate checks. A one-second timer
also catches already-open previews at 20:00, existing playback at 22:00 and
terminal/audio-only processes. Wake
and session activation trigger checks; every check reads wall time again, so DST
and time-zone changes follow the Mac's current clock. An activity assertion stops
App Nap from delaying checks while still allowing the computer to sleep.

Preview matches `com.apple.Preview` or the exact `Preview` executable. Quick Look
matches `com.apple.quicklook.QuickLookUIService` / `com.apple.quicklook.ui.helper`
or the exact `QuickLookUIService` / `QuickLookUIHelper` executables.

Video players match `io.mpv` / `org.videolan.vlc` bundle IDs or exact executable names
`mpv`, `mpv-unwrapped`, `vlc` (case insensitive), including Nix's dot-prefixed
`-wrapped` executables. Only processes owned by the agent's user are stopped.
The agent sends SIGTERM first, allowing normal player shutdown and mpv resume
saving, then SIGKILL if still running after two seconds. PID, owner, executable
and process start time are checked before signalling to avoid PID reuse.

This is a user-session restriction, not an execution authorization service. A
player can start briefly before being closed. Deliberately unloading the agent,
modifying its configuration, changing the clock or disguising an executable can
bypass it. The launchd service should use KeepAlive to recover from crashes.

## Validation

From the nix-home checkout, using its pinned nixpkgs and the local package repo:

```sh
nix build --impure --no-write-lock-file \
  --override-input my-nix path:/Users/me/src/scripts/my-nix \
  .#darwinConfigurations.mac2024.pkgs.own.media-curfew --no-link -L
```

The check phase exhausts every minute of the day in three time zones, checks the
London DST transitions, all four schedules and executable/bundle matching, and starts isolated dummy app
processes to verify enumeration, identity validation, SIGTERM and SIGKILL. It does
not change the clock or stop actual media players.

ChatGPT matching uses the exact executable name `ChatGPT` or the standalone app
bundle ID `com.openai.chat`. The installed ChatGPT app also uses
`com.openai.codex`, so that shared bundle ID alone is not sufficient. Tests verify
that a ChatGPT process is excluded from enumeration for termination. Hiding keeps
the app alive; background work remains subject to the app’s own behavior and
macOS sleep settings. The curfew releases at 05:00 without automatically bringing
ChatGPT back to the foreground.

A disposable LaunchServices GUI fixture verified that hiding leaves its process
alive and a background timer progressing. `NSRunningApplication.hide()` returned
false even though the app became hidden on the next event-loop pass, so notice
display follows the hide request rather than that synchronous return value.
