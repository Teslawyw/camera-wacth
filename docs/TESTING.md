# Camera Wacth 0.0.0 测试与验收记录

## 1. 自动化测试

```bash
bash scripts/run_tests.sh
```

本机是 Command Line Tools（无完整 Xcode）。Swift Testing 框架位于 CLT 的非默认路径，脚本会自动补：

```text
-F <CLT>/Library/Developer/Frameworks
rpath <CLT>/Library/Developer/Frameworks
rpath <CLT>/Library/Developer/usr/lib
```

**结果（2026-12-19）：46 tests / 7 suites 全绿。**

| Suite | 代表覆盖 |
|---|---|
| Local rule engine（16） | 首读基线静默；卡时 10 分钟档位；档位可改；回升 / 换卷静默；低卡阈值 + 冷却；scope；帧率 / 格式边沿；禁用规则；LTC 颜色 + 多数派双验证；多数派阈值可改；两台读不到时不触发；离线 2 次 + 恢复；新机位自动收录 / 不收录；手动添加静默基线；忽略通道 |
| QTAKE 1209 parser（6） | 2×2 宽 Quad；竖排单列；窄窗 compact 回退；损坏冒号时间码恢复；格式签名；A–H 第 8 通道 |
| DeepSeek client（7） | POST 路径 / Header / JSON / Prompt 精度 / 预算；代码围栏容错；401 映射且不泄漏 Key；无效 JSON；缺失 Key 不发网络；`/models` 连接测试 |
| Persistence and report composer（6） | state 往返；损坏 state 备份；证据清理与路径穿越防护；本地报告与 Markdown；高中低发现数量；阅流交接包自包含 |
| AppModel integration（6） | 两次确认 + 卡时事件 + 本地报告；手动汇报 / 规则 CRUD；机位增删恢复；项目隔离 / 删除保护；模拟场景端到端；DeepSeek 成功更新报告 + 401 保留本地简报 |
| OBS WebSocket v5 client（4） | 官方样例认证向量；确定性 / 密码敏感；非法 host/port；只读状态摘要 |
| OBS WebSocket v5 local handshake（1） | 本地 loopback mock（`scripts/qa/obs_mock_server.py`）：真实 WebSocket 帧、带密码 Hello → Identify → Identified、三个只读请求与状态解码 |

> 注：括号中为思路性归类；最终数量以运行输出为准（本机最后一次：`Test run with 46 tests in 7 suites passed`）。

## 2. 构建验收

```bash
bash scripts/build_app.sh release
plutil -lint "dist/Camera Wacth.app/Contents/Info.plist"
codesign --verify --deep --strict "dist/Camera Wacth.app"
```

已验证：

- `.app` 可启动（macOS 26.7.3 / arm64），窗口 1440×950，未出现崩溃日志。
- 8 个页面（总览 / 项目 / 机位 / 规则 / 汇报 / 阅流 / 集成 / 设置）均通过真实 `.app` 窗口截图检查。
- 模拟机位：首轮建立基线；注入卡时递减后 A 机从 0:40 → 0:30，未读徽标 +1，报告生成，本地简报写明未调用 DeepSeek，并保留“去集成配置”入口。
- 模拟机位事件端到端测试在约 0.6 秒内完成（无 UI 人工等待）。
- Info.plist 版本 `CFBundleShortVersionString=0.0.0`、`CFBundleVersion=1`、bundle ID `com.camerawacth.app`。
- `.dmg` 与 `.zip` 生成，`dist/SHA256SUMS.txt` 记录校验。

## 3. 非交互 QA 钩子

为了在没有鼠标 / 键盘批准的环境下做可复现的视觉与状态校验，App 支持以下环境变量（正常启动不设即无效）：

```bash
APP="dist/Camera Wacth.app"

# 模拟监听运行中
open -na "$APP" --env CW_QA_AUTOSTART=1

# 注入卡时递减并自动生成汇报
open -na "$APP" --env CW_QA_SCENARIO=cardDrop

# 直接打开某个页面
open -na "$APP" --env CW_QA_SECTION=reports

# 生成手动巡检汇报
open -na "$APP" --env CW_QA_MANUAL_REPORT=1
```

QA 执行脚本还会用 CoreGraphics 枚举 Camera Wacth 自有窗口并用 `screencapture -l <window>` 截图；仅针对本 App 自己的窗口，未截取任何其他应用或用户内容。

## 4. 仍需你亲自确认的现场项

以下不是自动化测试能替代的，0.0.0 已如实标注：

1. **QTAKE 实时窗口**：本次会话期间 QTAKE 没有在跑实时 Quad。请在有实时流的 QTAKE 窗口模式下验证：
   - 2×2 与竖排单列两种布局；
   - 若 OCR 在窄窗漏掉一行，0.0.0 没有成功救援（0.0.1 计划补 1209 的 band rescue）；此时不会错误告警，但可能把该机位判断为离线；
   - 真实格式字样（例如 4.6K RAW K445）能否被格式 crop 识别。
2. **DeepSeek 真实 Key**：把 Key 填入「集成 → API Key」，保存到钥匙串，点「测试连接」；再触发模拟变化或手动巡检验证真实汇报。若只想花少量 token 可先选“低精度”。
3. **OBS WebSocket**：在 OBS 设置里启用 WebSocket 服务器（默认 4455），在集成页填 host / 端口（/ 可选密码），点「连接并读取」。当前客户端**只读取**版本与录制 / 直播状态，不会改 OBS。自动测试已用本地 loopback mock 验证带密码的完整握手与请求响应，但真实 OBS 进程未在本次 QA 中运行。
4. **阅流**：在「阅流」页填项目链接，生成交接包；目前不是云端 API 上传。
5. **iOS**：在装有 Xcode 15+ 的 Mac 上按 `CameraWacthIOS/README.md` 用 XcodeGen 生成项目并运行；本次没有 iOS SDK，不能声称已通过 iOS 构建。

## 5. 本次未验证 / 已知限制

| 项 | 状态 |
|---|---|
| 实际 DeepSeek 出网响应 | 未验证（环境没有 Key）；HTTP 桩覆盖成功 / 401 / 无效 JSON / 缺 Key |
| 正在运行的 QTAKE 窗口捕获 | 未验证；解析与状态机有合成观察值测试 |
| 真实 OBS 服务器 | 未验证；认证向量对照官方文档样例，本地 loopback mock 验证完整握手 / 请求；连接超时 / 错误有提示 |
| iOS SDK 编译 / 运行 | 未验证；仅有测试性质的 macOS SDK 类型检查与共享 Core 测试 |
| Developer ID 公证 | 未做；ad-hoc 本地签名 |
| 硬件集成 | 未做，按纲领排后 |
| UI 鼠标键盘自动化 | CUA 的 App 访问审批在本轮超时，未取得授权；改用 App 自有窗口截图与非交互 QA 钩子，不声称做过 pointer 交互测试 |

## 6. 截图

见 [docs/screenshots](screenshots) 与 README。截图来自实际 `.app` 窗口（1440×950，Retina）。
