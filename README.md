# Dorynth v2

Dorynth 是一台面向本地曲库与网络音乐服务器的 macOS 桌面播放器。界面采用「听音室 / Hi-fi 编辑」风格，重点是稳定播放、清晰的曲库组织，以及不打扰聆听的资料展示。

## 主要能力

- **双音乐服务器**：LMS / Lyrion（含 squeezelite 核心控制）与 Navidrome / OpenSubsonic（多服务器切换、内外网探测）。
- **曲库浏览**：网格/列表、艺术家/流派/年份/字母分组、专辑详情与曲目展开。
- **播放控制**：顺序、列表循环、单曲循环、随机；进度拖动、上一首/下一首、底部迷你播放器与专注/大屏模式。
- **收藏与歌单**：按服务器隔离的红心收藏；自建歌单的新建、重命名、删除、加歌/移歌与整单播放。
- **播放队列**：队列/收藏双标签，内置「从自建歌单播放」下拉，一键替换整队播放。
- **资料刮削**：服务器已有资料优先；缺失时可按需从豆瓣音乐、MusicBrainz、维基百科补全歌手头像、艺人简介、专辑介绍与曲目资料，结果按条目缓存。
- **歌词与信息面板**：歌词、歌手、专辑、队列、曲目信息可分别开关；歌词支持时间偏移与在线回退。
- **设置与升级**：服务器配置、版本/构建/版权信息、完整使用手册、运行日志、带校验与备份的升级流程。

## 支持项目

Dorynth 目前**所有功能永久免费**，包括上面列出的全部能力。项目以 MIT 开源，不设付费墙、不做应用内弹窗。

我们正在用投票决定「下一个 Pro 功能」做什么，也欢迎你把想要的能力和愿意支付的价格告诉我们：

- 参与功能投票：[你最希望 Dorynth 下一个 Pro 功能是什么？](https://github.com/songboxiang/dorynth/issues/1)
- 反馈问题 / 提需求：[GitHub Issues](https://github.com/songboxiang/dorynth/issues/new/choose)
- 支持项目开发：赞助入口开通后会公布在这里（应用「关于」页也有同样入口）。

你的反馈会直接决定开发优先级。谢谢每一位使用者。

## 目录

- `lib/main.dart`：应用状态、页面骨架与交互入口。
- `lib/core/`：设置模型、元数据缓存、歌词、刮削、升级安装与网络服务。
- `lib/lms/`：LMS JSON-RPC / CLI 解析与封面处理。
- `lib/navidrome/`：Subsonic API 与内置音频播放器封装。
- `lib/ui/`：主题、歌单、大屏与快捷键组件。
- `docs/`：设计、升级、使用手册与发布说明。
- `tool/package.sh`：构建、签名、打包 zip/dmg 与校验和。
- `tool/archive_release.sh`：把发布产物归档到 `archive/<version>`。
- `test/`：LMS/Navidrome 解析测试、刮削解析测试与 UI 冒烟测试。

## 开发

```bash
export PATH=/opt/homebrew/share/flutter/bin:/opt/homebrew/bin:$PATH  # Flutter 3.50.1 / Dart 3.14.0
flutter analyze
flutter test
```

本机开发约定：所有构建、测试、缓存与临时文件都放在开发机（`song@192.168.199.18:~/Projects/sonora_v2`），不落在本地工作区。

## 打包与归档

```bash
bash tool/package.sh            # 生成 dist/stage、zip、dmg、SHA256SUMS
bash tool/archive_release.sh    # 归档到 archive/<version>，更新 archive/LATEST
bash tool/publish_release.sh --dry-run  # 预演：校验产物 + 预览发布说明
bash tool/publish_release.sh    # 打 tag v<版本>、建 GitHub Release、上传资产
```

版本号在 `pubspec.yaml` 的 `version:` 字段中维护，格式为 `< marketing >+< build >`。发布产物只通过升级页或 GitHub Releases 分发。

## 文档

- [使用手册](docs/USER_GUIDE.md)
- [架构设计](docs/DESIGN.md)
- [升级流程](docs/UPGRADE.md) / [升级 Runbook](docs/UPGRADE_RUNBOOK.md)
- [发布说明](docs/RELEASE_NOTES.md)

## 许可

© 2026 Dorynth。按“原样”提供，不附带任何明示或暗示保证。
