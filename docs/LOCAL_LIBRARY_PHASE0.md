# Dorynth 本地曲库 · 阶段 0 详细技术设计

> 目标：新增「本地音乐」作为第三个曲库，用户登记本机目录，app 扫描建库、浏览、播放本地文件。
> 基线：`v2` 分支 `3.0.4+79`（commit `e368396`）。
> 前置结论：此前《Dorynth-本地曲库高保真播放方案.md》推荐的「方案 A：交给 LMS」仅适用于已有 LMS 的用户；独立本地 HiFi 用户没有 LMS，阶段 0 必须由 app 自己直读本地文件。真独占与 bit 校验属于阶段 1/3，不在本阶段。

---

## 1. 目标、边界与验收标准

### 做
- 本地目录登记（只登记，不复制音频文件）
- 增量扫描 + 标签/技术信息/内嵌封面解析 + SQLite 建库
- 复用现有曲库 UI：专辑网格、专辑详情、艺术家/流派/年份分组、字母导航、搜索、收藏
- 复用现有播放器：播放/暂停、上一首/下一首、进度拖拽、音量、循环/随机、歌词、频谱、EQ
- 与 LMS / Navidrome 并列为第三个音源，切换不串音、不双音轨

### 不做（阶段 0 明确排除）
- 纯直通模式、CoreAudio hog mode、DAC 物理格式核对、bit 校验（阶段 1）
- 标签编辑、批量重命名、智能播放列表、任意频段 EQ、Convolver、ReplayGain 增益（阶段 2）
- 原生独占引擎、DSD 原生直通（阶段 3）
- 服务端歌单（本地曲库阶段 0 歌单页显示空态说明，队列功能保留）

### 验收标准
1. 添加/删除目录、立即扫描、增量扫描（mtime + size 未变则跳过解析）
2. 专辑/曲目/分组/搜索/字母导航/收藏全部可用，数据与磁盘一致
3. 点播、连续播放、切歌、seek、循环/随机、音量均正常，无残音、无双音轨
4. 本地 ↔ LMS ↔ Navidrome 来回切换，状态与播放源完全隔离
5. 音质面板如实显示本地文件实际采样率/位深/格式，能力边界文案仍为「共享设备混音、非独占」
6. `flutter analyze` 零问题、全量测试通过、`lib/main.dart < 6500` 行、打包安装 VM 真机验证

---

## 2. 已核实的现有代码落点

| 能力 | 现有实现 | 阶段 0 复用方式 |
|---|---|---|
| SQLite 镜像 | `lib/core/library_db.dart`，`LibraryDb` 按 `server_id` 隔离，表 `sync_meta/albums/songs/artists/genres`，`data` 列存 JSON | **直接复用**，本地库使用 `server_id = "local"`；仅升 schema v2 加一张 `local_files` 表 |
| 元数据模型 | `lib/core/models.dart`：`SongInfo`（含 `path`、`size`、`audio`）、`AlbumInfo`、`ArtistInfo`、`GenreInfo`、`AudioInfo` | 不新增曲库模型，仅加 `AudioInfo.fromLocal()` 工厂与 `SongInfo` 稳定 id 约定 |
| 客户端播放引擎 | `lib/navidrome/audio.dart`：SoLoud 5.4.3，`_ensureEngine()`、`_applySourceRate()`、`_applyEq()`、`_safeEnableVisualization()`、`loadFile(path)` | 新增 `playLocalSong(SongInfo)`，走同一套引擎与状态机，只换文件来源 |
| 队列策略 | `lib/navidrome/playback.dart`：`NavidromeQueue.nextIndex()` / `duration()` | 纯 Dart，本地曲库直接复用 |
| 配置持久化 | `lib/core/settings.dart`：`AppSettings` → `SettingsStore` → `settings.json` | 增加 `localRoots` 字段，旧 JSON 缺字段时默认空数组 |
| 封面缓存 | `lib/core/metadata_cache.dart` + `lib/navidrome/cache.dart` | 内嵌封面提取后落独立目录 `Application Support/Dorynth/LocalCovers/`，`coverUrl` 填 `file://` |
| 沙盒权限 | `macos/Runner/Release.entitlements` 中 `com.apple.security.app-sandbox = false`，已签名安装版核实仍为 `false` | 可直接读取用户任意目录，**无需 NSOpenPanel / security-scoped bookmark** |
| UI 代码约束 | `test/main_split_test.dart` 断言 `main.dart < 6500` 行且 7 个 part 文件齐备 | 新 UI 全部放 `lib/home_local.dart`（part of main.dart），main.dart 只加入口 |

