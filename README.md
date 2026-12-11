# ReviewMe 复盘

日、周、月、年和三年、五年、十年复盘，加上决策日志、里程碑和长期信号。2.0 版用 Flutter 重写，一套代码出 Windows 和安卓，通过阿里云 OSS 端到端加密同步，并与 LitDesk、ResearchNote 等软件联动。

## 下载

[Releases › latest](../../releases/tag/latest)（main 分支每次提交自动打包）：

- `ReviewMe-Setup-<版本>.exe`：Windows 安装版，装到当前用户目录，不需要管理员权限；可选开机在托盘启动（电脑上的复盘提醒需要程序在运行）。
- `ReviewMe-<版本>-portable.zip`：Windows 免安装版，解压即用，数据存在解压目录的 `data` 文件夹。
- `ReviewMe-<版本>-<构建号>.apk`：安卓版。

## 从 1.0 版迁移

电脑上第一次打开 2.0 时，如果找到了 1.0 的数据库（`文档/复盘数据/review.db`，或旧版配置里记的位置），会询问是否导入。也可以在 设置 › 数据与备份 › 导入 1.0 版数据 里手动选择。导入内容包括全部复盘记录、草稿、模板历史版本、决策、里程碑、信号和观察、AI 摘要，并沿用旧版的长周期起算年份、预设标签、提醒时间和大模型 Key。旧文件不会被修改。

导入后 2.0 仍在 `文档/复盘数据/复盘记录.xlsx` 生成 Excel 镜像，表格结构与旧版一致。

## 同步

设置 › 同步 填阿里云 OSS（Endpoint、Bucket、AccessKey）和加密口令，所有设备填同一个口令。已经在用 ResearchNote 的话，直接粘贴它的连接码即可，OSS 和大模型设置一起导入，复盘数据存在同一个存储桶的 `reviewme/` 前缀下。电脑上的 设置 › 同步 › 显示本机连接码 可以给手机扫码。

## 功能

- 七个周期的复盘：模板可编辑（保存为新版本，旧记录按原版本显示），草稿自动保存，“明天第一件事”等承接题自动带出上一期内容，提交时检查必填和产出题。
- 汇总栏：日复盘看本周进度、近期里程碑和到期决策；周、月、年复盘看下级周期的产出、时间分配和副业占比；长周期看判断校准。其他软件的阅读、会议、练习记录也列在汇总里。
- 日历热力图、连续天数、完成率；趋势图（专注、睡眠、运动、情绪、每周时间分配）。
- 决策日志（信心、回看日期、结果、校准和 Brier 分数）、里程碑（海外经历月数、任期倒计时）、长期信号和观察。
- AI 分析某一期、起草年度报告（多家大模型按顺序备选）；年度报告导出 Word 或 Markdown。
- 提醒：每日、每周、月末、年末和决策回看；电脑上关闭窗口缩到托盘，托盘菜单“今日速填”打开置顶小窗口。
- 每日自动备份（可加密、可再复制一份到网盘文件夹），恢复为合并，不覆盖现有内容；应用锁。

快捷键：Ctrl+1～7 切换周期，Alt+←/→ 上一期/下一期，Ctrl+S 保存草稿，Ctrl+Enter 提交，Ctrl+F 搜索记录，Ctrl+Shift+D 今日速填，Ctrl+, 设置。

## 联动

见 [docs/LINKAGE.md](docs/LINKAGE.md)。ReviewMe 读联动目录（默认 `文档/LinkHub`）里所有软件的 `activity`，接收发给它的 `review_note`、`signal`、`decision`（附注挂到对应日期，信号和决策进收件箱等确认），把每次提交的复盘写进 `activity/reviewme/`，并登记 `reviewme://` 链接：

- `reviewme://review?period=week&date=2026-12-11` 打开某期复盘
- `reviewme://decision?id=…` 打开决定
- `reviewme://quick` 今日速填

## 开发

```
app/                 Flutter 应用（lib/core 数据与统计，lib/services 同步、提醒、备份、联动，lib/ui 界面）
packages/rn_sync/    与 ResearchNote 共用的同步层（OSS 客户端、加密、连接码）
packaging/windows/   Inno Setup 安装脚本
```

```
cd app
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

CI（`.github/workflows/build.yml`）用 Flutter 3.50.1 跑测试，再打包 Windows 安装版、免安装版和 apk。安卓固定签名需要在仓库机密里配置 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEY_PASSWORD`、`ANDROID_KEY_ALIAS`，没有时用调试签名（升级要先卸载，数据可从 OSS 同步回来）。
