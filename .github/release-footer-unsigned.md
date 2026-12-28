---

### Install / 安装

1. 下载下方 **FoldShelf-VERSION.dmg**，打开后将 **FoldShelf** 拖入 **Applications（应用程序）**。
2. 首次打开提示（因使用 Ad-hoc 签名未经过 Apple 公证，仅需一次）：
   - **macOS 15 及以上**：点击「完成」，前往 **系统设置 → 隐私与安全性**，滑到底部点击 **仍要打开**。
   - **终端一键放行**：`xattr -dr com.apple.quarantine /Applications/FoldShelf.app`
3. 后续更新无需重新手动下载：点击菜单栏 **FoldShelf 图标 → 检查更新…**（或等待后台自动检测），通过 Sparkle EdDSA 验签一键完成软件内更新。

Requires macOS 14 Sonoma or later (Apple silicon & Intel). See [README](https://github.com/JQBuilds/FoldShelf#readme).
