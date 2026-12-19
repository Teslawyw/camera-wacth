---
name: qtake-monitor-watch
description: Low-token four-pane watcher for QTAKE Monitor. One local ScreenCaptureKit + Vision OCR loop monitors the A-D camera OSDs, reports every 10-minute drop in card time, and reports newly appearing camera channels.
---

# QTAKE Monitor Watch

Use for: four-pane QTAKE watching, card-time updates every 10 minutes, and
notification when a new camera/channel appears.

Works with any QTAKE Monitor window size/aspect ratio: the wide 2x2 QUAD
grid, and the narrow/portrait single-column QUAD layout (B/C/A/D stacked).
Do not require the user to enlarge the window to a 2x2 grid first.

## Primary run

```bash
SKILL="$HOME/.dsh/skills/qtake-monitor-watch"
/usr/bin/caffeinate -d -i -s "$SKILL/scripts/qtake-watch.py" \
  --quad --step 10 --interval 5 --confirm 2
```

Run it as a DSH background job. Wrap in `caffeinate`; this Mac otherwise sleeps
after 1 minute. Do not create a per-minute agent schedule.

## Current logic

1. Every 5 seconds, one ScreenCaptureKit capture + Vision OCR reads all panes
   (A-D) in one pass. This is local work: **zero model tokens per poll**.
   Row parsing is geometry-independent: OCR boxes are grouped into visual
   rows, then each row is split only at a large horizontal gap (>=7.5% of
   the image width) instead of at a hard-coded x=0.5. This keeps the 2x2
   QUAD grid working and also parses a single-column stacked QUAD row.
   Legacy centered-column parsing and a whole-row fallback remain available.
   In narrow windows Vision may drop the colon in "0:40h" (read as "040h")
   or drop the 帧率 label; the compact card-time and unlabeled-FPS fallbacks
   cover those reads.
2. A reading is only accepted after two consecutive matching polls; while a
   candidate is pending the next poll is 1 second later. Normal detection is
   therefore a few seconds, not a minute.
3. Per camera, state keeps `roll`, `last_notified_min`, `observed_min`, and
   `next_trigger_min` in `quad.state.json`:
    - first start establishes a baseline;
    - if the reading falls to or below `next_trigger_min`, that camera is an
     event (the next 10-minute drop);
    - after an event, `last_notified_min` becomes the current reading and the
     next trigger is current - 10;
    - if card time increases by more than 1 minute, the higher reading must
     repeat on consecutive polls before the baseline resets (guards against a
     single OCR misread); a roll change resets the baseline silently;
    - baseline is NOT reset by ordinary chat reports, only by this event logic.
4. New machine: a camera channel that has never been in `known_channels` and
   becomes active (for example the empty D pane starts showing a camera) is a
   `new_machine` event. A roll/camera swap on an already-known channel only
   resets that channel's baseline; it does not currently raise an event.
5. On the first confirmed event the watcher writes the result, keeps one
   short-lived screenshot in the OS temp directory, prints a compact JSON
   line, and exits.
   **The agent must report that event and immediately relaunch this same
   command** so the next 10-minute drop and any new channel are covered. State
   is persistent, so the relaunch does not re-alert the same event.
6. After a valid baseline, 10 consecutive capture/OCR failures raise a health
   event and also exit. A health event must also be reported and re-armed.
7. LTC loss uses two independent checks (double verification):
   - pixel-sample the three Chinese label characters "时间码" in QTAKE
     (`label_ink`: yellow/orange means LTC loss, white means normal), and
   - compare each camera's timecode HH:MM:SS against the peer majority
     (frames ignored; a majority of >=2 is required; a subtle mismatch does
     not alert).
   Both signals must agree for that camera -> `ltc_loss` event, reported as
   `<X>机时间码LTC信号丢失` (e.g. `A机时间码LTC信号丢失`). The state flag
   `ltc_loss_alerted` prevents re-alerting until the condition clears.

The single `--quad` watcher replaces the older one-job-per-channel mode. The
older `--channel ... --threshold ...` mode remains in the file for manual
single-channel checks but is not the current four-pane logic.

## Low-token reporting, reply within one minute

