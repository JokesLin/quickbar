<p align="center">
  <img src="./assets/AppIcon.png" width="128" height="128" alt="QuickBar App Icon" />
</p>

<h1 align="center">QuickBar</h1>

<p align="center">
  <strong>Ditch 800 MB+ Electron clients: a pure Swift / AppKit native macOS selection AI toolbar</strong>
</p>

<p align="center">
  <a href="https://github.com/JokesLin/quickbar/actions/workflows/ci.yml"><img src="https://github.com/JokesLin/quickbar/actions/workflows/ci.yml/badge.svg" alt="macOS CI" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-007AFF?style=flat-square&logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit-F05138?style=flat-square&logo=swift" alt="Swift AppKit" />
  <img src="https://img.shields.io/badge/Binary-~600KB-34C759?style=flat-square" alt="Binary ~600KB" />
  <img src="https://img.shields.io/badge/License-MIT-5856D6?style=flat-square" alt="MIT License" />
</p>

<p align="center">
  <a href="./README.md">简体中文</a> · <strong>English</strong>
</p>

---

**QuickBar** is an ultra-lightweight native macOS selection toolbar built with pure Swift and AppKit (no Xcode project required). Select text in any app and release the mouse to pop up a native `.hudWindow` vibrancy pill beside your cursor: `Translate | Summarize | Explain | ⚙`.

## Why QuickBar?

| Comparison | Typical Electron AI Client | QuickBar (Native Swift / AppKit) |
| :--- | :--- | :--- |
| Binary / Bundle Size | 300 MB – 600 MB+ | **~600 KB** native binary |
| Resident RAM | 500 MB – 1.5 GB+ | **~30–50 MB**, `0% CPU` idle |
| Window Focus | Steals focus and interrupts reading | `.nonactivatingPanel` **never steals focus** |
| Clipboard Safety | Often overwrites system clipboard | **Accessibility-first capture** with **lossless clipboard snapshot/restore** fallback |
| Look & Feel | Web wrapper | Native `.hudWindow` vibrancy (**System / Light / Dark**) |

## Highlights

- **Pop-up on Text Selection + Custom Hotkeys & 4th Action** — Triggered on drag-select or double/triple-click, with per-app exclusion list, selectable global hotkey presets (`Option+D/Space/S/Q`, `Ctrl+Option+D`, `Cmd+Shift+D`), and an optional 4th customizable AI action button (e.g. *Polish*).
- **Pure Swift Translation + macOS Native Offline Translation**:
  - **Fast Translation**: Pure Swift native `URLSession` Bing translation (HTTP/2 keep-alive + automatic 900-char chunking, zero Python subprocess spawn) with native Apple `Translation` offline support on macOS 26+ and one-click **AI Refine** toggle.
  - **OpenAI-Compatible HTTP API**: Native `URLSession` SSE streaming with one-click presets for **DeepSeek, OpenAI, OpenRouter, Volcengine Ark, and local Ollama**, built-in **Test Connection**, and automatic macOS Keychain storage for your API key.
  - **Optional Local CLI Backend**: Also supports local `doubao` CLI streaming with automatic idle memory recycling.
- **Local History Manager** — Saves results locally (`~/.config/quickbar/history.json`) with instant search, action filtering, one-click copy, and Markdown export.

## Quick Start

### Option 1: Prebuilt App (Universal 2: Apple Silicon + Intel)
Download the latest `QuickBar-v*.zip` from [Releases](https://github.com/JokesLin/quickbar/releases), unzip, and drag `QuickBar.app` into `/Applications/`.

```bash
# First launch for ad-hoc signed open-source build:
xattr -dr com.apple.quarantine /Applications/QuickBar.app
```

### Option 2: Homebrew Cask (Apple Silicon)
```bash
brew tap JokesLin/tap
brew install --cask quickbar
```

### Option 3: Build from Source (Zero Xcode Required)
```bash
git clone https://github.com/JokesLin/quickbar.git
cd quickbar
bash scripts/build.sh --install-agent
```

### First-Time Setup
1. Launch `QuickBar` and click **Open System Settings** to grant **Accessibility** permission.
2. Open the **Engine & Prompts** tab, switch AI Provider to **OpenAI-Compatible HTTP API**, pick a preset (e.g. DeepSeek / OpenAI / Ollama), and enter your API Key (leave empty for local Ollama).
3. Select text in Safari, Zotero, Cursor, Notes, or any other macOS app!

## Tests

```bash
/usr/bin/python3 -m unittest discover -s tests -v
mkdir -p build
swiftc -O -parse-as-library -framework AppKit -framework Foundation \
  Sources/Config.swift Sources/HistoryStore.swift Sources/Engines.swift \
  tests/QuickBarCoreTests.swift -o build/QuickBarCoreTests
./build/QuickBarCoreTests
```

## Related Native macOS Tools

- **[micloud-finder](https://github.com/JokesLin/micloud-finder)** — Native macOS Finder File Provider extension for Xiaomi Cloud Drive (on-demand download, HTTP Range streaming, space manager, auto-renew; zero Xcode build).
- **[apple-music-folder-sync](https://github.com/JokesLin/apple-music-folder-sync)** — Sync local or mounted cloud MP3 folders into Apple Music playlists with automatic high-res cover art repair.

## License

[MIT](./LICENSE)
