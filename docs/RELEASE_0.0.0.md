# Camera Wacth 0.0.0 — 正式立项

首个可运行、可回溯的开源版本。macOS 为首要目标，iOS 为配套端；从 QTAKE Monitor Watch 1209 迭代，版本从 0.0.0 开始。

## 主要交付

- 原生 macOS App（SwiftUI / ScreenCaptureKit / Vision，arm64，ad-hoc 签名）。
- QTAKE 1209 的原生 Swift 解析：2×2 / 竖排单列、ink 颜色采样、时间码多数派、FPS / 格式识别。
- 本地可编辑规则引擎：存储卡时长递减、低卡余量、LTC 双验证、多机位偏差、帧率、格式、离线、新机位；两次一致确认。
- 项目创立、机位 A–H 手动增删改、统计与状态总览、本机遥测。
- DeepSeek 检测后汇报，高 / 中 / 低精度；无 Key 或失败时明确保留本地确定性简报；Key 存登录钥匙串。
- 本地证据截图、Markdown 导出、阅流交接包（manifest / handoff / report / evidence）。
- OBS WebSocket v5 只读连接与录制 / 直播状态读取（mock 全握手测试）。
- iOS 0.0.0 配套端 SwiftUI 源码与共享 Core；共用模型，Sidus Audio 风格。
- **46 tests / 7 suites 全绿**；8 个 macOS 页面真实窗口截图；文档、架构、路线图、测试记录。

## 安装

下载 `CameraWacth-0.0.0.dmg`，把 **Camera Wacth.app** 拖到 Applications。首次若被 Gatekeeper 阻止，请右键 App → 打开；详情与完整使用说明见仓库 [README](https://github.com/Teslawyw/camera-wacth#readme)。

这是 0.0.0 内部开发版，ad-hoc 签名、未公证、仅 arm64。

## 校验

见 `SHA256SUMS.txt`：

- `CameraWacth-0.0.0.dmg`
- `CameraWacth-0.0.0.zip`

## 许可

Camera Wacth 原创代码、文档与产物采用 MIT License。取自 QTAKE Monitor Watch 1209 的参考基线按原样保留，见 [NOTICE.md](https://github.com/Teslawyw/camera-wacth/blob/main/NOTICE.md)。

## 已知边界

- 未实测真实 DeepSeek Key 出网响应、运行中的 QTAKE 实时窗口、真实 OBS 服务器。
- iOS 端未在本机用 iOS SDK 构建（本机无 Xcode / iOS SDK）。
- 阅流的公开 API 凭据未提供，0.0.0 只生成可审阅的本地交接包，不伪造云端回执。
- 硬件支持按纲领排后；macOS App 为 ad-hoc 签名，未公证。

完整纲领：[PROJECT_CHARTER.md](https://github.com/Teslawyw/camera-wacth/blob/main/docs/PROJECT_CHARTER.md) · 测试记录：[TESTING.md](https://github.com/Teslawyw/camera-wacth/blob/main/docs/TESTING.md)