---

## 3. 模块划分与新增文件

```
lib/local/
  tags.dart      纯 Dart 标签与技术信息解析（FLAC / ID3v2 / MP4 / WAV / AIFF），零新依赖
  scanner.dart   目录遍历、增量判定、取消令牌、进度回调、封面提取落盘
  library.dart   本地曲库查询（专辑/曲目/分组/搜索），从 LibraryDb 读取
  roots.dart     LocalRoot 模型、路径规范化、id 生成、settings.json 序列化辅助
lib/home_local.dart         part of "main.dart"：目录管理 UI、扫描状态、本地加载与播放分派
test/local_tags_test.dart
test/local_scanner_test.dart
test/local_library_test.dart
test/local_dispatch_test.dart
```

修改文件（精确改动，不做全量格式化）：
- `lib/core/models.dart`：`AudioInfo.fromLocal()`
- `lib/core/settings.dart`：`AppSettings.localRoots`、`localScanOnStartup` 及 JSON 往返
- `lib/core/library_db.dart`：schema v2 + `local_files` 表
- `lib/navidrome/audio.dart`：新增 `playLocalSong()`
- `lib/main.dart`：接入 `part "home_local.dart";` 与音源入口判断（净增控制在 20 行内）
- `lib/home_transport.dart`、`lib/home_server.dart`：客户端播放语义改用 `_isClientStream`
- `lib/l10n/{en,ja,ko}.dart`：新增约 10–14 条文案

---

## 4. 目录登记与持久化

```dart
class LocalRoot {
  final String id;         // "local-" + sha1(normalizedPath).substring(0, 12)
  final String path;       // 规范化绝对路径
  final String name;       // 展示名，默认最后一级目录名
  final bool enabled;      // 关闭后不再扫描、不展示其曲目
  final int lastScanMs;
  final int songCount;
}
```

- 存储：`settings.json` 新增 `"localRoots": [...]`，`toJson()`/`fromJson()` 容错（缺字段、坏条目跳过，不影响旧配置）
- 路径规范化：展开 `~`、去除尾斜杠、`File(path).resolveSymbolicLinksSync()`（解析符号链接，兼容 iCloud Drive / 外置盘挂载点变化）
- 去重：规范化后按路径去重；父子目录重叠时扫描结果按最终 `path` 去重，子目录优先
- 删除目录：仅移除登记与 `local_files` / `songs` 中对应行，**绝不删除磁盘文件**
- 只读原则：扫描器绝不写入用户音乐目录

---

## 5. 扫描器设计

### 增量策略
新增表（schema v1 → v2）：
```sql
CREATE TABLE IF NOT EXISTS local_files (
  path TEXT PRIMARY KEY,
  root_id TEXT NOT NULL,
  mtime_ms INTEGER NOT NULL,
  size INTEGER NOT NULL,
  scanned_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS local_files_root_idx ON local_files (root_id);
```
- 升级策略：`onUpgrade` **不要**沿用现有 `_dropSchema()` 全清（会误删服务器镜像）。v1→v2 仅执行上面两条 `CREATE`，保留既有数据
- 判定：`mtime_ms` + `size` + `path` 全一致 → 跳过；变化 → 重新解析并更新 `songs/albums/artists/genres`；文件消失 → 删除对应行
- 阶段 0 不做内容 hash（10 万首全量 hash 太慢）；mtime+size 足够覆盖常规增删改

