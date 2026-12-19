# QTAKE Monitor Watch — 测试说明

这是一个 DeepSeek Harness skill：本地抓取 QTAKE Monitor 窗口并 OCR，监控四画面
A–D 的存储卡剩余时间；每减少 10 分钟或出现新机位时触发一次汇报。

## 环境要求

- macOS，已安装 DeepSeek Harness。
- 已安装 Python 3（脚本只用标准库）。
- QTAKE Monitor 处于 **窗口模式**，不能用原生全屏；四画面布局为 Quad（A–D）。
  窗口可以是宽的 2×2 四格，也可以是窄的竖排单列（B/C/A/D 上下排列）；
  不需要为了监听把窗口放大成 2×2。
- QTAKE Monitor 必须能看到实时画面（`STREAM UNAVAILABLE` 时 OCR 无数据）。
- 给 DeepSeek Harness（或启动它的终端）授予“屏幕录制”权限。
- 抓取程序是 arm64 可执行文件；若是 Intel Mac，需要安装 Xcode Command Line
  Tools 后重建（见下）。Swift 源码已附。

## 安装

```bash
mkdir -p ~/.dsh/skills
unzip qtake-monitor-watch-skill-*.zip -d ~/.dsh/skills
cd ~/.dsh/skills/qtake-monitor-watch
chmod +x scripts/install.sh scripts/qtake-watch.py bin/qtake-capture bin/qtake-ocr
bash scripts/install.sh     # 重新编译抓取/OCR 小工具（arm64 机器通常已带现成二进制）
```

## OCR 快速自检

先确认 QTAKE 画面正常，再执行：

```bash
python3 scripts/qtake-watch.py --channel A --once
```

输出 JSON 中应能看到 `cameras`（当前 A/B/C 等画面）、`remaining`、`roll`、`clip`、
`status` 和 `frame_rate`。该命令不会写入监控状态，也不会保存截图。

## 启动正式监听

在 DSH 中以后台任务运行：

```bash
/usr/bin/caffeinate -d -i -s ~/.dsh/skills/qtake-monitor-watch/scripts/qtake-watch.py \
  --quad --step 10 --interval 5 --confirm 2
```

行为：

- 每 5 秒单次抓取四画面并 OCR；候选变化间隔约 1 秒复读确认。
- 每台机位维护自己的基线：读到“比上次告警值少 10 分钟”时触发。
- 未知通道开始有画面时，触发“新机位接入”。
- 触发后 watcher **退出**：这是为了唤醒 DSH agent 汇报。汇报后需要重新执行同一条命令；
  状态会保留，不会重复报同一档。
- 普通轮询截图只写到系统临时目录并在 OCR 后删除；事件截图只留一张，汇报后删除。
- 健康保护：连续抓取/OCR 失败累计 10 次会退出并报告。

## 建议的测试项

1. **基线**：启动后，在状态目录确认 `known_channels` 含当前 A/B/C，D 为空。
2. **10 分钟递减**：让一张卡从当前值录到少 10 分钟（例如 0:55 → 0:45），确认
   收到事件；随后重新执行启动命令，确认不会重复报这一档、且下一档继续生效。
3. **新机位**：给空着的 D 输入接入摄影机，确认收到“新机位接入”事件。
4. **截图与 token**：确认普通轮询不保存截图；事件汇报有截图，使用后删除。
5. **异常**：断开 QTAKE 网络/关闭 QTAKE，确认约 10 次失败后报告健康事件。
6. **任意窗口几何**：把 QTAKE 窗口拉窄到竖排单列（约 515×1000）、再拉宽到
   2×2（约 1728×1000），两种形状下 OCR 都应逐台解析出 A–D 的同一批读数
   （`remaining`/`roll`/`status`）。窗口宽窄切换本身不应产生告警。

## 已知边界

- “新机位”目前只指**此前未见过的通道**（例如 D 从空变为有画面）；已有 A/B/C
  通道内换机或换卷号目前只重置基线，不单独发新机通知。
- “少 10 分钟”按每个机位自己的上次基线计算；普通聊天汇报不重置基线。
- 后台任务依赖 DSH 保持运行；DSH 重启后需要重新启动 watcher。
- QTAKE 原生全屏或切换到别的 Space 时后台抓取可能失败；请保持窗口模式。

测试时若遇到问题，请反馈：使用的 Mac 系统/芯片、DSH 和 QTAKE 版本、四画面当前
状态，以及 `~/.dsh/storages/qtake-monitor-watch/` 下的日志（不要附带素材画面之外
的敏感内容）。