- stdout is now a compact line from `compact_output`: `event`, `at`,
  `message`, `remaining` (per camera), `events`, `alert_file`, `screenshot`
  and `rearm_required`. Full coordinates/meta stay in `alert_file`; do not
  read that large file for a routine report.
- The detection is seconds (5 s poll, 2 matching reads). **After the job
  completes, reply to the user within 60 seconds** using `message` and
  `cameras`/`remaining`, then start the next `--quad ...` background job.
  Do not spend the minute on extra diagnostics unless the message is clearly
  wrong.
- **Report format (the user-approved "图一" style)**:

  ```
  当前四画面汇报：

  ![QTAKE 四画面](<event screenshot temp path>)

  | 文件名 | 存储卡 | 时间码 | 帧率 | 拍摄格式 | 时间码状态 | 状态 |
  |---|---|---|---|---|---|---|
  | A0010C011 | 0:31 h | 03:04:02:14 | 24.000 | 4.6K RAW K445 | LTC信号丢失（橙） | 待机 |
  | B0041C011 | 0:31 h | — | 24.000 | 4.6K RAW K445 | 正常（白） | 待机 |
  | — | — | — | — | — | — | MOMA 画面覆盖 |
  | — | — | — | — | — | — | 无视频 |

  帧率 24.000、4.6K RAW K445、时间码白字。D 仍为 `NO VIDEO DETECTED`。

  <本轮 10 分钟递减事件 + 当前基线 / 下一次触发>
  ```

  There is no separate `画面` column: `文件名` merges 卷号 + 条数 with no
  separator (`A_0010` + `C011` -> `A0010C011`). `状态` is the last column
  (待机/录制, or the no-picture note). The `时间码` column is HH:MM:SS:FF;
  then `帧率` (e.g. 24.000) and `拍摄格式` (e.g. 4.6K RAW K445).
  `时间码状态` is `正常（白）` or `LTC信号丢失（橙）` from the label pixels
  plus the peer-timecode cross-check (`—` when unreadable). Include the event
  screenshot from the OS temp path directly in the message (and via
  `present`); **never copy it to the workspace** and delete it after use
  (on the next interaction at the latest). Use the compact stdout fields
  (`cameras`, `next_trigger`, `frame_rate`, `format_4_6k` …) — do not
  re-read the alert file or the screenshot for a routine report.

Runtime files (`~/.dsh/storages/qtake-monitor-watch/`):

- `quad.state.json` — persistent baselines and known channels
- `quad.latest.json` — newest parsed snapshot
- `quad.events.jsonl` — baselines, state changes, errors and events
- `alerts/quad-*.json` — event payloads
- `alerts/health-quad-*.json` — capture/OCR health payloads

## Screenshots

- Poll screenshots are written only to the OS temp path for OCR and deleted
  immediately.
- On an event, exactly one PNG is kept in the OS temp directory for the report;
  its path is in the alert JSON (`screenshot`, with `screenshot_ephemeral:
  true`).
- Delivery: use `present` with a readable image file (and inline Markdown if the
  host renders it), then delete every temporary screenshot after use. Copying
  the event image to a normal workspace `.png` for `present` is acceptable only
  long enough for the user to view it; delete it on the next interaction.
- Never keep an event screenshot in the monitor runtime directory.

## Requirements

- QTAKE Monitor must stay in windowed mode, connected to a live stream. A
  native-fullscreen QTAKE window cannot be captured while another app is in
  front. `STREAM UNAVAILABLE` cannot be recovered by OCR.
- Any window size/aspect that shows the four panes is supported, including
  the narrow tall single-column QUAD layout. Do not zoom/resize the window
  just because it is not 2x2.
- DeepSeek Harness must stay open; a DSH restart stops the background job and
  it must be relaunched. A QTAKE restart can change the window geometry, so
  verify the four panes after any restart.
- One-time build: `scripts/install.sh` (Swift toolchain + Screen Recording
  permission for the capturing process).

## Field mapping

Each active camera row is:

`<power>  <roll> <clip>  <待机/录制>  存储卡 <h:mm> h  时间码 <TC>`

Examples: `A_0010 C001`, `B 0041 C001`, `C_0045 C020`. The parser requires both
the camera/roll id and the clip id; it works for A-D. `NO VIDEO DETECTED` on a
pane means that channel is currently empty and is watched as a potential new
machine.
