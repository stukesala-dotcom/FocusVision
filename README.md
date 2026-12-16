<p align="center"><img src="docs/icon.png" width="92" alt="专注守护图标"></p>

# 专注守护 · FocusVision

一款给自己使用的 macOS 和 Android 屏幕提醒工具。开启后，每隔约 2 分钟检查一次当前主屏幕，帮助你及时离开可能含有成人内容的页面。两端独立运行，无需配对。

**使用前请了解**　截图会发送到你选择的云端服务，可能包含消息、身份信息或工作资料。默认关闭送审。请只在自己的设备上使用，并确保有权提交屏幕中的内容。查看敏感信息前请暂停。

**首次使用**　连接服务 → 确认画面授权 → 开始守护。支持默认 OpenAI 审核接口，也可以在高级设置中选择[兼容的视觉对话 API](docs/API.md)。自定义模型仅提醒。

## 下载 2.1 试用版

| 平台 | 下载安装包 | OpenAI 模式下的可选操作 |
| --- | --- | --- |
| Apple 芯片 Mac，macOS 14+ | [Mac ZIP](https://github.com/stukesala-dotcom/FocusVision/releases/download/v2.1.0/FocusVision-Mac-2.1.zip) | 请求正常关机 |
| Android 14+ | [Android APK](https://github.com/stukesala-dotcom/FocusVision/releases/download/v2.1.0/FocusVision-Android-2.1.apk) | 锁屏 |

[全部发行文件与 SHA-256 校验值](https://github.com/stukesala-dotcom/FocusVision/releases/tag/v2.1.0) · [使用说明](docs/USAGE.txt) · [隐私与数据流](PRIVACY.md) · [构建指南](BUILD.md)

Mac 应用使用本地签名，尚未经过 Apple 公证。安卓安装包为自行签名的 APK。部分系统会阻止安装或限制权限，请保留系统安全保护。

## 第一次使用

1. **配置密钥。** 在应用内输入所选服务的专用 API 密钥。建议为审核接口单独配置受限密钥。验证只发送一张纯色测试图。可用性和额度取决于个人账户。
2. **确认授权。** Mac 上勾选同意、开始守护，并按系统提示授予屏幕录制权限。Android 上点击「开始守护」，确认后在系统无障碍设置中启用「亮屏全屏审核 · 专注守护」。
3. **查看状态。** 面板显示上次成功时间、成功次数和下次审核倒计时。锁屏或息屏时暂停，解锁后按原间隔继续。Mac 退出并重开应用后需重新开始。
4. **暂停或退出。** Mac 可从菜单栏暂停或退出，关掉窗口后服务可能仍在运行。Android 可在首页暂停或到无障碍设置中关闭该服务。

## 如何判断

截图长边缩小到不超过 512 像素，通过 HTTPS 发送到你选择的接口。默认 OpenAI 模式下，首次判定为成人内容且分数至少为 0.90 时，再次审核同一帧。两次均满足条件才触发双重命中操作。默认只提醒。

同一画面的两次判断可能同时出错。抽帧之间的内容、受保护的窗口和网络中断都可能导致漏检。关机可能丢失未保存的工作，建议先试用默认提醒。独立版没有远程控制、定时开机或强制冷却功能。

## 项目结构

- [macos](macos) 包含 SwiftUI 界面、ScreenCaptureKit 截图和钥匙串辅助程序。
- [android](android) 包含原生 Java 界面、无障碍截图服务和 Android Keystore 密钥存储。

反馈问题时请写明系统版本、应用版本和复现步骤。请勿在公开 Issue 中上传真实屏幕内容、密钥或账户信息。
