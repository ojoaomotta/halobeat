<div align="center">

# ✦ HaloBeat

### Ambient screen-edge lighting that orbits and pulses to every beat of your music.

Native desktop apps for **macOS** (Swift + Metal + CoreAudio) and **Windows 10/11** (.NET 8 WPF + SkiaSharp + WASAPI).

![Platform](https://img.shields.io/badge/Platform-macOS%2015%2B%20%7C%20Windows%2010%2F11-fb6e90?style=flat-square)
![macOS](https://img.shields.io/badge/macOS-Swift%206%20%E2%80%A2%20Metal%20%E2%80%A2%20CoreAudio-1f4dff?style=flat-square)
![Windows](https://img.shields.io/badge/Windows-.NET%208%20%E2%80%A2%20SkiaSharp%20%E2%80%A2%20WASAPI-6a2cf5?style=flat-square)
![Lyrics](https://img.shields.io/badge/Lyrics-LRCLIB%20Synced-ff2f92?style=flat-square)

</div>

---

## ✨ Features

- **Beat-Driven Orbiting Edge Glow** — A silky luminous arc sweeps around the borders of your display with ease-in-out spring momentum, accelerating around corners on every kick/beat while keeping the opposite edge calm and unobtrusive.
- **Automatic Album Color Extraction** — Extracts a vibrant **Primary (60%)** and **Secondary (40%)** palette directly from the current track's artwork, cross-fading smoothly between songs.
- **100% On-Device Audio Analysis** — Real-time 1024-sample Hann-windowed FFT with adaptive BPM onset detection:
  - **macOS:** CoreAudio Process Tap (`CATapDescription`) — zero screen recording, nothing saved.
  - **Windows:** WASAPI Loopback — zero permissions required.
- **Universal Music Integration**
  - **macOS:** Instant integration with **Apple Music** and **Spotify** (distributed notifications + playback controls + high-res iTunes artwork fallback).
  - **Windows:** Native **SMTC** (`GlobalSystemMediaTransportControls`) — works automatically with **Spotify, Apple Music, YouTube Music, Chrome, Edge, and Media Player**.
- **Motion Artwork Player & Synced Lyrics** — Card mode, full-bleed Motion Artwork mode, and real-time time-synced lyrics powered by **LRCLIB** with millisecond sync offset (`ms`) adjustment.
- **Liquid Glass Lock Screen Player (macOS)** — Full-screen ambient lock player with SF Pro Rounded Liquid Glass clock & date, compact vertical glass controls (`-15s`, `Prev`, `Play/Pause`, `Next`, `+15s`), vertical volume pill, and Keep Screen Awake.
- **Full Customization & Multi-Monitor Support** — Interactive circular **HSV Color Wheels** (override album colors), `2 Colors` / `1 Color` gradient modes, `Music Sync` / `Breathing` / `Still` animations, Notch compatibility (macOS), Thickness & Glow sliders, per-display or All Displays targeting, and **Start with macOS / Windows**.

---

## 🗂️ Repository Structure

```text
halobeat/
├── macOS/                    # Native Swift 6 + SwiftUI + AppKit + Metal + CoreAudio app
│   ├── Package.swift
│   ├── Resources/Info.plist
│   ├── Sources/Lumn/
│   │   ├── Audio/            # CoreAudio Process Tap + vDSP FFT beat engine
│   │   ├── Models/           # Persistent settings & HSV color model
│   │   ├── Overlay/          # Metal shader + multi-display click-through overlay
│   │   ├── Services/         # Apple Music & Spotify monitor, color extractor, LRCLIB
│   │   └── UI/               # Menu bar popover, HSV wheels, Motion Player, Lock Screen
│   └── build_app.sh          # One-command release build & Lumn.app bundler
├── Windows/                  # Native .NET 8 WPF + SkiaSharp + NAudio WASAPI + SMTC app
│   ├── Lumn.csproj
│   ├── Audio/                # WASAPI Loopback + FFT beat detector
│   ├── Models/               # JSON settings & HSV color model
│   ├── Overlay/              # Win32 click-through SkiaSharp multi-monitor overlay
│   ├── Services/             # Windows SMTC monitor, color extractor, LRCLIB
│   ├── UI/                   # System tray, HSV wheels, Settings, Motion Player
│   ├── build_windows.bat     # Double-click builder for standalone dist\Lumn.exe
│   └── build_windows.ps1
└── .github/workflows/
    └── build-windows.yml     # Automated Windows single-file EXE build via GitHub Actions
```

---

## 🚀 Quick Start

### macOS (15.0+ — Intel & Apple Silicon)

```bash
cd macOS
./build_app.sh
cp -R build/Lumn.app /Applications/
open /Applications/Lumn.app
```

> **Tip:** Grant **System Audio** permission when prompted so the edge glow orbits and pulses to the beat of your music.

### Windows 10 / 11 (x64)

1. Install the [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0).
2. Open the `Windows/` folder and double-click **`build_windows.bat`** (or run `.\build_windows.ps1` in PowerShell).
3. Launch **`Windows\dist\Lumn.exe`** — it lives cleanly in your System Tray next to the clock.

> **Or download the pre-built `Lumn.exe`** directly from the **Actions** tab of this repository (automatically compiled on every push!).

---

## 🎨 Customization Controls

| Section | Controls |
| :--- | :--- |
| **Shape the light** | Gradient (`2 Colors` / `1 Color`), Animation (`Music Sync` / `Breathing` / `Still`), Notch compatibility, Thickness, Glow |
| **Pick the colors** | Override album color toggle, Primary (60%) & Secondary (40%) HSV Color Wheels + Brightness sliders, Display selector |
| **Set it and forget it** | Lock screen player, Keep screen awake while playing, Show in Dock / Start with Windows |

---

<div align="center">
Made for personal use with Swift, Metal, CoreAudio, .NET 8, SkiaSharp & WASAPI.
</div>
