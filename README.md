<p align="center">
  <img src="assets/icon.png" width="160" alt="Let It Snow icon">
</p>

<h1 align="center">Let It Snow ❄️</h1>

<p align="center">
  A tiny macOS menu-bar app that makes it snow on your desktop.<br>
  The snow piles up on your windows and your Dock, slides off when you move them,<br>
  and scatters when you sweep your mouse through it.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-12%2B-blue" alt="macOS 12+">
  <img src="https://img.shields.io/badge/Intel%20%26%20Apple%20Silicon-supported-brightgreen" alt="Intel and Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-AppKit-orange" alt="Swift + AppKit">
</p>

<p align="center">
  <img src="assets/demo.gif" width="800" alt="Snow piling up on a window, then brushed away with the mouse">
</p>

<p align="center"><a href="assets/demo.mp4">▶️ Watch the full demo video</a></p>

---

## Features

- 🌨️ **Snow over everything** – flakes drift over all your apps, and clicks go right through.
- 🏔️ **It piles up** – snow settles on top of windows, desktop widgets, desktop icons and the Dock (matching its exact width).
- 🪟 **Move a window, it falls** – drag or close a window and its snow slides off.
- 🖱️ **Brush it away** – sweep the mouse through the snow and it scatters.
- 🌪️ **Light, Normal or Blizzard** – pick the intensity from the menu bar.
- 💤 **Pause and melt** – stop the snow and watch it melt away.
- 🖥️ **Every screen** – snow falls on all your displays, not just the main one.
- 🔋 **Easy on the battery** – flakes are pre-drawn sprites, drawing happens off the main thread, and it stops completely when your screen sleeps or locks, or once paused snow has melted.
- 💻 **Runs on Intel Macs too** – a few Swift files, no Xcode project needed.

## Download

**[⬇️ Download LetItSnow.zip](https://github.com/shahadbayamin/Let-It-Snow/releases/latest/download/LetItSnow.zip)** (works on Intel and Apple Silicon)

1. Unzip it and drag **Let It Snow.app** into your **Applications** folder.
2. Open it. The first time, macOS will say it can't verify the developer, because the app isn't notarized by Apple.
   Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.
3. Allow **Accessibility** when asked, so the snow can sit on your Dock.

## Build it yourself

### Requirements

- macOS 12 or later (Intel or Apple Silicon)
- Xcode Command Line Tools (`xcode-select --install`)

### Build & run

```bash
git clone https://github.com/shahadbayamin/Let-It-Snow.git
cd Let-It-Snow
bash build.sh
open "Let It Snow.app"
```

Or just double-click **`Build Let It Snow.command`** in Finder.

## Install

Double-click **`Install Let It Snow.command`**. It copies the app to `/Applications` and starts it automatically at login.
To remove it, double-click **`Uninstall Let It Snow.command`**.

## Permissions

To let the snow sit on the Dock, Let It Snow asks for **Accessibility** access
(System Settings → Privacy & Security → Accessibility). It only reads where the Dock and desktop icons are on screen, never what's in them.
Without the permission it still snows, and the snow piles up along the bottom of the screen.

## How it works

| Piece | What it does |
|---|---|
| Transparent overlay windows | One borderless, click-through `NSWindow` per screen, above everything, on every Space |
| `CGWindowListCopyWindowInfo` | Finds the other apps' windows so snow can land on them |
| Accessibility API | Reads where the Dock and desktop icons are |
| Snow piles | Each surface is a row of columns that fill up, with snow sliding to lower neighbours |
| Core Graphics | Draws the piles and copies pre-drawn flake sprites, up to 30 fps, off the main thread |
| Power saving | The timer stops when screens sleep, the session locks, or there is nothing left to draw |

## Project structure

```
Sources/
  main.swift                   entry point
  AppDelegate.swift            windows per screen, menu bar, timer, sleep/wake
  SnowView.swift               snow simulation and drawing for one screen
  WindowTracker.swift          finds other windows and the Dock
  Pile.swift                   snowflakes and snow piles
  Settings.swift               intensity and tuning values
build.sh                       builds "Let It Snow.app" with swiftc
Build Let It Snow.command      double-click: build and run
Install Let It Snow.command    double-click: install to /Applications + start at login
Uninstall Let It Snow.command  double-click: remove it
Make Release.command           double-click: build LetItSnow.zip for a download
AppIcon.icns                   the app icon
```

## Credits

The idea comes from **[Snowfall](https://snowfallmac.com)**, a paid Mac app by another developer.
It only runs on Apple Silicon Macs, so I made this small version for my Intel Mac.
This project is not affiliated with it, and none of its code or artwork is used here.
If you have an Apple Silicon Mac and enjoy the idea, go support the original! ❄️

Built with the help of [Claude](https://claude.ai).

## License

© 2026 Shahad Bayamin. All rights reserved.
The app is free to download and use. The code may not be copied, reused or sold without permission – see [LICENSE](LICENSE).
