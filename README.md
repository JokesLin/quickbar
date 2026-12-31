<p align="center">
  <img src="./assets/AppIcon.png" width="128" height="128" alt="QuickBar App Icon" />
</p>

<h1 align="center">QuickBar</h1>

<p align="center">
  <strong>告别重型 Electron：纯 Swift / AppKit 打造的 macOS 原生划词 AI 工具栏</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-007AFF?style=flat-square&logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit-F05138?style=flat-square&logo=swift" alt="Swift AppKit" />
  <img src="https://img.shields.io/badge/Binary-~570KB-34C759?style=flat-square" alt="Binary ~570KB" />
  <img src="https://img.shields.io/badge/License-MIT-5856D6?style=flat-square" alt="MIT License" />
</p>

---

**QuickBar** 是一款极致轻量的 macOS 原生划词工具栏。不需要为了划词翻译、总结、解释而长期挂着 800 MB+ 的 Electron AI 桌面端——在任意软件里**划选文字松手**，鼠标旁立即浮出原生毛玻璃微胶囊：`翻译 | 总结 | 解释 | ⚙`。

## 为什么做 QuickBar？

| 对比维度 | 传统 Electron AI 客户端 | QuickBar（原生 Swift / AppKit） |
| :--- | :--- | :--- |
| 安装包 / 二进制体积 | 300 MB – 600 MB+ | **~570 KB** 原生二进制 |
| 常驻后台内存 | 500 MB – 1.5 GB+ | **~30–50 MB**，空闲 `0% CPU` |
| 窗口焦点影响 | 经常抢占前台焦点，打断阅读/写作 | `.nonactivatingPanel` **全程不抢焦点** |
| 剪贴板保护 | 部分工具直接覆写系统剪贴板 | **AX 静默取词优先**，兜底时**无损快照并还原** |
| 视觉与主题 | Web 渲染壳子，割裂感强 | 原生 `.hudWindow` 毛玻璃，支持**跟随系统 / 浅色 / 深色** |

## 核心特性

- **划选松手自动浮出**：拖选或双击/三击选中文本，鼠标旁即时弹出毛玻璃工具条；内置非文本控件过滤与应用黑名单防误触，也支持 `Option + D` 全局快捷键呼出。
- **双路高效引擎**：
  - **翻译**：内置零依赖必应翻译脚本（若本机有苹果离线翻译组件自动兜底），亚秒级返回；卡片底部可一键切换 **「AI精译」**。
  - **总结 / 解释**：直接调用本机 `doubao` CLI 原生二进制流式输出，支持在设置里切换模型（豆包 2.1 Lite / 豆包 2.2 Turbo / DeepSeek / Qwen / Kimi / GLM）与思考强度，并支持**闲置自动回收 CLI 内存**。
- **完整本地历史管理**：自动记录每次翻译、总结、解释结果（`~/.config/quickbar/history.json`），支持关键词搜索、按类型筛选、查看原文与结果、一键复制、单条删除、导出 Markdown 与清空。
- **随时可找回入口**：支持顶部菜单栏快捷图标（一键打开设置/历史或暂停划词），即使关闭菜单栏图标，仍可在「访达 → 应用程序」或聚焦搜索打开 `QuickBar` 唤出设置窗口。

## 环境要求

- macOS 13.0+（Apple Silicon / Intel 均可）
- 系统自带 `swiftc`（Xcode Command Line Tools）与 `python3`
- 可选：已安装并登录 [豆包 CLI](https://www.doubao.com/)（用于驱动「总结」「解释」与「AI精译」；未安装时「翻译」功能依然开箱即用）

## 快速安装

### 方式一：下载预编译包（推荐，Apple Silicon）

前往 [Releases](https://github.com/JokesLin/quickbar/releases) 下载最新的 `QuickBar-v1.1.0-macOS-arm64.zip`，解压后将 `QuickBar.app` 拖入 `/Applications/`。

> 首次打开若 macOS 提示“无法验证开发者”（本地自签名开源构建），在终端执行一次：
> ```bash
> xattr -dr com.apple.quarantine /Applications/QuickBar.app
> ```

### 方式二：源码一键编译安装（10 秒完成）

```bash
git clone https://github.com/JokesLin/quickbar.git
cd quickbar

# 编译、本地签名并安装到 /Applications/QuickBar.app + 登录自启
bash scripts/build.sh --install-agent
```

## 首次使用（仅需授权一次）

1. 打开 `QuickBar`（点击顶部菜单栏图标或双击 `/Applications/QuickBar.app`）；
2. 点击设置窗口顶部的 **「去系统设置授权」**；
3. 在「系统设置 → 隐私与安全性 → 辅助功能」中添加并勾选 **`QuickBar`**；
4. 点击 **「刷新」** 显示「已授权 ✓」后，即可在 Zotero、Edge、Safari、Cursor、备忘录等任意应用中划词使用。

## 卸载

```bash
bash scripts/uninstall.sh
```

配置与历史记录保存在 `~/.config/quickbar/`，卸载脚本不会主动删除你的历史记录。

## 项目结构

```text
quickbar/
├── Sources/
│   ├── AppMain.swift         # 全局鼠标/快捷键监听、菜单栏入口与任务编排
│   ├── Config.swift          # 配置持久化、深浅色主题与 LaunchAgent 控制
│   ├── HistoryStore.swift    # 本地历史记录存储、检索与 Markdown 导出
│   ├── TextCapture.swift     # AX 静默取词与无损剪贴板快照兜底
│   ├── Engines.swift         # 必应翻译脚本与豆包 CLI 流式调度及内存回收
│   ├── FloatingPanel.swift   # 无焦点毛玻璃胶囊工具条与可展开结果卡片
│   └── SettingsWindow.swift  # 三标签页原生设置与历史管理窗口
├── Resources/
│   ├── Info.plist
│   ├── AppIcon.icns          # 全尺寸 macOS 原生应用图标
│   └── translator.py         # 内置零依赖必应翻译脚本
├── assets/
│   └── AppIcon.png
├── scripts/
│   ├── build.sh              # 一键编译、签名、打包与安装 LaunchAgent
│   ├── generate_icon.swift   # 矢量应用图标生成脚本
│   └── uninstall.sh          # 一键卸载脚本
├── LICENSE
└── README.md
```

## 参与贡献

欢迎提交 Issue 或 Pull Request！后续路线图方向：
- [ ] 支持直连任意 OpenAI 兼容 HTTP API（火山方舟 / DeepSeek / OpenRouter 等）
- [ ] 支持自定义快捷键组合与自定义按钮动作
- [ ] 支持 Homebrew Cask 一键安装

## 同作者原生 macOS 工具

- **[micloud-finder](https://github.com/JokesLin/micloud-finder)** — 小米云盘 macOS 原生 Finder File Provider 挂载扩展（按需下载、分段流式读取、空间管理、自动续期，零 Xcode 编译）。
- **[apple-music-folder-sync](https://github.com/JokesLin/apple-music-folder-sync)** — 本地/网盘文件夹自动同步为 macOS Apple Music 歌单并补全高清封面。

## License

[MIT](./LICENSE)
