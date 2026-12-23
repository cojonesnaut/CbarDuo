# CbarDuo

[English](README.md) | [Français](README.fr.md) | [简体中文](README.zh-CN.md) | [Русский](README.ru.md) | [Українська](README.uk.md) | [ไทย](README.th.md)

把 iPhone Duo 风格的三合一状态指示器带到 Mac 菜单栏。

一个图标同时显示：

- 电池
- 网络
- 音量

[**下载 CbarDuo 1.4.10**](https://github.com/cojonesnaut/CbarDuo/releases/download/v1.4.10/CbarDuo-1.4.10.dmg) · [查看所有版本](https://github.com/cojonesnaut/CbarDuo/releases) · [English](README.md)

CbarDuo 1.5.0（Build 20）· macOS 15 Sequoia 或更高版本 · 仅支持 Apple Silicon

> **注意：** CbarDuo 是 Mikeli7666 开发的 [DuoBar](https://github.com/Mikeli7666/DuoBar) 的分支。

<p align="center">
  <a href="https://ko-fi.com/duobar"><img src="https://img.shields.io/badge/Ko--fi-F16061?style=for-the-badge&logo=ko-fi&logoColor=white" alt="在 Ko-fi 上支持 DuoBar"></a>
</p>

<p align="center">
  <img src="marketing/1.4.3/readme/cbarduo-1.4.3-menubar.png" alt="CbarDuo 菜单栏" width="108">

</p>

## 📥 下载与安装教程

### 第一步：下载 CbarDuo

点击页面上方的“下载 CbarDuo 1.4.10”。浏览器会下载：

`CbarDuo-1.4.10.dmg`

普通用户只需要这个 DMG 文件。不要下载：

- Source code (zip)
- Source code (tar.gz)

这两个文件是给开发者查看源代码用的，不是普通用户的安装包。

如果你是从 GitHub Releases 页面开始：

1. 找到最新版本 **CbarDuo 1.4.10**。
2. 找到页面下方的 **Assets** 文件列表。
3. 点击 **CbarDuo-1.4.10.dmg**。

### 第二步：安装

1. 双击 `CbarDuo-1.4.10.dmg`。
2. Finder 会打开一个磁盘映像窗口。
3. 将 `CbarDuo.app` 拖到 **Applications / 应用程序** 文件夹；窗口中提供了应用程序文件夹入口。
4. 等待复制完成。
5. 打开“应用程序”文件夹。
6. 双击 CbarDuo。

### 第三步：第一次打开

CbarDuo 1.5.0 使用临时（ad-hoc）签名，未经 Apple 公证。第一次打开时 macOS 会提示无法验证该 App：请打开 **系统设置 → 隐私与安全性**，点击 CbarDuo 旁边的 **仍要打开**，然后确认。只需操作一次。

也可以跳过这一步：将 CbarDuo 拷贝到“应用程序”后，在终端中运行以下命令，然后正常打开 CbarDuo：

```bash
xattr -dr com.apple.quarantine /Applications/CbarDuo.app
```

该命令只移除 CbarDuo 的下载标记。不需要 `sudo`，也不需要关闭 Gatekeeper 或 SIP。

CbarDuo 是菜单栏应用，默认不会出现在 Dock 中（可在设置中开启可选的 Dock 图标，点击打开设置）。打开后，请查看屏幕最上方的 macOS 菜单栏，CbarDuo 图标会在那里出现。

## 为什么会请求“位置”权限？

macOS 可能要求应用获得“位置”权限，才能读取当前连接的 Wi-Fi 网络名称（SSID）。CbarDuo 只通过系统公开 API 使用这项权限来获取 Wi-Fi 名称。

如果拒绝权限：

- CbarDuo 仍然可以使用
- 电池功能不受影响
- 音量功能不受影响
- 基本网络状态仍然可以显示
- Wi-Fi 名称可能显示为“网络名称不可用”

## 🖱 怎么使用

CbarDuo 常驻在菜单栏。图标中的三个部分分别表示：

- **外圈** → 电池 / Adaptive Ring
- **中间** → Wi-Fi、Ethernet 或其他网络状态
- **下方四个点** → 音量

点击 CbarDuo 图标即可打开弹出面板。面板包含：

- 网络
- 音量
- 电池
- 音频输出
- 设置
- 退出

点击「网络」会打开 Wi-Fi 或网络设置，行内开关只负责打开或关闭 Wi-Fi。点击「电池」会打开电池设置。

设置中还可以选择开启 **Open on Hover（悬停打开）**。

<p align="center">
  <img src="marketing/1.4.3/readme/cbarduo-1.4.3-popover-network.png" alt="CbarDuo 1.4.3 弹出面板，网络标签页" width="360">
  <img src="marketing/1.4.3/readme/cbarduo-1.4.3-popover-system.png" alt="CbarDuo 1.4.3 弹出面板，系统标签页" width="360">
</p>

## 功能

- Battery Ring：显示电池电量、充电状态、动态充电闪电和可选的电池颜色编码
- 电池详情：弹出面板中显示充电、暂停充电（Charging On Hold）或使用电源适配器的状态，以及充满或可用的剩余时间
- Adaptive Ring：在没有明显性能活动时保持 Neutral，并在需要时自动显示 CPU、内存或温度压力
- 圆润的 Wi-Fi 指示器和精致的 Duo 视觉风格
- 显示当前 Wi-Fi 网络名称（SSID）
- 网络标签页实时显示下载和上传速度、正在使用网络的 App，以及 CbarDuo 启动以来的流量
- **启用 DPI**：无需 VPN 即可打开被你的网络屏蔽的网站，可始终开启，或按 App、Wi-Fi 网络、时间段自动开启（在“设置 → 网络”中配置）
- 选择 DNS 服务器：自动、Cloudflare、Google 或 Quad9
- 在弹出面板中或用自定义快捷键将麦克风静音；静音时圆点变为红色
- **继续使用此麦克风**：连接蓝牙耳机时继续使用当前麦克风，让耳机以完整音质播放
- 直接在 CbarDuo 中打开或关闭 Wi-Fi
- Wi-Fi、Ethernet 和离线网络状态
- 音量状态、音量滑块、静音控制和切换输出设备（取决于音频设备是否支持）
- 在弹出菜单中选择 Audio Output
- AirPods / 耳机连接时的临时状态展示
- Open on Hover（悬停打开）
- 桌面小组件：与菜单栏相同的三合一图标，可自由拖动，三种尺寸（在设置中开启）
- 可调节菜单栏图标大小
- 改进的 Battery Ring、音量指示点和充电展示
- Liquid Glass 弹出面板（macOS 26 及以后）
- 可选的 Dock 图标（默认关闭；在设置中开启，点击打开设置）
- English、法语、俄语、乌克兰语、简体中文、繁體中文、泰语、土耳其语

## 系统要求

- macOS 15 Sequoia 或更高版本
- 仅支持 Apple Silicon（M 系列芯片）

使用 Xcode 27 和 macOS 27 SDK 完成构建及兼容性/可靠性工作，最低支持 macOS 15；这不代表已完成 macOS 27 实机验证。

## 安全与隐私

CbarDuo 1.5.0 使用临时（ad-hoc）签名，未经 Apple 公证。CbarDuo 不通过 Mac App Store 分发。

系统状态在本机处理：

- 无分析或追踪
- 无后端遥测
- 不上传系统状态
- CbarDuo 会连接 GitHub 检查更新，可在设置中关闭自动检查
- **启用 DPI** 用于打开被你的网络屏蔽的网站，默认关闭。开启后，或当你点击 **测试网站** 时，CbarDuo 会向 Cloudflare（Cloudflare 无响应时向 Google）查询你列表中网站的地址。只有这些网站会在你的 Mac 上经过 CbarDuo，加密连接始终保持加密
- 无其他网络请求

CbarDuo 是独立项目，与 Apple Inc. 没有隶属、赞助或认可关系。

## 🐛 遇到问题？

请前往 [GitHub Issues](https://github.com/cojonesnaut/CbarDuo/issues) 报告问题。

如果你不熟悉技术，也只需要提供：

- Mac 型号
- macOS 版本
- CbarDuo 版本
- 问题描述
- 如果方便，附上一张截图

不需要提供技术日志。

## 下载完整性

官方 CbarDuo 1.4.10 DMG 的 SHA-256：

`386dda8eb01360762451c98975457ccd0e5758221ea17be2780d6d90c8d25e91`

普通用户不需要验证这一项。它主要用于希望确认下载文件完整性的用户。

## 开源许可

CbarDuo 使用 [MIT License](LICENSE) 开源。
