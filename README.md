# Z30 Link — 尼康 Z30 无线监视器 & 传图 App（零基础版）

专为 **尼康 Z30 + iPhone** 打造的轻量无线监视器与照片传输软件（基于 Flutter + 纯 Dart PTP/IP 协议栈）。

### 已包含功能（v0.1）
- **监视器页**：一键连接 `192.168.1.1:15740`（自动绑定 iPhone Wi-Fi 网卡防蜂窝劫持）、实时取景画面（自动兼容 Z30 1024B 帧头）、三分构图线、触屏选点对焦、拍照快门、录像开关（含红框 Tally 警示与计时）、光圈 / 快门 / ISO / 曝光补偿 / 白平衡读写调节、电量显示。
- **相册传图页**：进入相册自动暂停实时取景（释放 2.4GHz 带宽）、按 JPG / RAW / 视频筛选、串行拉缩略图、512KB 分块流式下载（NEF RAW 不爆内存）、一键保存到系统相册「Nikon Z30」或分享存至「文件」/ Lightroom。
- **诊断日志页**：内置 Z30 连接 4 步速查卡 + 实时协议收发日志 + 一键复制全部日志（实测遇到问题直接粘贴发给 AI 秒修）。

---

## 没有 Mac 电脑？3 步装到你的 iPhone 上

### 第 1 步：上传到免费的 GitHub，云端 Mac 自动打包 `.ipa`
1. 打开 [github.com](https://github.com) 注册并登录一个免费账号。
2. 点右上角 **`+` → `New repository`**，仓库名填 `z30_link`，选 **Public**（公开仓库免费不限云端 Mac 分钟数），点 `Create repository`。
3. 回到本机，在这个项目文件夹里打开终端（或让 AI 帮你），把代码推上去：
   ```bash
   git remote add origin https://github.com/你的用户名/z30_link.git
   git branch -M main
   git push -u origin main
   ```
4. 推完后打开你仓库网页的 **`Actions`** 标签页，会看到 **`Build Unsigned iOS IPA`** 正在运行（约 5~8 分钟）。
5. 出现绿勾后，点进去，在页面最底部 **`Artifacts`** 里点击 **`Z30Link-unsigned-ipa`** 下载并解压，就会得到 **`Z30Link-unsigned.ipa`**！

### 第 2 步：在 Windows 上用 Sideloadly 把 `.ipa` 装进 iPhone
1. 下载安装免费工具 [Sideloadly](https://sideloadly.io/)（Windows 64 位版），以及微软官网的 iTunes（非商店版更好，或者官方推荐的 Apple Mobile Device 驱动）。
2. 用数据线把 iPhone 插到 Windows 电脑，手机上点「信任此电脑」。
3. 打开 Sideloadly，把 **`Z30Link-unsigned.ipa`** 拖进去，填你的免费 Apple ID，点 **`Start`**。
4. 装好后，在 iPhone 上打开 **设置 → 通用 → VPN 与设备管理**，点你的 Apple ID **信任** 即可打开 `Z30 Link`。
   > 提示：免费 Apple ID 安装的应用有效期为 7 天，到期重新点一下 Start 续签即可（或者以后装 SideStore 在手机上一键续签）。

### 第 3 步：连接你的尼康 Z30 首测
1. Z30 按 **MENU → 设定菜单（扳手）→ 连接至智能设备 → Wi-Fi 连接 → 建立 Wi-Fi 连接**（先别走“连接至计算机”）。
2. 确保手机里的官方 **SnapBridge** 已关闭或断开蓝牙（防止抢连接）。
3. iPhone 打开 **设置 → 无线局域网**，连上 Z30 的热点（提示无互联网属正常）。
4. 打开 **`Z30 Link`**，点击右上角 **「连接」**。首次运行会弹出“允许查找并连接本地网络上的设备”，**务必点「允许」**！
5. 如果连接成功但有任何小问题，或者连不上，直接切到右下角 **「诊断日志」→ 点「一键复制」**，粘贴发回即可定位修复。
