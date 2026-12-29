# Z30 Link

[![Build Unsigned iOS IPA](https://github.com/Ybr000123/z30_link/actions/workflows/ios-ipa.yml/badge.svg)](https://github.com/Ybr000123/z30_link/actions/workflows/ios-ipa.yml)
![Platform](https://img.shields.io/badge/Platform-iOS%20%7C%20Windows-blue)
![Framework](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white)
![Protocol](https://img.shields.io/badge/Protocol-PTP%2FIP%20(TCP%2015740)-orange)

专为 **尼康 Z30 + iPhone** 打造的轻量级无线监视器与照片传输 App，基于 Flutter 与纯 Dart **PTP/IP** 协议栈实现，支持无 Mac 云端编译打包。

---

## 核心功能

### 实时监视与横屏全屏
- **高清实时取景**：连接后自动将尼康 `0xD1AC` 分辨率拉满至 XGA（`1024×680`），并将 `0xD1BC` 压缩档位调至画质与帧率兼顾的甜点值（默认 `2`，可在设置中 `0~5` 实时微调）。
- **零黑边 & 全屏横屏**：竖屏按相机 `3:2` 原比例紧凑贴合（支持切换「铺满」）；支持重力横屏自动全屏隐藏底栏，并提供 **「横屏全屏」** 按钮（即使手机开启竖屏方向锁也可强制进入沉浸式监视模式，支持一键显隐 HUD）。
- **流畅渲染管线**：实时取景画面通过独立通知通道局部重绘，避免页面与毛玻璃控件跟随逐帧刷新。

### GPU 实时监看辅助
- **峰值对焦（Focus Peaking）**：基于 Flutter Metal GPU 着色器的 3×3 Sobel 边缘检测，支持红 / 黄 / 青 / 绿 4 色与灵敏度阈值调节。
- **斑马纹（Zebra）**：动态 45° 过曝斜纹警示，支持 `70% ~ 98%` 阈值调节。
- **自适应锐化（CAS-lite）**：着色器内轻量级 4 邻域对比度自适应锐化，提升观感锐度并抑制高反差白边。
- **实时直方图**：毛玻璃悬浮窗展示 64 档 RGB + 亮度直方图。
- **拍摄辅助**：三分构图线、录像红框 Tally 警示与录制计时器。

### 双向参数控制
- 实时显示相机型号、电量、取景分辨率与帧率（FPS）。
- 动态读取并调整 **光圈、快门、ISO、曝光补偿、白平衡**。
- 支持 **触屏选点对焦**（`ChangeAfArea` + `AfDrive`）、自动对焦、拍照快门及远程录像开始/停止。

### 高速相册与传图
- **带宽自动保护**：切入相册页自动暂停实时取景，将无线带宽全部让给传图；返回监视器自动恢复取景。
- **按需筛选与分页**：支持 **全部 / JPG / RAW / 视频** 分类筛选，每次加载最新 40 项并支持继续加载更多。
- **极速 2MP 秒传**：调用尼康私有指令 `GetLargeThumb (0x90C4)` 提取相机内嵌高清预览图，**JPG 与 NEF RAW 均可约 0.3~0.5 秒/张** 直存 iPhone 系统相册「Nikon Z30」。
- **流式无损原图下载**：优先使用单次流式 `GetObject` 边收边写盘（低内存占用），不支持时自动回退分块 `GetPartialObject`，实时显示进度与传输速率（`MB/s`）。

### 原生 iOS 体验与稳定连接
- **iOS 风格界面**：圆角分组卡片、毛玻璃悬浮控件、底部 `CupertinoTabBar`，支持 **白天 / 夜晚 / 跟随系统** 三种外观模式并自动记忆设置。
- **防断连优化**：自动绑定 iPhone Wi-Fi 网卡（`en0`）避免无外网时流量被蜂窝网络劫持；固定 GUID 握手、Probe 心跳保活、单通道优先级串行指令队列、切回前台自动重连。
- **简洁主界面 & 折叠诊断**：主监视器隐藏 IP 输入框（已移入「设置」页），非 Z30 热点时给出明确提示；连接速查与协议诊断日志默认折叠收起，支持一键复制导出。

---

## 安装方式

### 方式一：下载预编译 `.ipa`（推荐，无需 Mac）
1. 打开本仓库的 [Actions 页面](https://github.com/Ybr000123/z30_link/actions)，点击最新一个带绿勾的 **`Build Unsigned iOS IPA`** 构建记录。
2. 滑动到页面底部 **Artifacts**，下载并解压 **`Z30Link-unsigned-ipa`** 得到 `Z30Link-unsigned.ipa`。
3. 使用 **Sideloadly**（Windows / macOS）、**AltStore** 或 **SideStore** 将 `.ipa` 侧载安装到 iPhone。
4. 首次打开前在 iPhone 完成两项设置：
   - **设置 → 通用 → VPN 与设备管理** → 信任你的 Apple ID；
   - **设置 → 隐私与安全性 → 开发者模式** → 开启并重启手机（iOS 16 及以上必需）。

> 提示：使用免费 Apple ID 签名安装的 App 有效期为 7 天，可使用 Sideloadly Wi-Fi 自动续签或 SideStore 定期续签。

### 方式二：自行构建
- **云端构建**：Fork 本仓库后，进入 **Actions → Build Unsigned iOS IPA → Run workflow** 即可在 GitHub macOS 环境自动产出 `.ipa`（默认使用 `macos-15-intel` 池避开 arm64 拥堵，也可手动切换 runner）。
- **本地构建**：需安装 Flutter `3.50.x` 与对应平台编译工具：
  ```bash
  flutter pub get
  flutter analyze
  flutter test
  flutter build ios --release --no-codesign
  ```

---

## 连接使用指南（Nikon Z30）

1. **开启相机热点**：Z30 按 `MENU` → **设定菜单（扳手）** → **连接至智能设备** → **Wi-Fi 连接** → **建立 Wi-Fi 连接**（请勿选择「连接至计算机」）。
2. **避免官方 App 抢占**：关闭手机中的官方 **SnapBridge**（或暂时断开相机蓝牙连接）。
3. **手机接入热点**：iPhone 打开 **设置 → 无线局域网**，连接 Z30 热点（提示“无互联网连接”属正常）。
4. **打开 Z30 Link**：点击右上角 **「连接」**。首次启动弹出本地网络权限时，请点击 **「允许」**。

> **实用建议**：
> - 将 **「建立 Wi-Fi 连接」** 添加到 Z30 的「我的菜单」第一项，日常连接更快捷。
> - 在 Z30 **自定义设定菜单 → `c3 电源关闭延迟` → `待机定时器`** 中调长待机时间（如 5 分钟或无限制），避免作为监视器使用时频繁休眠。

---

## 项目结构

```text
z30_link/
├── .github/workflows/ios-ipa.yml   # GitHub Actions 云端无签名 IPA 自动构建
├── shaders/monitor_assist.frag     # GPU 着色器（CAS-lite 锐化 / 峰值对焦 / 斑马纹）
├── lib/
│   ├── main.dart                   # 应用入口与动态主题
│   ├── models/                     # 设备、参数、媒体及持久化设置模型
│   ├── ptpip/                      # 纯 Dart PTP/IP 协议栈与 Z30 控制器
│   │   ├── ptpip_constants.dart    # 包类型、标准 PTP 与尼康扩展操作码/属性码
│   │   ├── ptpip_codec.dart        # 二进制编解码、参数格式化与 LiveView 帧提取
│   │   ├── ptpip_client.dart       # 双通道 TCP 客户端、网卡绑定、优先级队列
│   │   └── nikon_z30_controller.dart
│   └── ui/
│       ├── home_shell.dart         # iOS 底部标签栏与横屏全屏自适应壳层
│       ├── monitor_page.dart       # 竖屏/横屏全屏监视器与参数控制
│       ├── gallery_page.dart       # 分页相册、2MP 秒传与原图流式下载
│       ├── settings_page.dart      # 主题、IP、画质平衡、辅助阈值与折叠诊断日志
│       ├── ios_theme.dart          # 白天/夜晚配色与毛玻璃组件
│       └── widgets/                # 实时取景渲染画布与 RGB/亮度直方图
└── test/                           # 编解码、直方图、模拟 Z30 端到端与 UI 测试
```

---

## 已知限制与兼容性

- **硬件带宽上限**：港版/国行等地区的尼康 Z30 仅支持 **2.4GHz Wi-Fi**，原图传输物理速率通常在 `1 ~ 2 MB/s`；日常发图建议使用 **「极速秒传 2MP」**，需要精修时再下载原图。
- **已验证机型**：Nikon Z30（固件 V1.20，iOS 端实测通过）。其他支持开放 Wi-Fi PTP/IP 的尼康 Z 系列机型理论上也可兼容，如遇异常或需要适配，欢迎在 [Issues](https://github.com/Ybr000123/z30_link/issues) 中反馈，并附上「设置 → 诊断日志」中的导出记录。
