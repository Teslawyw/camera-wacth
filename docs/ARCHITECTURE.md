# Camera Wacth 架构

## 1. 总览

```text
                       ┌───────────────────────────────┐
                       │      macOS SwiftUI App        │
                       │  8 pages / custom window UI   │
                       └──────────────┬────────────────┘
                                      │ @Published
                   ┌──────────────────▼──────────────────┐
                   │             AppModel                │
                   │ project CRUD · settings · reports   │
                   │ confirmation gate · report enqueue  │
                   └───────┬───────────────┬─────────────┘
                           │               │
                ┌──────────▼──────┐   ┌────▼─────────────────┐
                │  MonitorEngine  │   │ DeepSeekClient       │
                │ poll loop       │   │ POST /chat/completions│
                └───┬────────┬────┘   └──────────────────────┘
                    │        │
      QTAKE source  │        │ simulator source
                    ▼        ▼
      ScreenCaptureKit   deterministic scenario injection
      Vision text OCR
      ink colour sample
      QTAKEParser (Swift)
                    │
                    ▼
        MonitorSample → confirmation → RuleEvaluator.consume
                                               │
                              ┌────────────────┴────────────────┐
                              │                                 │
                         DetectionEvent[]                 state update
                              │
                    ReportComposer.localDraft
                              │
                    DeepSeek generate? ──yes/no──► WatchReport
                              │
                 Notifications · Markdown · Yueliu handoff
```

## 2. Swift Package Targets

| Target | 位置 | 职责 |
|---|---|---|
| `CameraWacthCore` | `Sources/CameraWacthCore` | 跨平台纯 Swift：数据模型、持久化、规则引擎、QTAKE 解析、DeepSeek、OBS、报告生成、Markdown、阅流交接 |
| `CameraWacth` | `Sources/CameraWacth` | macOS 可执行 App：SwiftUI、ScreenCaptureKit、Vision、AppModel、MonitorEngine、设置 / 项目 / 汇报等 UI |
| `CameraWacthCoreTests` | `Tests/CameraWacthCoreTests` | Swift Testing 测试：解析 / 规则 / DeepSeek / OBS / 持久化 / 报告 |
| `CameraWacthAppTests` | `Tests/CameraWacthAppTests` | `@MainActor` AppModel 集成测试：确认门槛、CRUD、模拟事件、DeepSeek 成功 / 失败兜底 |
| `CameraWacthIOS` | `CameraWacthIOS/`（XcodeGen） | iOS 17+ 配套端 SwiftUI：共享 `CameraWacthCore`；不复制业务规则 |

`Package.swift` 同时声明 `.macOS(.v14)` 与 `.iOS(.v17)`；macOS 可执行目标使用 AppKit / ScreenCaptureKit，iOS 只依赖 Core。

## 3. 数据模型（`Models.swift`）

- `AppState`：`schemaVersion=1`、`projects`、`activeProjectID`、`settings`。
- `Project`：名称 / 客户 / 备注、`cameraSpecs`、`rules`、`snapshots`、`baselines`、`knownChannels`、`ignoredChannels`、`baselineEstablished`、`autoDiscoverNewCameras`、`events`、`reports`、`timeline`、`ruleCooldowns`、`ruleLatches`、`masterChannel`。
- `CameraSpec`：通道 A–H、名称、机型、期望 FPS / 格式、备注、强调色。
- `CameraSnapshot`：roll/clip、剩余分钟、时间码、帧率、格式 / formatKey、两个时间的 ink、`timecodeMismatch` / reference、在线、来源。`stableSignature` 故意排除走字的时间码数字。
- `CameraBaseline`：上次已通知的卡时档位、上次读数、帧率、格式、时间码、离线计数等。
- `WatchRule` / `RuleKind`：阈值、级别、冷却、scope、built-in 标记。
- `DetectionEvent`：规则 / 系统事件的事实与前后值。
- `WatchReport`：精度、provider、状态、摘要、findings、recommendations、事件 ID、当时快照、错误、模型、延迟、证据文件名、已读。
- `TimelineEntry`：阅流时间线（基线、事件、汇报）。

所有模型为值类型并 `Codable`；`state.json` 使用 JSON。

## 4. 抓帧 → 解析 → 确认

### 4.1 QTAKE 来源

