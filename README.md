# Sub-Store Native macOS (`SubStoreMac`)

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](./LICENSE)
[![Platform: macOS 15.0+](https://img.shields.io/badge/macOS-15.0%2B-000000.svg)](#环境要求)
[![Swift: 6.0 Strict](https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138.svg)](#技术栈与架构)
[![Dependencies: Zero](https://img.shields.io/badge/Dependencies-0%20Third--Party-2EA44F.svg)](#技术栈与架构)

> [!IMPORTANT]
> **非官方社区客户端声明**：本项目（`SubStoreMac`）是由社区独立开发的 **Sub-Store 非官方原生 macOS 桌面客户端**，并非 Sub-Store 官方出品，与上游项目无官方隶属或背书关系。项目采用纯 **SwiftUI / AppKit / Foundation** 实现，**零第三方运行时依赖**，遵循 **Swift 6.0 严格并发（`complete`）**，支持 **macOS 15.0+（Sequoia 及以上）**，并原生适配 **macOS 26 Tahoe** 的 Liquid Glass 视觉质感。

---

## 核心功能特性

### 1. 原生双栏桌面架构与全局快捷键
- **双栏工作台（`NavigationSplitView`）**：左侧边栏统一承载「资源管理（订阅 / 文件 / 同步产物 / 分享）」与「维护与工具（归档 / 日志 / Age 密钥 / 图标库）」共 8 个业务分区，顶部内置多后端切换胶囊，底部直达原生独立 `Settings` 窗口。
- **桌面键盘效率**：全面支持 `⌘1`–`⌘8` 快速切换分区、`⌘N` 新建资源、`⌘R` 刷新当前列表、`⌘S` 保存编辑器、`⇧⌘B` 打开后端管理与 `⌘,` 打开设置窗口。
- **多后端连接与 Magic Path**：支持完整后端 URL、路径前缀与 Sub-Store Magic Path 实时探测，所有敏感凭据加密保存在本机 macOS 钥匙串（Keychain），切换后端自动隔离全部业务缓存。

### 2. 订阅、组合与文件桌面工作台
- **14 客户端官方彩色导出**：内置 Surge、Surge Mac、Stash、mihomo / Clash Meta、Egern、Surfboard、Loon、Shadowrocket、Quantumult X、sing-box、V2Ray、通用订阅、JSON、URI 等 14 种导出目标，支持一键复制、URL Scheme 导入本机客户端与高清二维码展示。
- **节点对比洞察与 14 类可视化处理器**：支持保留/过滤节点对比、原名对照、GeoIP 详情面板与 14 类节点操作处理器可视化表单 + JSON 原文双向同步。
- **文件与 Mihomo 配置工作台**：统一管理普通文件与 Mihomo 配置模板，内置基于 AppKit `NSTextView` 的宽屏语法高亮代码编辑器（YAML / JSON / JavaScript / Plain）、代码格式化与实时预览。
- **未知字段无损保留**：订阅、组合、文件编辑器均完整保留未知扩展字段，读写往返不丢失后端新特性配置。

### 3. 分发中心（云端同步 · 公开分享 · 归档回收站）
- **云端同步产物（Artifact）**：支持标签筛选、搜索、拖拽排序、单项同步与一键全量同步（Sync All）、独立 Cron 调度表达式、从 Gist 恢复、远程直链复制与同步进度/结果横幅。
- **公开分享管理（Share）**：支持按单条订阅 / 组合订阅 / 文件分组管理，支持永不过期 / 按时长 / 按精确日期时间（含后端版本 2.22.6 兼容性检测）/ 按访问次数 4 种失效策略，提供多客户端分享导出、二维码复制与 `NSSavePanel` 导出高清 PNG、右键定位原资源；并在订阅与文件右键菜单中打通「创建公开分享」联动。
- **归档回收站（Archive）**：支持搜索、资源类型与标签筛选、语法高亮 JSON 快照预览与复制、一键恢复（自动通过 `ResourceSyncBus` 联动刷新对应业务列表）、全局 Undo Toast 撤销与彻底删除二次确认。

### 4. 运维工具箱（日志 · Age 密钥 · 在线图标库）
- **实时后端日志**：支持关键词/正则/忽略大小写检索、日志级别过滤（全部 / INFO / WARN / ERROR）、定时自动刷新、点击方括号标签快捷过滤、多选批量复制、`NSSavePanel` 导出 `.log` 文件与清空日志二次确认。
- **Age 密钥工作台**：支持通过后端一键生成 X25519 及后量子 ML-KEM-768 + X25519 密钥对、从私钥推导公钥、私钥脱敏遮罩与敏感复制安全提醒；同时作为弹层助手接入产物、分享与 Gist 同步设置。
- **在线图标仓库**：内置 18 套社区图标集并支持自定义 JSON 图标源与 GitHub Proxy 加速，支持网格搜索、一键复制图标 URL；全面打通订阅、文件、产物、分享编辑器的「从图标库选择」联动。

### 5. 原生 `Settings` 窗口（`⌘,`）与本地备份
- **5 分栏原生设置**：涵盖常规与外观（含主题配色、动态背景、深浅无闪烁切肤、应用图标切换、简中/英/俄三语即时切换与 Web 前端同步偏好）、后端管理、同步与备份、请求与缓存、关于与合规诊断。
- **云端与原生本地备份**：支持 GitHub Gist / GitLab Snippet 凭据配置（含 Base64 / 明文 / age 加密）及一键上传/下载恢复；内置基于 `NSSavePanel` / `NSOpenPanel` 的本地全量 JSON 备份导出与二次确认恢复。

---

## 隐私与安全声明

- **纯客户端直连**：所有网络请求仅直接发往用户自行配置和托管的 Sub-Store 后端实例，**没有任何中间代理服务器或中转服务**。
- **零埋点、零遥测、零第三方 SDK**：不收集用户行为、崩溃日志或设备标识，项目零第三方依赖并包含完整 `PrivacyInfo.xcprivacy` 隐私清单。
- **系统级凭据保护与脱敏**：后端地址、Magic Path、Gist Token、age 私钥等敏感凭据加密保存在本机 macOS Keychain；诊断摘要与日志导出默认严格剔除敏感路径与凭据。

---

## 安装与源码构建

### 方式一：下载 DMG 直接安装（推荐）

1. 前往本仓库 [**GitHub Releases**](https://github.com/stevensead/Sub-Store-MacOS/releases) 页面，下载对应架构的安装包（例如 Apple Silicon 设备的 `Sub-Store-1.0.0-macos-arm64.dmg`）与同名 `.sha256` 校验文件，并验证文件完整性：
   ```bash
   shasum -a 256 -c Sub-Store-1.0.0-macos-arm64.dmg.sha256
   ```
2. 双击打开 `.dmg` 镜像，将 `Sub Store.app` 拖入 `Applications`（应用程序）文件夹，再从「应用程序」中启动。
3. **首次打开未公证（ad-hoc 签名）应用的放行说明**：由于本客户端采用本地 ad-hoc 签名构建、未经过 Apple 付费开发者公证，首次打开时 macOS Gatekeeper 可能会拦截并提示无法验证开发者或文件已损坏。可任选以下方式放行：
   - **系统设置放行**：在拦截提示后打开「系统设置 → 隐私与安全性」，滑至底部安全区域点击 **「仍要打开」**；
   - **终端一键放行**：移除隔离属性后再启动应用：
     ```bash
     xattr -dr com.apple.quarantine "/Applications/Sub Store.app"
     ```

### 方式二：从源码编译运行

#### 环境要求
- **macOS 15.0+**（推荐 macOS 15 Sequoia / macOS 26 Tahoe）
- **Xcode 26+**（Swift 6.0 编译器与 macOS SDK）
- [**XcodeGen**](https://github.com/yonaskolb/XcodeGen) 2.40+

#### 生成工程并运行

```bash
git clone https://github.com/stevensead/Sub-Store-MacOS.git
cd Sub-Store-MacOS

# 1. 根据 project.yml 生成 Xcode 工程
xcodegen generate

# 2. 使用 Xcode 打开工程并运行
open SubStoreMac.xcodeproj
```

#### 命令行构建、测试与打包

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

---

## 技术栈与架构

```text
Sub-Store-MacOS/
├── project.yml                  # XcodeGen 工程描述文件（Swift 6.0 严格并发）
├── Config/                      # Shared / Debug / Release xcconfig
├── Scripts/                     # lint.sh（swift-format 严格检查）、package-dmg.sh 与 make-dmg-bg.swift（DMG 打包）
├── SubStoreMac/
│   ├── App/                     # 应用入口、菜单快捷键、双栏主窗口、独立 Settings 窗口与跨模块同步总线
│   ├── Core/
│   │   ├── DesignSystem/        # 桌面设计系统、AppKit 语法高亮编辑器、日期选择与二维码渲染
│   │   ├── Diagnostics/         # 脱敏诊断摘要生成器
│   │   ├── Navigation/          # 8 分区侧边栏与深链协调器
│   │   ├── Networking/          # URLSession API 客户端、JSONValue 与敏感信息脱敏
│   │   ├── Persistence/         # 多后端配置持久化
│   │   ├── Security/            # macOS Keychain 凭据存储
│   │   └── Transfer/            # JSON 定义导入导出分类器
│   ├── Domain/                  # 领域模型与后端 API Services
│   ├── Features/                # Connection / Subscriptions / Files / Artifacts / Shares / Archives / Logs / AgeKeys / IconLibrary / Settings
│   └── Resources/               # Assets、14 客户端图标、Info.plist、Entitlements、三语本地化与隐私清单
├── SubStoreMacTests/            # 单元测试与各阶段回归套件
├── LICENSE                      # GNU GPL v3.0 协议全文
└── NOTICE                       # 上游致谢与第三方商标归属声明
```

---

## 致谢与开源许可

本项目基于 **[GNU General Public License v3.0 (GPL-3.0)](./LICENSE)** 开源发布。完整的版权归属与第三方声明请参阅 **[NOTICE](./NOTICE)**。

### 上游项目致谢
- [**Sub-Store**](https://github.com/sub-store-org/Sub-Store)（AGPL-3.0）—— 强大的订阅管理与转换后端服务。
- [**Sub-Store-Front-End**](https://github.com/sub-store-org/Sub-Store-Front-End)（GPL-3.0）—— 官方 Web 前端，本项目复用了其中的多客户端导出目标彩色图标素材并保持 GPL-3.0 协议一致。

### 第三方商标与图标声明
本项目中涉及的 Surge、Stash、mihomo / Clash Meta、Clash、Egern、Surfboard、Loon、Shadowrocket、Quantumult X、sing-box、V2Ray 等第三方客户端名称、商标及图标版权均归其各自权利人所有，仅用于标识订阅导出格式，不代表与任何权利人存在官方合作或背书关系。
