<div align="center" style="text-align: center;">

<img src="./assets/icon.png" alt="Sub-Store for macOS" width="88">

# Sub-Store for macOS

原生 SwiftUI + AppKit 打造的 Sub-Store 桌面客户端，零第三方依赖，极简轻快，精致顺手。

[![Release v1.0.5](https://img.shields.io/badge/Release-v1.0.5-007AFF.svg)](https://github.com/stevensead/Sub-Store-MacOS/releases/tag/v1.0.5)
[![Platform: macOS 15.0+](https://img.shields.io/badge/macOS-15.0%2B-18181B.svg)](#download)
[![Swift: 6.0](https://img.shields.io/badge/Swift-6.0%20Strict-F05138.svg)](#build)
[![Dependencies: 0 Third-Party](https://img.shields.io/badge/Dependencies-0%20Third--Party-2EA44F.svg)](#build)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-2563EB.svg)](./LICENSE)

[下载安装](#download) · [界面预览](#preview) · [功能特性](#features) · [源码构建](#build) · [隐私与声明](#privacy)

<div align="center" style="text-align: center; margin: 16px 0 8px 0;">
  <img src="./assets/preview.png" alt="Sub-Store for macOS 主界面预览" width="96%">
</div>

</div>

> [!IMPORTANT]
> **非官方社区客户端声明**：本项目（`SubStoreMac`）是由社区独立开发的 **Sub-Store 非官方原生 macOS 桌面客户端**，并非 Sub-Store 官方出品，与上游项目无官方隶属或背书关系。项目采用纯 **SwiftUI / AppKit / Foundation** 实现，**零第三方运行时依赖**，遵循 **Swift 6.0 严格并发（`complete`）**，支持 **macOS 15.0+（Sequoia 及以上）**，并原生适配 **macOS 26 Tahoe** 的 Liquid Glass 视觉质感。

<div id="preview"></div>

## 界面预览

| 订阅与组合工作台 · 深色模式 | 文件管理与 Mihomo 语法高亮编辑器 |
| :---: | :---: |
| [![订阅与组合工作台](./assets/screen-subs.png)](./assets/screen-subs.png)<br><sub>双栏 8 分区导航、多后端胶囊切换、彩色流量进度条与快捷操作</sub> | [![文件与语法高亮编辑器](./assets/screen-files.png)](./assets/screen-files.png)<br><sub>普通文件与 Mihomo 模板统一管理，内置 AppKit 宽屏语法高亮与格式化</sub> |

| 分发中心 · 公开分享与云端同步 | 独立原生设置 · 15 套双色主题外观 |
| :---: | :---: |
| [![公开分享与分发中心](./assets/screen-distribution.png)](./assets/screen-distribution.png)<br><sub>多失效策略分享管理、定时同步产物、一键扫码导出与归档回收站</sub> | [![原生设置与多主题外观](./assets/screen-settings.png)](./assets/screen-settings.png)<br><sub>独立双栏设置窗口，内置 15 套双色主题、流光材质、12 款图标与云端/本地备份</sub> |

<div id="features"></div>

## 功能特性

- **原生双栏桌面架构与全局快捷键**：左侧边栏统一承载「资源管理（订阅 / 文件 / 同步产物 / 分享）」与「维护与工具（归档 / 日志 / Age 密钥 / 图标库）」共 8 个业务分区，内置多后端切换胶囊与云端同步快捷卡；全面支持 `⌘1`–`⌘8`、`⌘N`、`⌘R`、`⌘S`、`⇧⌘B` 与 `⌘,` 键盘流操作。
- **订阅、组合与 14 客户端官方彩色导出**：内置 Surge、Surge Mac、Stash、mihomo / Clash Meta、Egern、Surfboard、Loon、Shadowrocket、Quantumult X、sing-box、V2Ray、通用订阅、JSON、URI 共 14 种导出目标，支持一键复制链接、URL Scheme 导入本机客户端、高清二维码生成与 PNG 导出；支持节点对比洞察、GeoIP 详情与 14 类可视化处理器，且完整无损保留未知扩展字段。
- **文件与 Mihomo 配置工作台**：统一管理普通文件与 Mihomo 配置模板，内置基于 AppKit `NSTextView` 的宽屏语法高亮代码编辑器（YAML / JSON / Conf / JavaScript / Plain）、独立行号槽、`⌘F` 查找栏、代码格式化与实时预览。
- **分发中心（云端同步 · 公开分享 · 归档回收站）**：支持 Artifact 标签筛选、拖拽排序、独立 Cron 调度与一键全量同步；支持按永不过期 / 按时长 / 按精确日期时间 / 按访问次数管理公开分享链接；内置归档回收站、语法高亮 JSON 快照预览、一键恢复与全局 Undo 撤销。
- **运维工具箱（实时日志 · Age 密钥 · 在线图标库）**：提供关键词/正则/级别筛选与 `.log` 导出的实时后端日志；内置 X25519 及后量子 ML-KEM-768 + X25519 Age 密钥生成与推导助手；内置 18 套社区在线图标集与自定义图标源，全面打通各类编辑器选用。
- **独立原生 `Settings` 窗口与多主题定制**：提供 15 套双色主题配色、3 档画布背景（纯色 / 静谧渐变 / 缓流渐变）、4 档卡片材质、12 款应用图标与简体中文 / English 双语实时切换；支持 GitHub Gist / GitLab Snippet 加密同步（Base64 / 明文 / age）与本地全量 JSON 备份恢复。

<div id="download"></div>

## 下载与安装

### 直接下载 DMG（推荐）

前往 [**GitHub Releases**](https://github.com/stevensead/Sub-Store-MacOS/releases) 或直接下载当前正式版 `v1.0.5`：

| 平台与架构 | 安装包（DMG） | SHA-256 校验文件 | 适用设备 |
| :--- | :--- | :--- | :--- |
| **macOS · Apple Silicon (`arm64`)** | [`Sub-Store-1.0.5-macos-arm64.dmg`](https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.0.5/Sub-Store-1.0.5-macos-arm64.dmg) | [`Sub-Store-1.0.5-macos-arm64.dmg.sha256`](https://github.com/stevensead/Sub-Store-MacOS/releases/download/v1.0.5/Sub-Store-1.0.5-macos-arm64.dmg.sha256) | M1 / M2 / M3 / M4 系列 Mac（macOS 15.0+） |

> Intel Mac 用户可参考下方 [从源码构建](#build) 执行 `ARCH=x86_64 ./Scripts/package-dmg.sh` 或 `ARCH=universal ./Scripts/package-dmg.sh` 本地打包。

### 安装与首次打开放行步骤

1. **校验安装包完整性**（可选推荐）：
   ```bash
   shasum -a 256 -c Sub-Store-1.0.5-macos-arm64.dmg.sha256
   ```
2. **拖拽安装**：双击打开 `.dmg` 镜像，将 `Sub Store.app` 拖入 `Applications`（应用程序）文件夹，再从「应用程序」中启动（请勿在 DMG 内直接运行）。
3. **首次打开未公证（ad-hoc 签名）应用放行说明**：由于安装包采用本地 ad-hoc 签名构建、未经 Apple 付费开发者公证，首次打开时 macOS Gatekeeper 可能会拦截并提示无法验证开发者或文件已损坏。任选以下方式放行即可：
   - **系统设置放行**：在拦截提示后打开「系统设置 → 隐私与安全性」，滑至底部安全区域点击 **「仍要打开」**；
   - **终端一键放行**：移除隔离属性后再启动应用：
     ```bash
     xattr -dr com.apple.quarantine "/Applications/Sub Store.app"
     ```

<div id="build"></div>

## 从源码构建

### 环境要求

- **macOS 15.0+**（推荐 macOS 15 Sequoia / macOS 26 Tahoe）
- **Xcode 26+**（Swift 6.0 编译器与 macOS SDK）
- [**XcodeGen**](https://github.com/yonaskolb/XcodeGen) 2.40+

### 生成工程并运行

```bash
git clone https://github.com/stevensead/Sub-Store-MacOS.git
cd Sub-Store-MacOS

# 1. 根据 project.yml 生成 Xcode 工程
xcodegen generate

# 2. 使用 Xcode 打开工程并运行
open SubStoreMac.xcodeproj
```

### 命令行构建、测试与 DMG 打包

```bash
# 生成工程
xcodegen generate

# Debug 构建（Swift 6.0 严格并发 + 警告即错误）
xcodebuild -project SubStoreMac.xcodeproj \
  -scheme SubStoreMac \
  -configuration Debug \
  -destination 'platform=macOS' \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES \
  build

# 运行全量单元测试（严格零警告门禁）
xcodebuild -project SubStoreMac.xcodeproj \
  -scheme SubStoreMac \
  -configuration Debug \
  -destination 'platform=macOS' \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES \
  test

# Release 归档编译校验（无签名环境验证）
xcodebuild -project SubStoreMac.xcodeproj \
  -scheme SubStoreMac \
  -configuration Release \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build

# 使用 Xcode 自带 swift-format 执行严格代码格式检查
./Scripts/lint.sh

# 打包无开发者签名（ad-hoc 签名、未公证）的 Release DMG 与 SHA-256 校验文件
# 默认读取 Config/Shared.xcconfig 中的 MARKETING_VERSION，ARCH 默认 arm64（支持 arm64|x86_64|universal）
./Scripts/package-dmg.sh
# 示例：打包通用二进制（Apple Silicon + Intel）
# ARCH=universal ./Scripts/package-dmg.sh
```

### 技术栈与架构

```text
Sub-Store-MacOS/
├── project.yml                  # XcodeGen 工程描述文件（Swift 6.0 严格并发）
├── Config/                      # Shared / Debug / Release xcconfig
├── Scripts/                     # lint.sh（swift-format 严格检查）、check-localization.py（双语防漏校验）、package-dmg.sh 与 make-dmg-bg.swift（DMG 打包）
├── assets/                      # README 应用图标、Hero 总览图与界面预览图
├── SubStoreMac/
│   ├── App/                     # 应用入口、菜单快捷键、双栏主窗口、独立 Settings 窗口与跨模块同步总线
│   ├── Core/
│   │   ├── DesignSystem/        # 桌面设计系统、15 套双色主题、AppKit 语法高亮编辑器、日期选择与二维码渲染
│   │   ├── Diagnostics/         # 脱敏诊断摘要生成器
│   │   ├── Navigation/          # 8 分区侧边栏与深链协调器
│   │   ├── Networking/          # URLSession API 客户端、JSONValue 与敏感信息脱敏
│   │   ├── Persistence/         # 多后端配置持久化
│   │   ├── Security/            # macOS Keychain 凭据存储
│   │   └── Transfer/            # JSON 定义导入导出分类器
│   ├── Domain/                  # 领域模型与后端 API Services
│   ├── Features/                # Connection / Subscriptions / Files / Artifacts / Shares / Archives / Logs / AgeKeys / IconLibrary / Settings
│   └── Resources/               # Assets、14 客户端图标、Info.plist、Entitlements、中英双语本地化与隐私清单
├── SubStoreMacTests/            # 单元测试与各阶段回归套件
├── LICENSE                      # GNU GPL v3.0 协议全文
└── NOTICE                       # 上游致谢与第三方商标归属声明
```

<div id="privacy"></div>

## 隐私与安全

- **纯客户端直连**：所有网络请求仅直接发往用户自行配置和托管的 Sub-Store 后端实例，**没有任何中间代理服务器或中转服务**。
- **零埋点、零遥测、零第三方 SDK**：不收集用户行为、崩溃日志或设备标识，项目零第三方依赖并包含完整 `PrivacyInfo.xcprivacy` 隐私清单。
- **系统级凭据保护与脱敏**：后端地址、Magic Path、Gist Token、age 私钥等敏感凭据加密保存在本机 macOS Keychain；诊断摘要与日志导出默认严格剔除敏感路径与凭据。

## 致谢与开源许可

本项目基于 **[GNU General Public License v3.0 (GPL-3.0)](./LICENSE)** 开源发布。完整的版权归属与第三方声明请参阅 **[NOTICE](./NOTICE)**。

### 上游项目致谢

- [**Sub-Store**](https://github.com/sub-store-org/Sub-Store)（AGPL-3.0）—— 强大的订阅管理与转换后端服务。
- [**Sub-Store-Front-End**](https://github.com/sub-store-org/Sub-Store-Front-End)（GPL-3.0）—— 官方 Web 前端，本项目复用了其中的多客户端导出目标彩色图标素材并保持 GPL-3.0 协议一致。

### 第三方商标与图标声明

本项目中涉及的 Surge、Stash、mihomo / Clash Meta、Clash、Egern、Surfboard、Loon、Shadowrocket、Quantumult X、sing-box、V2Ray 等第三方客户端名称、商标及图标版权均归其各自权利人所有，仅用于标识订阅导出格式，不代表与任何权利人存在官方合作或背书关系。
