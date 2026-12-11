# VDRec

Record any app window on an invisible virtual display, without giving up one of your screens.

VDRec is a macOS menu bar app. It creates an invisible virtual display, moves the window you want to record onto it, records only that window, and puts it back when you stop. The window is never covered by other windows, it has exactly the size you asked for, and your own screens stay free.

People pick a window in the menu bar. AI agents (Claude Code, Codex, pi) start and stop recordings on their own with the bundled `vdrec` command, for example to record the browser, app or terminal they are driving.

VDRec started as a recorder for ego lite and still records everything ego lite draws around the page: the glowing border, the "Agent is in control" bar, the agent cursor and its action labels. Recorders that work inside the browser only see the page.

The interface and messages are in English or Simplified Chinese, following the system language.

## Requirements

- macOS 15 or later. Builds are universal; only Apple silicon has been tested.

## Install

1. Download the DMG from [Releases](../../releases) and drag VDRec into Applications.
2. VDRec is not notarized, so macOS blocks the first launch. Run `xattr -dr com.apple.quarantine /Applications/VDRec.app`, or try to open it once and then allow it in System Settings → Privacy & Security.
3. Click the menu bar icon (a small screen) and grant Screen Recording and Accessibility from the two cards, then quit and reopen VDRec.
4. The first time the panel opens after that, macOS asks whether VDRec may bypass the system window picker. Allow it.

## Use it

Click the menu bar icon, pick a window, and click Record. Stop from the same panel. Videos are saved to `~/Movies/VDRec` unless you choose another folder.

