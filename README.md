# Camera Wacth `0.0.0`

**本地优先的片场监看与检测汇报 App。** macOS 是首要目标，iOS 是配套端；从工作区的 **QTAKE Monitor Watch 1209** 迭代而来，UI 参考 Stats / State 的状态监看与 Sidus Audio 的时间码管理。

GitHub 仓库：<https://github.com/Teslawyw/camera-wacth> · 开源许可：[MIT](LICENSE) · 版本回溯：`v0.0.0`

![Camera Wacth 总览](docs/screenshots/dashboard.jpg)

> 正式立项 · 首版内部开发版 · 版本从 0.0.0 开始  
> 正式名称统一写作 **Camera Wacth**（保留此拼写）。完整纲领见 [docs/PROJECT_CHARTER.md](docs/PROJECT_CHARTER.md)。

## 0.0.0 交付内容

| 纲领 | 0.0.0 状态 |
|---|---|
| 独立 macOS App | **已交付**：原生 SwiftUI + ScreenCaptureKit + Vision，`.app` / `.dmg` / `.zip` 可运行，arm64，ad-hoc 签名 |
| 独立 iOS App | **0.0.0 配套端源码骨架**：与 macOS 共用 `CameraWacthCore` 模型，使用 Sidus Audio 风格的 iOS 视图；本机缺少 Xcode / iOS SDK，未做 iOS SDK 构建，见 [CameraWacthIOS/README.md](CameraWacthIOS/README.md) |
| 本地规则，可增删改 | **已实现**：8 条默认规则可启停、改阈值 / 级别 / 适用机位 / 冷却；可添加、删除自定义规则 |
| 手动增加 / 减少摄影机 | **已实现**：A–H 通道可手动增删改；QTAKE 未知通道可自动收录；移除的通道被忽略，重新添加即可恢复 |
| 存储卡时长 | **已实现**：按每档递减汇报、低余量告警、冷却、换卷 / 回卡时静默重建基线 |
| 拍摄格式 / 帧率变动 | **已实现**：格式签名、帧率容差均可配置 |
| 时间码颜色 + 多机位交叉对比 | **已实现**：移植 1209 的双验证（橙黄色像素证据 + 严格多数派时间码），另有多机位偏差规则 |
| 每次检测汇报调用 DeepSeek API | **已实现请求与状态链路**：低 / 中 / 高三档；没有 Key 或调用失败时保留并明确标注“本地确定性简报” |
| 项目创立 | **已实现**：项目独立保存机位、规则、基线、事件与汇报 |
| 阅流 | **本地交接包已实现**：`manifest.json` + `handoff.json` + `report.md` + 本机证据图；未 pretend 云端已写入 |
| 监听 OBS | **OBS WebSocket v5 只读状态连接**：连接握手、版本、录制 / 直播状态读取；不控制 OBS |
| 硬件支持 | **明确排后**：不阻塞 0.0.0，路线图见 [docs/ROADMAP.md](docs/ROADMAP.md) |

## 立即体验（macOS 14+）

构建产物在 [dist](dist)：

- `CameraWacth-0.0.0.dmg` — 挂载后把 **Camera Wacth.app** 拖到 Applications
- `CameraWacth-0.0.0.zip` — 解压后得到 App
- `SHA256SUMS.txt`

这是 0.0.0 内部开发版，**ad-hoc 签名、未公证**。第一次打开若 Gatekeeper 阻止：

1. 在 Finder 中右键 **Camera Wacth.app → 打开 → 确认打开**；或
2. 终端执行 `xattr -dr com.apple.quarantine "/Applications/Camera Wacth.app"`。

### 用模拟机位走通一次闭环

1. 首次打开会载入「示例项目 · 片场 A」。
2. 右上角把监听源切到 **模拟机位**，点 **开始监听**。第一轮只建立静默基线。
3. 点 **注入变化 → 存储卡递减 10 分钟**。因为默认要求“连续 2 次一致确认”，约 1 秒后 A 机会显示 `0:30`。
4. 自动生成一份汇报（未配置 Key 时是本地确定性简报），左侧「汇报」出现未读标记。
5. 在「集成 → DeepSeek」保存 API Key、`测试连接`，再到「汇报 → 重新生成」即可看到 DeepSeek 结果。Key 只写入登录钥匙串。