### 遍历与性能
- 支持格式：阶段 0 优先 `.flac .m4a .alac .mp3 .wav .aiff .aif .ogg .opus`；`.dsf/.dff` 留到阶段 3
- 跳过：`.` 开头隐藏文件、`.git`、`__MACOSX`、`node_modules`、系统目录
- 异步分批：每批 50 个文件 `await Future<void>.delayed(Duration.zero)` 让出 UI isolate；SQLite 写入按 200 条一个事务批次提交
- 取消令牌：扫描中可取消，已入库数据保持一致（事务边界取消）
- 进度回调：`(done, total, currentPath)`，UI 显示「已扫描 N / M」与可取消按钮

### 封面
- 优先级：文件内嵌封面（FLAC `PICTURE` / ID3 `APIC` / MP4 `covr`）→ 同目录 `folder.jpg` / `cover.jpg` / `album.jpg` → 现有统一占位图
- 内嵌封面解码后写入 `Application Support/Dorynth/LocalCovers/<sha1(path)>.jpg`（或 `.png`），`SongInfo.coverUrl = "file://$cachePath"`
- 不把封面二进制塞进 SQLite（沿用现有镜像策略）

---

## 6. 标签与技术信息解析（纯 Dart，零新依赖）

| 格式 | 解析内容 |
|---|---|
| **FLAC** | `fLaC` magic → METADATA_BLOCK：`STREAMINFO`(type 0) 取 sample_rate(20bit)、channels−1(3bit)、bits_per_sample−1(5bit)、total_samples(36bit) 算时长；`VORBIS_COMMENT`(type 4) 取 `TITLE/ARTIST/ALBUM/ALBUMARTIST/DATE/YEAR/GENRE/TRACKNUMBER/DISCNUMBER/REPLAYGAIN_*`（后者先留字段不生效）；`PICTURE`(type 6) 取封面 |
| **MP3** | ID3v2.3 / v2.4 frame：`TIT2/TPE1/TALB/TPE2/TYER/TDRC/TCON/TRCK/TPOS/APIC`；时长先留 0，播放时以 SoLoud 解码值为准 |
| **M4A / ALAC** | ISO BMFF box：`moov/mvhd` 取时长，`moov/udta/meta/ilst` 取 `©nam/©ART/©alb/aART/©day/©gen/trkn/disk/covr`，`stsd` 子 box 区分 `alac` 与 `mp4a` |
| **WAV / AIFF** | RIFF `fmt ` 与 `data`（AIFF `COMM`）取采样率/位深/声道/时长 |

- 解析失败不中断扫描：该文件按文件名建最低限度 `SongInfo`（标题=去扩展名文件名，artist/album=「未知」，`audio=null`），保证曲库不丢歌
- `AudioInfo.fromLocal()` 填入 `format / sampleRate / bitDepth / channels / lossless`，播放时再由 SoLoud 解码结果校准（与 Navidrome「解码时长优先」一致）
- 文件读取只按需读头部（FLAC 只读 METADATA_BLOCK 区，通常几 KB；MP4 读 moov 可能较大，设上限 8 MiB）

---

## 7. 数据模型与 SQLite 映射

- 本地库在 `LibraryDb` 中统一使用 `server_id = "local"`，多目录合成一个逻辑曲库，表结构不变
- **稳定 ID**：
  - `SongInfo.id = "local:" + sha1(normalizedPath)` —— 与路径绑定，避免标题/标签改动导致收藏与队列失效；同时 `SongInfo.path` 存绝对路径供直接播放
  - `AlbumInfo.id = "local-album:" + sha1(albumArtist + "\u0000" + album)` —— 防止不同艺术家的同名专辑被合并
- `SongInfo.coverUrl`：`file://<LocalCovers 路径>`；`SongInfo.audio`：标签解析结果
- `LibraryDb.replaceServer("local", ...)` 原子替换快照，`sync_meta` 记录 `last_sync_ms` 与 `song_count`
- 保存后 `_settingsRevision.value++`（设置页是独立路由，仅靠该 notifier 刷新）

---

## 8. 音源分派改造（核心风险点）

现状：`_activeLibrary` 在 `main.dart` 与 `home_transport.dart` 有约 35 处 `== "navidrome"` / `== "lms"` 二元判断。直接加第三个值容易漏改。