- **Any app.** The panel lists the windows of every app with a thumbnail, including minimized ones and windows on other desktops. While ego lite is running, its agent task spaces are listed first.
- **Several windows in one video.** Click the ring at the start of each row (or ⌘-click the rows). The numbers in the rings are the left-to-right order; a small preview shows the layout, and Record Together records them side by side on one virtual display.
- **Several recordings at once.** Start another recording while one is running; each gets its own virtual display.
- **Watch it live.** A recorded window is not on your screens. Each recording is a card in the panel with a small live picture; click it for a floating monitor window (view only) with a timer and a Stop button. Recordings started by an agent are marked ✦ Agent.
- **When it's done**, the panel shows the finished video with Play and Show in Finder. The three most recent videos are listed below.
- **The menu bar icon** turns into a red pill with a timer while you record, and into a dark pill with ✦ and a count while only agents record.
- **Settings**: the output folder, the window size (by default the same size as the Mac's built-in screen), the frame rate, H.264 or HEVC, video pixels at 2× or 1× the window size, the system pointer, and the app's sound.

## For AI agents

In Settings, under For AI Agents, click Install next to the command line or an agent. VDRec links `~/.local/bin/vdrec` and copies its skill file to `~/.claude/skills/vdrec` (Claude Code) and `~/.agents/skills/vdrec` (Codex, pi), for the agents found on the Mac. Settings shows which ones are installed. Installed skill files are refreshed when VDRec is updated.

```bash
vdrec list                               # windows that can be recorded (and ego lite task spaces)
vdrec start --window-id 34460 -s laptop  # or --app "Google Chrome" [--title text], --pid N, --space-id 7
vdrec status
vdrec stop                               # prints the video path, duration and size
```

Several windows in one video:

```bash
vdrec screen create -s laptop                          # a standing virtual screen
vdrec screen place s1 --app Safari --frame 0,0,756,982
vdrec screen place s1 --app Terminal --frame 756,0,756,982
vdrec start --screen s1
vdrec stop
vdrec screen remove s1                                 # windows go back where they were
```

Each command prints one line of JSON. On failure it has `"ok": false` and an `error`, and exits with code 1. If more than one window matches, the command fails and lists the candidates instead of picking one. If VDRec isn't running, the command opens it. Run `vdrec --help` for every option; the full instructions for agents are in [Resources/SKILL.md](Resources/SKILL.md).

A recorded window sits on a display nobody can click, so an agent has to drive it without the real mouse pointer: CDP or Playwright, accessibility actions, AppleScript, `simctl`, `tmux send-keys`.

## Updates

VDRec checks for a new version every hour and downloads it in the background ([Sparkle](https://sparkle-project.org)). When one is ready, it asks before installing, at a moment that doesn't get in your way: when you open Settings, or after five minutes without keyboard or mouse input. It never asks or restarts while it is recording or holding a virtual screen. You can also check by hand in Settings.

After an update, the menu bar panel shows a line at the top; click it to see what changed. Settings → Release Notes… lists every version.

Releases are always signed with the same certificate, so macOS keeps the Screen Recording and Accessibility permissions across updates.

## How it works

- **Recording one window.** The private CoreGraphics class `CGVirtualDisplay` creates a HiDPI display 80 points taller than the window. VDRec moves and resizes the window with the Accessibility API, then ScreenCaptureKit records only that window's app, cropped to the window, and `SCRecordingOutput` writes H.264 or HEVC. When you stop, the window goes back to where it was and the display is removed. A window that can't be resized is recorded at its own size. The window stays on a real display the whole time, so the app keeps drawing at full frame rate.
- **Where the virtual display goes.** macOS attaches a new display to the right of the main one and pushes other screens aside, so a virtual display could end up between two monitors and the pointer would have to cross an invisible screen to get from one to the other. VDRec puts the other screens back where they were and moves its display outside the bottom-right corner of the screen that reaches furthest right and down, where it touches only that corner. If displays are plugged in, unplugged or rearranged while it exists, VDRec moves it there again.
- **Finding windows.** The Accessibility API only lists the windows on the current desktop. VDRec also finds windows on other desktops and in full-screen spaces by probing the app's accessibility element ids (the approach AltTab uses), and keeps only windows that are on some desktop, which leaves out windows an app keeps hidden.
- **Several windows.** A standing virtual screen (`vdrec screen create`) is the same kind of display, kept until you remove it. Recording it captures everything on it below its menu bar. Picking several windows in the panel does the same with a temporary screen and an automatic side-by-side layout.
- **Sound.** With sound on, a window recording contains only that app's sound; a whole-screen recording contains the Mac's sound.
- **Hidden ego lite spaces.** ego lite doesn't create a visible window for a task space nobody is watching. VDRec opens one the way a person would: it brings an ego window to the front, opens the Spaces overview (or uses it if you already have it open), scrolls to the space's card if it's out of view, hovers over the card, clicks "Open Space in new window", closes the overview if it opened it, and switches back to the app you were using. This takes about a second, and ego lite is in front for that second. ego lite only reacts to a hover while the real pointer is over its window: if your pointer is already over one of your own ego windows, VDRec uses that window and sends the hover to ego lite only, so your pointer doesn't move; otherwise the pointer jumps to the card and back in about half a second. After recording, that window is minimized again.
- **Permissions stay with the app.** The `vdrec` command sends requests to the app over a Unix socket in `~/Library/Application Support/VDRec` that only your user can open. Terminals and agents don't need Screen Recording permission.
- **`-s laptop`** uses the built-in display's current resolution in points. On Apple silicon this also works with the lid closed. Macs without a built-in display get 1920×1080.
- **Quitting.** When VDRec quits, it first stops every recording, finishes the files, and puts every window back.

## Limitations

- VDRec relies on private macOS interfaces (`CGVirtualDisplay`, and a few accessibility and window-server calls for finding windows). They may stop working after a macOS update.
- While recording, the window is on the virtual display: you won't see it on your own screens, and whatever drives it can't use the real pointer.
- Only ego lite draws an agent cursor. In other apps the video shows no pointer unless the automation tool draws one.
- The virtual display touches your screens only at one corner. Whether a fast flick of the pointer into that corner can get onto it has not been tested.
- Windows on other desktops are found among the first 1000 accessibility elements of an app. A long-running app that has opened very many windows may have windows VDRec can't find until you switch to their desktop.
- macOS writes a video frame only when the picture changes. If nothing changes at the end of a recording, some players show the video as ending at the last change.
- H.264 files at 2× are large; the bitrate is chosen by macOS. In one 10-second test of a 1280×720 window with changing text, H.264 at 2× was 39 MB, HEVC at 2× 8 MB, and H.264 at 1× 15 MB.
- Opening hidden ego lite spaces depends on the labels and layout of ego lite's interface.
- VDRec is signed with a self-signed certificate, not a Developer ID, and is not notarized.

## Build from source

Requires the Xcode command line tools (Swift 6).

```bash
bash scripts/build-app.sh   # dist/VDRec.app and dist/VDRec-<version>.dmg (arm64 + x86_64)
```

A build you make yourself is ad-hoc signed unless `VDREC_SIGN_IDENTITY` names a code signing certificate in your keychain, so macOS asks for the permissions again after every rebuild. It doesn't update itself: only release builds set `VDREC_UPDATE_FEED`.

## License

[MIT](LICENSE). The app bundles [Sparkle](https://github.com/sparkle-project/Sparkle), which has its own MIT license (`Contents/Resources/LICENSE-Sparkle.txt`).