### 用真实 QTAKE 窗口

1. 从 QTAKE Monitor 的实时画面开始（保持 **窗口模式**，不要用原生全屏；Quad 可以是 2×2 或竖排单列）。
2. 在「集成」里授予 **屏幕录制** 权限，并按系统提示重新打开 App。
3. 新建项目 → 在「机位」中确认 A–D → 「规则」确认启用项 → 右上角「开始监听」。
4. 捕获每 5 秒一轮；显示在 `抓取：ScreenCaptureKit · 识别：Vision` 一行。宽 / 窄窗口均使用同一套几何无关行解析。

> 本机本次 QA 时 QTAKE 没有在跑实时流，所以真实窗口捕获没有现场实测；解析器用与 1209 同结构的 OCR 观察值做了 2×2 / 单列 / 窄窗恢复等测试。详见 [docs/TESTING.md](docs/TESTING.md)。

## 界面预览

| 汇报 | 监听规则 |
|---|---|
| ![汇报](docs/screenshots/reports.jpg) | ![规则](docs/screenshots/rules.jpg) |

| 阅流交接 | 集成 |
|---|---|
| ![阅流](docs/screenshots/yueliu.jpg) | ![集成](docs/screenshots/integrations.jpg) |

更多：[机位](docs/screenshots/cameras.jpg) · [项目](docs/screenshots/projects.jpg) · [设置 / 立项纲领](docs/screenshots/settings.jpg) · [运行中的总览](docs/screenshots/dashboard-running.jpg)

## 关键设计

- **本地先判定**：抓帧、OCR、基线、规则全部在 Mac 上；模型只在一次确认的规则命中后收到结构化摘要。
- **两次一致确认**：第一份有效读数是静默基线；改变基线的新读数必须连续匹配 `confirmations` 次才会提交给规则引擎。确认失败 / 抓帧失败会抛弃候选，不推进基线。
- **双验证 LTC**：从像素采样时间码标签 / 数字的橙黄色，同时要求该机位在至少 3 台可读机位中偏离严格多数派超过 2 秒；两项同时成立才认定“LTC 信号丢失”。
- **可编辑本地规则**：卡时递减、低卡余量、LTC 双验证、多机位偏差、帧率、格式、离线、新机位。每一条都有适用范围、级别、阈值与冷却（适用项）。
- **秘密不进 state.json**：DeepSeek API Key 与 OBS 密码分别存到 macOS 登录钥匙串；状态文件、Markdown 与阅流交接包不包含密钥。窗口截图在本地 Evidence 中，**不会发给 DeepSeek**。
- **不伪造集成**：OBS 只做只读申请；阅流在未取得公开 API 授权前只生成可复核的本地交接包；无 Key 时报告明确写“本地确定性简报”。
- **iOS 共享模型**：`CameraWacthIOS` 直接依赖仓库根目录的 Swift 包 `CameraWacthCore` 产品，不复制规则 / 报告实现。

更详细的数据流、规则语义与状态机见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 源码与构建

要求：macOS 14+、Swift 6.3 工具链（本机为 Command Line Tools，无完整 Xcode 也能构建 macOS App）。

```bash
# 运行 46 个测试（Command Line Tools 下脚本会自动补 Swift Testing 的框架 / 运行时路径）
bash scripts/run_tests.sh

# 重新生成 .app + .zip + .dmg 并输出 SHA256
bash scripts/build_app.sh release

# 重新生成图标
/path/to/python-with-pillow scripts/make_icon.py
```

当前构建为 **arm64**（本机 Apple Silicon）。Intel Mac 需要在本机 `swift build -c release` 后按 [scripts/build_app.sh](scripts/build_app.sh) 重新组装 App bundle。

