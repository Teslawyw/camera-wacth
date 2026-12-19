# Changelog

## 0.0.0 — 2026-12-19 — 正式立项

### Added

- 原生 macOS 0.0.0 App「Camera Wacth」：8 个页面 + 自绘深色玻璃界面。
- QTAKE Monitor Watch 1209 的原生 Swift 解析链路：ScreenCaptureKit、Vision OCR、ink 采样、几何无关行解析、FPS 关联、格式 crop、时间码多数派。
- 本地规则引擎与 8 条默认规则（可启停 / 改阈值 / 范围 / 冷却 / 增删自定义）；两次一致确认；持久化基线。
- DeepSeek 检测后汇报：低 / 中 / 高三档、JSON 响应、错误兜底、本地确定性简报、钥匙串 Key。
- 项目创立、机位 A–H 手动增删改、主时间码机位。
- 汇报列表 / 详情、证据截图、Markdown 导出、重新生成。
- 阅流本地观察时间线与自包含交接包（manifest / handoff / Markdown / 证据图）。
- OBS WebSocket v5 只读状态连接（Hello / Identify / GetVersion / GetRecordStatus / GetStreamStatus）。
- iOS 0.0.0 配套端源码（共享 CameraWacthCore，Sidus Audio 风格，未用 iOS SDK 编译）。
- 46 个 Swift Testing 测试；构建脚本（.app / ZIP / DMG / SHA256）；图标生成脚本；QA 环境钩子。
- 产品纲领、架构、路线图、测试记录、README 与界面截图。

### Known boundaries

- 无真实 DeepSeek Key 实测；无正在运行的 QTAKE 实时窗口实测；无真实 OBS 实测。
- iOS 目标尚未在 Xcode / iOS SDK 上编译；阅流云端 API 未接；硬件支持后续；ad-hoc 签名未公证。