**统一抽象**：
```dart
String get _isClientStream =>
    _activeLibrary == "navidrome" || _activeLibrary == "local";
```
- `_activeLibrary` 取值：`"lms" | "navidrome" | "local"`
- 所有「客户端播放」语义（transport / seek / volume / skip / 状态订阅 / 自动下一首 / 缓存键策略）统一改用 `_isClientStream`
- `_source` 与 `_activeLibrary` 保持一致；`favorites` 的 `source` 增加 `"local"`（按 `song.id` 隔离，天然不冲突）
- 播放入口分派：
```dart
Future<void> _playSong(SongInfo song) async {
  if (_activeLibrary == "local") {
    await _playLocalSong(song);
  } else if (_activeLibrary == "navidrome") {
    await _playNavidromeSong(song);
  } else {
    await _playLmsSong(song);
  }
}
```
- `_switchLibrary("local")`：先 `await _stopCore()` 停掉 squeezelite（防双音轨），清空 `_navResolvedHost` 等服务器状态，从 `LibraryDb` 加载本地快照，保持「转圈等待完成再提示」的现有反馈
- `_playSongList` / `_queueSong` / `_skip` / `_seek` / `_setVolume`：本地与 Navidrome 共用客户端队列分支

---

## 9. 音频引擎新增接口

`lib/navidrome/audio.dart` 新增 `playLocalSong(SongInfo song)`：

```dart
Future<void> playLocalSong(SongInfo song) async {
  if (_disposed) return;
  await _stopCurrent(advanceGeneration: true);
  if (_disposed) return;
  final path = song.path;
  if (path.isEmpty || !File(path).existsSync()) {
    _log("本地文件不存在：$path");
    return;
  }
  await _applySourceRate(song.audio?.sampleRate ?? 0);
  if (_disposed) return;
  await _ensureEngine();
  if (_disposed) return;
  final loaded = await _engine.loadFile(path);
  // 与现有 playSong 的 loadFile 分支共用后续处理：
  // generation 校验、_source 句柄、_stateCtrl/_duration/_position、
  // _applyEq()、_safeEnableVisualization()、setVolume()
}
```

- 复用 `_applySourceRate`、`_applyEq`、`_safeEnableVisualization`、`_stateCtrl`、`_subscribeAudio`
- **不套** Navidrome 的 HTTP Range 流与 `_navCache` 缓存键；使用 `local:${song.id}` 仅作日志与代际校验
- 播放完成事件仍由 `ProcessingState.completed` → `_autoAdvance()` 驱动，与 Navidrome 同一条链
- 切歌前校验下一首 `path` 是否存在，缺失则记日志并跳过，不卡死队列

---

## 10. UI 落点（最小侵入）

1. **设置页 / 服务器页**：新增「本地音乐目录」区块 —— 添加目录、目录列表（名称/曲目数/上次扫描）、启用开关、扫描/重新扫描、删除登记
2. **音源切换**：曲库页顶部现有 LMS / OpenSubsonic 切换扩展为三选一（LMS / OpenSubsonic / 本地音乐）
3. **曲库主界面**：`_loadAlbums` / `_albumTracks` / `_groupTracks` / 搜索 / 字母导航加 `local` 分支，全部读 `LibraryDb("local")`
4. **歌单页**：本地音源显示「本地曲库暂不支持服务端歌单」空态；队列面板照常可用
5. **音质面板**：沿用 `navQualityRows` 同类文案，标注「本地文件 · SoLoud/miniaudio · 共享设备混音，非独占」
6. **i18n**：所有新增文案走 `tr()`，补齐 en / ja / ko 三语，保持 key 集合一致

---

## 11. 测试计划

| 测试文件 | 覆盖内容 |
|---|---|
| `test/local_tags_test.dart` | 构造最小 FLAC / ID3v2 / MP4 / WAV 字节样本，验证标签与 `AudioInfo` 解析、坏文件降级 |
| `test/local_scanner_test.dart` | 临时目录增删改：增量跳过、变更重扫、删除清理、隐藏文件过滤、父子目录去重、取消 |
| `test/local_library_test.dart` | `LibraryDb` 的 `local` 隔离、v1→v2 升级不丢服务器镜像、快照原子替换 |
| `test/local_dispatch_test.dart` | `_isClientStream` 契约与 `NavidromeQueue` 复用、稳定 id 生成规则 |
| `test/ui_smoke_test.dart` | 目录管理入口、三音源切换、本地曲库 UI 与空态 |
| 回归 | `flutter analyze` 零问题、全量测试通过、`main.dart < 6500` 行、打包安装 VM 真机验证 |