```text
Sources/
  CameraWacthCore/    纯 Swift 领域模型、规则引擎、QTAKE 解析、DeepSeek / OBS 客户端、报告与持久化
  CameraWacth/        macOS SwiftUI 界面 + ScreenCaptureKit / Vision 服务 + AppModel / MonitorEngine
Tests/
  CameraWacthCoreTests/  解析、规则、DeepSeek、OBS 认证、持久化、报告、阅流导出
  CameraWacthAppTests/   AppModel 端到端集成（确认、报告、CRUD、模拟变化、DeepSeek 失败兜底）
CameraWacthIOS/       iOS 0.0.0 配套端源码 + XcodeGen project.yml
qtake-monitor-watch/  工作区安装的 QTAKE Monitor Watch 1209 基线（只读参考，未改动其逻辑）
docs/                 纲领、路线图、架构、测试记录与界面截图
Supporting/           Info.plist
Resources/            AppIcon.icns / AppIcon-1024.png
scripts/              测试、构建、图标与 QA 辅助
dist/                 0.0.0 的 DMG / ZIP / SHA256
```

## 已知边界与未完成项

- **没有 DeepSeek API Key**：0.0.0 实现了完整请求格式、三档精度、结构化 JSON 解析与失败兜底，并用 HTTP 桩测试了成功、401、格式异常、缺失 Key；没有用真实 Key 实测出网响应。
- **没有正在运行的 QTAKE 实时画面**：ScreenCaptureKit / Vision 服务已接入 App 并审过编译与窗口抓帧权限流程；解析与状态机用合成观察值测试。首次真实窗口使用后建议核对 OCR 容错（0.0.1 计划继续做窄窗缺行救援）。
- **OBS 未连接真实服务器**：已实现 obs-websocket v5 的 Hello → Identify → Identified → GetVersion / GetRecordStatus / GetStreamStatus 与认证向量测试；真实 OBS 进程未在本次 QA 中运行。
- **iOS 未用 iOS SDK 编译**：本机没有 Xcode / iOS SDK；源码已用 macOS SDK 做 Swift 类型检查并用共享 Core 做模型一致性校验，但未制作 IPA / TestFlight 包。
- **阅流未接云端 API**：没有公开 API 凭据；0.0.0 只做本地交接包。
- **硬件支持**：按纲领“不急”排后。
- **签名 / 公证**：ad-hoc 本地签名，不是 Developer ID / Notarized 分发版。

这些边界在 App 的「集成」「设置」中都有对应提示，避免误以为已连接。测试证据与复现步骤见 [docs/TESTING.md](docs/TESTING.md)。

## 纲领与迭代纪律

**Camera Wacth 的四个目标**（常驻在 App「设置 → 立项目标」与 [docs/PROJECT_CHARTER.md](docs/PROJECT_CHARTER.md)）：

1. 做成独立 App：macOS 首要，iOS 配套；UI 分别参考状态监看与时间码管理。
2. 监听规则本地运行、可增删改：机位可手动增删；看存储卡时长、格式、帧率、时间码颜色与多机位交叉对比。
3. 每次检测汇报调用 DeepSeek API；汇报精细度分高 / 中 / 低。
4. 支持项目创立、阅流、监听 OBS；硬件支持后续再做。

**新迭代若超出这四条纲领，必须先向用户汇报并请求批准，不允许悄然扩张或遗忘。** 版本从 `0.0.0` 开始；本次交付为 `0.0.0`。

## 开源许可与版本回溯

- 本仓库的 Camera Wacth 原创代码、文档、UI、测试与发布产物采用 **MIT License**，见 [LICENSE](LICENSE)。你可以使用、修改、再分发与商用，请保留版权与许可声明。
- 取自历史 **QTAKE Monitor Watch 1209** 的基线参考文件按原样保留并说明出处，见 [NOTICE.md](NOTICE.md)；其原始权利不因本项目而改变。
- 版本回溯点：Git tag **`v0.0.0`**（附注标签，说明为“Camera Wacth 0.0.0 · 正式立项”）。对应的发布产物在 `dist/`，校验值在 [dist/SHA256SUMS.txt](dist/SHA256SUMS.txt)，变更与边界见 [CHANGELOG.md](CHANGELOG.md)。
- 本项目不含任何真实 API Key、OBS 密码或 GitHub Token；演示数据为合成样例。
