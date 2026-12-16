# 从源码构建

两个目录可以独立构建。无需在源码中填写任何 API 密钥。请在干净的工作副本中运行。

## macOS

在 Apple 芯片 Mac 上安装带 Swift、macOS 14 或更新 SDK、swiftc、iconutil 和 codesign 的 Apple 开发工具，并准备 Python 3。

```bash
bash macos/build.sh
open macos/专注守护.app
```

脚本生成图标，编译 Review 辅助程序，运行合成图片和模拟响应测试，然后编译并本地签名应用。自测不会截图、读取个人密钥或发送网络请求。修改签名后系统可能需要重新授权。

## Android

准备 Bash、JDK 17、OpenSSL、Android SDK Platform 34 或更新版本和 Build Tools 34.0.0。将 ANDROID_HOME 指向 SDK 目录，脚本也支持 Homebrew 默认路径。

```bash
bash android/build.sh
```

产物为 `android/vision.apk`。脚本用 aapt、javac、d8、zipalign 和 apksigner 完成构建和签名验证。第一次运行在 android/signing 中生成本机签名密钥和随机口令，也可设置 SIGNING_DIR 指向仓库之外的私有目录。请妥善保管签名材料，切勿提交。自行签名的包不能直接覆盖其他签名的同名应用。

## 发布前检查

- 检查没有预填密钥，首次启动时自动审核处于关闭状态。
- 使用纯色测试图验证配置，检查锁屏、解锁、暂停和网络失败时的状态。
- 保持默认提醒，勿用真实敏感内容测试。检查安装包签名和 SHA-256，排除本机配置、日志和签名材料。