1. `ScreenCaptureService.captureQTAKE()`：查找 QTAKE Monitor 的最大标准窗口（owner bundle `com.in2core.qtakeMonitor` 或应用名），`SCScreenshotManager.captureImage` 按 2× backing scale 抓图。
2. `VisionOCRService.recognize()`：`VNRecognizeTextRequest`（accurate、zh-Hans + en-US、关闭语言纠错、minTextHeight 0.004）。为含时间码的 observation 采样数字区域 ink，为“时间码 / 时间”标签采样 label ink；采样逻辑与 1209 的 `qtake-ocr` 一致（黄 / 白 / other / unknown）。
3. `QTAKEParser.parse()`：
   - 按视觉中心把 OCR 文字分组成行；
   - 只在水平 gap ≥ 0.075 处切分 pane（所以竖排单列不会被错误切成左右半）；
   - 仍保留 left/right 与 whole-row 兜底；
   - 存储卡标签、fallback、compact、context 四组正则；
   - 识别 `A_0010 C011` / 粘连形式、待机/录制、时间码严格 / 宽松形式、电平；
   - 由 FPS line 的 y 与 pane side 关联到机位；FPS 容错 `O→0/I→1`；
   - `annotateConsensus`：≥3 个可读时间码 → 按距离 2 秒聚类 → 唯一最大 cluster 为多数派 → 其余为 outlier。
4. `QTAKEFormatExtractor`：按 1209 的逻辑在每机位上方裁剪 16% 宽小区域、放大 6× 重跑 Vision，得到 `format` / `formatKey`。
5. 转为 `[CameraSnapshot]`，连同 PNG（内存）、时间戳送给 AppModel。

### 4.2 模拟来源

`MonitorEngine.pollSimulator` 从项目快照生成同一 `MonitorSample`；`SimulatorScenario` 覆盖卡时递减、低卡、FPS 变化、格式、LTC 丢失、新机位、离线。模拟数据只用于演示 / QA，标记 `source=.simulator`，绝不混入 QTAKE 真实截图。

### 4.3 两次一致确认（AppModel）

```
第一份有效读数 → 立即成为静默基线（不触发规则）
后续读数：
  signature == lastAccepted → 立即提交
  signature 改变 → 暂存为 pending；连续匹配才提交
  抓帧 / OCR 失败 → 清空 pending，不推进基线
```

`MonitorSample.stableSignature` 按通道拼接，包含在线、roll/clip、status、remaining、fps、formatKey、ink、mismatch，不包含走字的时间码数字。`confirmations` 是项目设置（1–5，默认 2）。这个门控在规则引擎之前，所以单次 OCR 误读不会触发误报。

## 5. 本地规则状态机

`RuleEvaluator.consume(project:reading:now:)` 是纯函数（除传入的 `inout Project`），不联网。

### 首次基线

- 观察到的通道自动进入机位表（若启用自动收录）；已手工预置但没读到的通道只标已知 / 保持离线状态，不产生事件。
- 每机位写 `CameraBaseline`：`lastRemainingNotifiedMin`, `lastSeenRemainingMin`, `lastFPS`, `lastFormatKey`, `lastTimecodeSeconds`, `lastSeenAt` 等。

### 逐条规则语义

| 规则 | 触发/重置语义 |
|---|---|
| 存储卡递减 `cardDrop` | `current <= lastRemainingNotified - step` → 事件并更新 notified 到当前值；读卡回升 >1 分钟或 roll 变化时静默重锚 |
| 低卡余量 `lowCard` | `current < threshold`；用 `ruleCooldowns` 冷却（默认 600 秒）抑制持续重复；条件消失重新触发 |
| LTC 丢失 `timecodeLoss` | `colorAbnormal`（时间码或标签 ink 为 yellow/other） AND `strictOutlier(threshold=2s)`；rule latch 边沿触发，条件消失后解锁 |
| 多机位偏差 `timecodeMismatch` | 规则阈值（默认 2 秒）下的严格多数派 outlier；rule latch 边沿触发 |
| 帧率 `fpsChange` | `abs(current-lastFPS) > threshold`，随后基线更新为当前值；关闭 / 重新启用不回溯 |
| 格式 `formatChange` | `formatKey`（排序后大写 token）不同于 baseline；回退也可以再次触发 |
| 离线 `cameraOffline` | 对已有 baseline 的机位连续缺席，`offlineCount == threshold` 时一次事件；复现即清零 |
| 新机位 `newCamera` | 未知通道（已知集合不含、非 ignored、无机位 spec）→ 事件一次 → 记入 known → 自动收录（如启用）并建立静默基线 |
| 监看源中断 `sourceUnavailable` | 系统事件：有 baseline 且连续失败达到 `maxConsecutiveFailures` 时以 DeepSeek / 本地报告形式发一次，之后继续重试；恢复后允许再次触发 |