---

## 12. 风险与规避

| 风险 | 规避 |
|---|---|
| 沙盒权限变化 | 当前 `app-sandbox=false` 可直接读；若未来开启沙盒，必须改 NSOpenPanel + security-scoped bookmark，否则目录失效 |
| 大曲库扫描卡 UI | 分批让出 isolate + 事务批次提交 + 可取消；进度可见 |
| 播放中文件被移动/删除 | 切歌前校验 `path` 存在，失败跳过并记日志 |
| 音质文案倒退 | 明确标注「共享混音、非独占」，不因「本地」暗示 bit-perfect；与现有 LMS/Navidrome 口径一致 |
| `main.dart` 行数超限 | `main.dart` 只加 part 指令与入口判断；所有 UI 与业务逻辑放 `lib/home_local.dart` |
| 二元音源判断漏改 | 引入 `_isClientStream` 统一语义，并加静态契约测试逐项核对 |

---

## 13. 实施顺序（建议提交粒度）

1. **标签解析 + 单测**（纯 Dart，零外部副作用）
2. **扫描器 + SQLite schema v2 + 目录持久化 + 单测**
3. **音频引擎 `playLocalSong` + `_isClientStream` 分派重构 + 单测**
4. **UI + i18n + 打包安装 VM 真机验证**

每步独立可回滚，不触碰已验证的 LMS `squeezelite` / `-v` 频谱链路。


---

## 14. 实施状态（2027-01-01）

阶段 0 第 1–4 步均已在 `v2` 分支完成，当前改动仍未提交、未推送。

### 已完成
- 标签解析：FLAC、ID3v2.3/2.4、MP4/M4A/ALAC、WAV、AIFF；坏文件降级不丢歌。
- 扫描与存储：目录登记、路径规范化、增量扫描、封面缓存、SQLite schema v2、`server_id="local"` 隔离。
- 播放链路：`playLocalSong()` 复用 SoLoud；local / Navidrome / LMS 三音源分派；客户端队列、seek、音量、频谱、EQ 与自动下一首统一。
- UI 与 i18n：设置页目录管理、三音源菜单、本地专辑/搜索/空态、本地歌单空态、音质边界文案，中英日韩键集合一致。
- 真机发现并修复：切换曲库后旧专辑详情仍 pinned；现在切换时同步清除 `_detailAlbum`、展开轨道、笔记与loading 状态，并新增回归测试。

### 验证结果
- `flutter analyze`：零问题。
- `flutter test`：319 项全部通过。
- `lib/main.dart`：6409 行，满足 `< 6500` 约束。
- 打包：`3.0.4+79`，adhoc 签名与内置核心 hash 校验通过，生成 zip / dmg / SHA256SUMS。
- VM 真机：
  - 登记测试目录后自动扫描：5 首样本（WAV、AIFF、ALAC、FLAC）全部入库，1 张专辑，增量复扫 `skipped: 5, errors: 0`。
  - FLAC 正常播放，6 秒准时完成并自动切歌；连续播放覆盖 ALAC、WAV、AIFF，日志无本地播放失败。
  - 重启后保留本地音源、目录与索引；本地详情切到 OpenSubsonic 后再切回，旧详情清除，本地专辑正确显示。
  - 测试目录登记已通过 UI 删除，临时音频样本已清理，不保留测试配置。
  - 追加修复：删除或停用最后一个本地目录时，同步清空 `songs/albums/artists/genres/sync_meta` 与 `local_files`；最终版重启复核本地索引均为 0。

### 明确边界
当前本地播放仍是 SoLoud 共享设备混音，非独占、非 bit-perfect；该阶段不包含 hog mode、DSD 原生直通或 bit 校验。
