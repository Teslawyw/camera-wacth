# Camera Wacth iOS · 0.0.0 配套端

这是立项纲领中的 iOS 配套端骨架，不是 macOS 0.0.0 的替代品。macOS 是首要目标且可在当前机器上构建；当前机器没有安装 Xcode / iOS SDK，因此 iOS 目标**尚未在本机编译或签名**，这里交付的是可直接在 Xcode 15+ 打开的 SwiftUI 工程描述与源码。

## 设计参考

- Sidus Audio 时间码管理的视觉语言：深灰画布、琥珀色主操作、圆形主时间码盘、机位卡片内的等宽时间码。
- 与 macOS 共用 `CameraWacthCore` 的 `Project` / `CameraSnapshot` / `WatchRule` / `WatchReport` 数据模型与本地报告生成器。

## 构建（需要 Xcode 15+）

```bash
brew install xcodegen
cd CameraWacthIOS
xcodegen generate
open CameraWacthIOS.xcodeproj
```

选择 iOS 17+ 模拟器或真机运行。macOS 平台目标仍然用仓库根目录的 `scripts/build_app.sh` 构建。

## 0.0.0 范围

- 总览：项目主时间码环、四个机位实时卡片、时间码颜色 / 多机位对比标记、存储卡余量。
- 机位与规则：查看机位、开关本地规则（共享规则模型）。
- 汇报：读取 / 生成使用 `ReportComposer` 的本地确定性巡检简报。

## 明确未包含（下一迭代）

- Mac ↔ iOS 实时同步 / 配对、推送。
- iOS 端调用 DeepSeek API（Key 不能硬编码进 App；应由用户钥匙串保存并显式配置）。
- iOS 端 QTAKE 抓帧、OBS 连接与阅流云端连接。
- App Store 签名、截图资源、TestFlight 打包、隐私清单与本地化完整文案。

这些限制在 App 内「iOS 0.0.0 配套说明」也有提示，不伪装成已经可用。