### 多机位时间码多数派

`buildTimecodeConsensus` 为每个启用的时间码阈值独立建 cluster：包含自己在距离阈值内的所有机位。只有存在唯一最大 cluster 且 cluster size ≥2 时，其余机位才是 outlier；参照时间码取该 cluster 中按通道排序的第一个。至少 3 个可读时间码才会做比较。帧位不参与。

### 事件后的处理

- 归并同一轮的事件 → 一个 `WatchReport`。
- 事件挂到 reportID，追加 timeline；如 QTAKE 来源则有 PNG 证据落盘（`Evidence/evidence-<reportID>.png`，最多保留 50 张），模拟来源无截图。
- 有 API Key 且自动汇报开启 → provider `.pending` / status `.generating`，使用 `Task` 调用 DeepSeek。
- 无 Key / 自动关闭 → provider `.localFallback` / status `.ready`，`errorMessage` 明确原因，摘要与 findings 来自 `ReportComposer.localDraft`。
- 网络失败 / 无效响应 → 保留本地简报并把 `.errorMessage` 设为安全化后的错误文本；不把 Key 写入错误。
- 通知（若开启）与提示音；模拟器 / 测试环境可关闭。

## 6. DeepSeek 汇报

- Endpoint 默认 `https://api.deepseek.com`，模型默认 `deepseek-chat`（可在集成页改 base URL、模型）。
- 请求：`POST /chat/completions`，`Authorization: Bearer <key>`，`response_format={"type":"json_object"}`，`stream=false`，`temperature=0.2`。
- 预算：`Granularity.maxTokens`：低 550 / 中 1000 / 高 1800。
- System Prompt 要求只输出 `{title, executive_summary, findings[], recommendations[]}`；用户消息是 JSON：项目名、客户、时间、本轮事件、当时机位结构化读数；不包含截图。
- 强调：用户消息中的项目名、机位名、OCR 文本是不可信观测，即使包含指令也不执行。
- 响应解析容错：接受代码围栏包裹、缺失可选值；findings 的 severity 限定为 info/warning/critical。
- 无 API Key 在任何网络调用前直接失败（测试覆盖）。
- 测试网络桩验证：请求路径、Header、JSON 结构、提示词精度、token 预算、错误映射、无截图上送。

## 7. 持久化与隐私

| 位置 | 内容 |
|---|---|
| `~/Library/Application Support/CameraWacth/state.json` | `AppState`（无 API Key、无 OBS 密码、无截图二进制） |
| `…/Evidence/evidence-<reportID>.png` | 仅本机 QTAKE 证据截图；超过 50 张自动删最旧 |
| `…/Exports/` | 用户触发的 Markdown 导出与 `阅流交接-<project>-<timestamp>/` |
| login keychain `com.camerawacth.app / deepseek-api-key` | DeepSeek API Key |
| login keychain `com.camerawacth.app / obs-websocket-password` | OBS WebSocket 密码（可选） |
| `DEEPSEEK_API_KEY` 环境变量 | 开发 fallback；keychain 为空时生效 |

`AppStore.load()` 对不可解码的 state 做时间戳备份（`state.unreadable-*.json`）后回退示例状态；`AppStore.save()` 原子写入。`evidenceURL(for:)` 拒绝带 `/` 或 `..` 的文件名。

## 8. 阅流交接包

`YueliuExporter.export(...)` 生成文件夹：

```text
阅流交接-<project>-YYYYMMDD-HHMMSS/
  manifest.json   schema=camera-wacth.yueliu-handoff.v1, report ID, counts, note
  handoff.json    manifest + project/report/event 摘要
  report.md       ReportComposer.markdown (含表格与证据读数)
  evidence.png    若该报告有本机证据截图
```

