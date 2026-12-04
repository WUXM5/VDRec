# VDRec

Record an ego lite window, including the agent overlay ego draws around the page, without giving up one of your screens.

VDRec is a macOS menu bar app. It creates an invisible virtual display, moves the window you want to record onto it, records only that window, and puts it back when you stop. Everything ego lite draws outside the web page ends up in the video: the glowing border, the "Agent is in control" bar, the agent cursor and its action labels. Recorders that work inside the browser only see the page.

AI agents (Claude Code, Codex, pi) can start and stop recordings on their own with the bundled `vdrec` command.

The app's interface is in Simplified Chinese for now.

## Requirements

- macOS 15 or later. Builds are universal; only Apple silicon has been tested.
- ego lite

## Install

1. Download the DMG from [Releases](../../releases) and drag VDRec into Applications.
2. VDRec is not notarized, so macOS blocks the first launch. Run `xattr -dr com.apple.quarantine /Applications/VDRec.app`, or try to open it once and then allow it in System Settings → Privacy & Security.
3. Click the menu bar icon and grant Screen Recording and Accessibility, then quit and reopen VDRec.
4. On the first recording, macOS asks whether VDRec may bypass the system window picker. Allow it.

## Use it

Click the menu bar icon, pick an agent task space or an ego window, and click Record. Stop from the same panel. Videos are saved to `~/Movies/VDRec` unless you choose another folder.

Settings has the output folder, the window size (by default the same size as the Mac's built-in screen), the frame rate, and whether to include the system pointer. Videos are twice the window size in pixels.

## For AI agents

In Settings, under the agent section, click Install. VDRec links `~/.local/bin/vdrec` and copies its skill file to `~/.claude/skills/vdrec` (Claude Code) and `~/.agents/skills/vdrec` (Codex, pi), for the agents found on the Mac. Settings shows which ones are installed. Installed skill files are refreshed when VDRec is updated.

```bash
vdrec start --space-id 7 -s laptop   # record an ego task space; window as large as the built-in screen
vdrec stop                           # prints the video path, duration and size
vdrec status
vdrec list                           # ego windows on screen and ego task spaces
```

Each command prints one line of JSON. On failure it has `"ok": false` and an `error`, and exits with code 1. If VDRec isn't running, the command opens it. The full instructions for agents are in [Resources/SKILL.md](Resources/SKILL.md).

## Updates

VDRec checks for a new version every hour and downloads it in the background ([Sparkle](https://sparkle-project.org)). When one is ready, it asks before installing, at a moment that doesn't get in your way: when you open Settings, or after five minutes without keyboard or mouse input. It never asks or restarts during a recording. You can also check by hand in Settings.

After an update, the menu bar panel shows a line at the top; click it to see what changed. Settings → 更新记录… lists every version.

Releases are always signed with the same certificate, so macOS keeps the Screen Recording and Accessibility permissions across updates.

## How it works

- **Recording one window.** The private CoreGraphics class `CGVirtualDisplay` creates a HiDPI display 80 points taller than the window. VDRec moves and resizes the window with the Accessibility API, then ScreenCaptureKit records only ego lite, cropped to the window, and `SCRecordingOutput` writes H.264. When you stop, the window goes back to where it was and the display is removed. The window stays on a real display the whole time, so ego keeps drawing its effects at full frame rate.
- **Hidden agent spaces.** ego lite doesn't create a visible window for a task space nobody is watching. VDRec opens one the way a person would: it brings an ego window to the front, opens the Spaces overview (or uses it if you already have it open), scrolls to the space's card if it's out of view, hovers over the card, clicks "Open Space in new window", closes the overview if it opened it, and switches back to the app you were using. This takes about a second, and ego lite is in front for that second. ego lite only reacts to a hover while the real pointer is over its window: if your pointer is already over one of your own ego windows, VDRec uses that window and sends the hover to ego lite only, so your pointer doesn't move; otherwise the pointer jumps to the card and back in about half a second. After recording, that window is minimized again.
- **Permissions stay with the app.** The `vdrec` command sends requests to the app over a Unix socket in `~/Library/Application Support/VDRec` that only your user can open. Terminals and agents don't need Screen Recording permission.
- **`-s laptop`** uses the built-in display's current resolution in points. On Apple silicon this also works with the lid closed. Macs without a built-in display get 1920×1080.

## Limitations

- `CGVirtualDisplay` is a private API and may stop working after a macOS update.
- Opening hidden spaces depends on the labels and layout of ego lite's interface.
- VDRec is signed with a self-signed certificate, not a Developer ID, and is not notarized.
- Files are large: the video is twice the window size, encoded as H.264 at a bitrate macOS picks.
- While recording, the window is on the virtual display, so you won't see it on your own screens.

## Build from source

Requires the Xcode command line tools (Swift 6).

```bash
bash scripts/build-app.sh   # dist/VDRec.app and dist/VDRec-<version>.dmg (arm64 + x86_64)
```

A build you make yourself is ad-hoc signed unless `VDREC_SIGN_IDENTITY` names a code signing certificate in your keychain, so macOS asks for the permissions again after every rebuild. It doesn't update itself: only release builds set `VDREC_UPDATE_FEED`.

## License

[MIT](LICENSE). The app bundles [Sparkle](https://github.com/sparkle-project/Sparkle), which has its own MIT license (`Contents/Resources/LICENSE-Sparkle.txt`).
