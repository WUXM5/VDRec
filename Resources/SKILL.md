---
name: vdrec
description: Record a video of an ego lite task space, including ego's agent overlay (glow border, "Agent is in control" bar, agent cursor and action labels), without taking over the user's screen. Use when the user asks you to record, screen-record, 录屏, 录制, or make a demo video of the browser work you do in ego lite.
---

# vdrec

`vdrec` asks the VDRec app to record one ego lite window. VDRec moves that window onto an invisible virtual display, records only the window, and puts it back when you stop. The user's own screens are not used. The video includes everything ego draws around the page, such as the agent cursor and the label you pass to pointer actions.

If `vdrec` is not on PATH, use `~/.local/bin/vdrec` or `/Applications/VDRec.app/Contents/Helpers/vdrec`.

## Commands

Every command prints one line of JSON. `"ok": false` comes with an `error` message and exit code 1.

```bash
vdrec start --space-id 7 -s laptop       # the ego-browser task space id; window sized like the laptop screen
vdrec start --space "descriptive goal" -s laptop        # or the task space name
vdrec start --space-id 7 -s laptop -o /abs/path/demo.mp4 -t 120   # optional output path; stop by itself after 120 s
vdrec status                             # {"recording": true, "target": ..., "elapsed": ...}
vdrec stop                               # {"output": "/…/demo.mp4", "seconds": 42.1, "width": 3024, "height": 1964}
vdrec list                               # ego windows on screen and ego task spaces
```

Other options: `-r 30` sets the frame rate, and `--cursor` also records the system mouse pointer. Without `-o`, the file goes to the folder set in VDRec (by default `~/Movies/VDRec`).

## Window size

Always pass `-s laptop` unless the user names a size. It makes the recorded window as large as the Mac's built-in laptop screen, so the video looks like ego does on the user's laptop. It works with the lid closed too.

- Do not size the window by an external monitor, and do not look up display sizes yourself. VDRec works out the laptop screen size.
- If the user names a size, pass it as `-s 1280x720` (width x height in points).
- The `start` result has `size`, the window size used in points. The video is twice that in pixels (`1512x982` gives a 3024×1964 video). A Mac without a built-in screen gets `1920x1080`.

## Recording your ego-browser work

1. Create or continue the task space first, and print its `taskSpaceId`.
2. Run `vdrec start --space-id <id> -s laptop` in your shell before the steps you want on video.
3. Do the browser work. Pass a short `label` to pointer actions so the cursor label reads well in the video.
4. Run `vdrec stop` and give the user the `output` path.
5. Call `finish()` on the space after `vdrec stop`. If the space window closes first, VDRec stops by itself and keeps the video.

## What the user will notice

- When the space is not open on screen, VDRec opens it in its own window: it brings an ego window to the front, opens ego's Spaces overview there, hovers over the space's card, clicks "Open Space in new window", closes the overview, and switches back to the app that was in front. This takes about a second. If the user's pointer is over one of their own ego windows, it doesn't move; otherwise it jumps to the card and back in about half a second. Mention it to the user before the first recording.
- After `stop`, a window VDRec opened this way is put back and minimized to the Dock.
- The menu bar icon turns red while recording.

## When it fails

- A permission error (Screen Recording or Accessibility for VDRec): stop and ask the user to grant it in System Settings, then reopen VDRec. Do not retry in a loop.
- `ego lite 没在运行` or no ego window on screen: ask the user to open ego lite; VDRec needs one ego window on screen to open the Spaces overview.
- Do not record pages that show secrets unless the user asked for it.