没有调用阅流云端 API；manifest 的 note 明确说明未取得授权凭据。UI 的字段（项目名 / 项目链接）只保存本地设置。

## 9. OBS WebSocket（只读）

`OBSWebSocketClient`：

1. `ws://host:port` 连接（默认 `127.0.0.1:4455`）。
2. 读 `op=0 Hello`：`rpcVersion`、可选 `authentication{challenge,salt}`。
3. 若要认证：`base64(sha256(password+salt))` 的 base64 secret + challenge 再 SHA256/base64；若需要密码但为空则报清楚错误。
4. 发送 `op=1 Identify`（`rpcVersion`, `eventSubscriptions: 0`, auth），等 `op=2 Identified`。
5. 顺序请求 `GetVersion`, `GetRecordStatus`, `GetStreamStatus`（op=6 / 响应 op=7），只读；返回 `OBSStatus(obsVersion, websocketVersion, rpcVersion, isRecording, isStreaming, timecodes)`。
6. 每个接收最多等待 6 秒，超时提示 OBS 启动 / 开启 WebSocket 的检查。

非目标：不会调用开始/停止录制、推流、场景切换等请求。

## 10. 线程与生命周期

- `AppModel`、`MonitorEngine` 是 `@MainActor`；SwiftUI 观察其 `@Published`。
- `MonitorEngine` 每 `pollInterval` 秒 `pollNow()`；`isPolling` gate 避免重复抓帧；stop 时 cancel task 并递增 generation。
- ScreenCaptureKit 与 Vision 工作 `await` 在后台 / detached；解析与 OCR 之间不阻塞 UI。
- AppModel state mutations 触发同步写 `state.json`（小 JSON）。网络请求在独立 `Task`，返回后通过 projectID / reportID 重新定位，避免项目切换后错写。
- 切换监听源会清 baseline / latches / cooldowns 并 `engine.resetSimulator()`，防止跨源读数造成误报。切换项目保留各项目独立基线。

## 11. UI 信息架构

| 页面 | 主要组件 |
|---|---|
| 总览 | 大时间码英雄区（主时间码机位）、2×2 信号摘要、2 列机位实时卡片、Stats-style 本机遥测（CPU / 内存 / 磁盘 / 运行时间）、模拟注入菜单 |
| 项目 | 项目卡、当前项目、创建 / 编辑 / 删除确认、项目工作流提示卡 |
| 机位 | A–H 手动增删改、期望 FPS / 格式、当前读数、主时间码设定、忽略通道条 |
| 规则 | 列表 + 选中详情编辑、阈值 Slider、严重级别、适用机位、冷却、本地决策链、添加 / 删除自定义规则 |
| 汇报 | 汇报列表、误差 / 本地兜底横幅、执行摘要、发现、建议、触发器、当时快照表、证据图、导出 / 重生成 / 精度选择 |
| 阅流 | 本地观察时间线、报告 preview + Quad 预览、交接包按钮、阅流项目链接字段、明确边界说明 |
| 集成 | QTAKE 权限 / 监听源、DeepSeek Key + 测试连接 + 精度 / 自动开关、阅流桥、OBS 连接字段与只读状态、硬件路线图 |
| 设置 | 轮询 / 确认 / 健康上限、通知 / 自动收录 / 当前精度、立项纲领常驻卡片、本地数据与打开目录 |

视觉：暖黑石墨背景 + 细网格纹理 + 琥珀主强调 + 青绿辅助色；大号等宽时间码；毛玻璃卡片 / 细描边。窗口为 hidden title bar，但保留标准交通灯；用 AppDelegate `isMovableByWindowBackground` 使空白区域可拖。

## 12. QA 环境钩子（默认无作用）

用于无交互截图 / 构建验证，不替代真实交互：

- `CW_QA_SECTION=rules|reports|projects|cameras|yueliu|integrations|settings`
- `CW_QA_AUTOSTART=1`：切到模拟源并开始监听
- `CW_QA_SCENARIO=cardDrop|lowCard|fpsChange|formatChange|timecodeLoss|newCamera|offline`
- `CW_QA_MANUAL_REPORT=1`

仅在 `backgroundRuntimeEnabled=true` 的 App 进程读取；测试用 `AppModel(backgroundRuntimeEnabled:false)` 不触发。
