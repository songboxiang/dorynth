part of "main.dart";

// Upgrade / release-management methods split out of the 7k-line home state.
// Part files share the library scope, so all private fields stay accessible
// and every call site keeps working unchanged.
extension _DorynthHomeUpgradeMethods on _DorynthHomeState {
  /// Arm the upgrade page on normal interactive launches. The headless
  /// autoUpdate path calls [_initUpdates] itself, so skip it there to avoid a
  /// double check. Off the critical path: post-frame + unawaited.
  void _armUpgradeInit(bool autoUpdate) {
    if (dorynthHeadless || autoUpdate) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initUpdates());
    });
  }

  /// 升级页初始化：读取当前版本，检查远端版本源。
  Future<void> _initUpdates() async {
    _appCurrent = _readAppVersion();
    _ensureInstaller();
    _reloadCoreVersion();
    _refreshBackups();
    await _checkUpdates();
  }

  /// 升级服务惰性初始化；headless 可用环境变量注入假安装目标。
  UpdateInstaller _ensureInstaller() {
    final existing = _installer;
    if (existing != null) return existing;
    final created = UpdateInstaller(
      appTarget: Platform.environment["DORYNTH_APP_TARGET"],
      coreTarget: Platform.environment["DORYNTH_CORE_TARGET"],
      onLog: _log,
    );
    _installer = created;
    return created;
  }

  /// 用户目录的 manifest 优先于 bundle 内置清单，反映真实已装核心。
  void _reloadCoreVersion() {
    final user = readCoreManifest(userCoreManifestPath());
    final bundledPath =
        CoreRunner.bundledCorePath()?.replaceFirst(
          "/squeezelite",
          "/core-manifest.json",
        ) ??
        "";
    final m = user ?? readCoreManifest(bundledPath);
    if (m == null) {
      _coreCurrent = tr("未知");
      return;
    }
    final v = (m["version"] ?? tr("未知")).toString();
    final rev = m["revision"];
    _coreCurrent = rev == null ? v : "$v r$rev";
  }

  void _refreshBackups() {
    final ins = _ensureInstaller();
    final apps = ins.listBackups(UpdateTrack.app);
    final cores = ins.listBackups(UpdateTrack.core);
    if (!mounted) return;
    setState(() {
      _appBackups = apps;
      _coreBackups = cores;
      if (_appBackupId == null || !apps.any((b) => b.id == _appBackupId)) {
        _appBackupId = apps.isEmpty ? null : apps.first.id;
      }
      if (_coreBackupId == null || !cores.any((b) => b.id == _coreBackupId)) {
        _coreBackupId = cores.isEmpty ? null : cores.first.id;
      }
    });
  }

  Widget _backupSelector(
    List<BackupRecord> backups,
    String? value,
    ValueChanged<String?> onChanged,
  ) {
    final valid = value != null && backups.any((b) => b.id == value)
        ? value
        : null;
    return DropdownButton<String>(
      value: valid,
      hint: Text(tr("选择备份版本")),
      isExpanded: true,
      dropdownColor: DorynthColors.surface,
      style: TextStyle(fontSize: 12, color: DorynthColors.text),
      items: backups.map((b) {
        final when = b.createdAt.length >= 19
            ? b.createdAt.substring(0, 19).replaceFirst("T", " ")
            : b.createdAt;
        return DropdownMenuItem<String>(
          value: b.id,
          child: Text(
            "${b.version} · $when",
            style: TextStyle(fontSize: 12, color: DorynthColors.text),
          ),
        );
      }).toList(),
      onChanged: backups.isEmpty ? null : onChanged,
    );
  }

  String _readAppVersion() {
    // 优先从运行中的 bundle Info.plist 读取；开发态回退到 pubspec 常量。
    final exe = Platform.resolvedExecutable;
    final m = RegExp(r"(.*\.app)/Contents/MacOS/[^/]+$").firstMatch(exe);
    if (m != null) {
      try {
        final plist = File("${m.group(1)}/Contents/Info.plist")
            .readAsStringSync();
        final v = RegExp(
          r"<key>CFBundleShortVersionString</key>\s*<string>([^<]+)</string>",
        ).firstMatch(plist)?.group(1);
        if (v != null && v.isNotEmpty) return v;
      } catch (_) {}
    }
    return "2.3.0";
  }

  Future<void> _checkUpdates() async {
    if (!mounted) return;
    _actionStart(tr("检查版本"));
    setState(() {
      _busy = true;
      _appCheckText = tr("正在检查…");
    });
    String? tag;
    try {
      final atom = await getText(
        "https://github.com/songboxiang/dorynth/releases.atom",
      );
      final v = parseReleaseVersion(atom);
      tag = parseReleaseTag(atom);
      if (!mounted) return;
      final cmp = v == null ? null : compareUpdateVersions(v, _appCurrent);
      final status = v == null
          ? tr("检查失败：未解析到版本")
          : cmp! > 0
          ? tr("发现新版本 {0}", [v])
          : cmp == 0
          ? tr("已是最新版本")
          : tr("远端版本 {0} 落后于本地 {1}（Release 未同步）", [v, _appCurrent]);
      final stamp = DateTime.now().toLocal().toString().substring(11, 19);
      setState(() {
        _appLatest = v ?? tr("未知");
        _appNotes = parseReleaseNotes(atom);
        _appCheckText = tr("{0} · 检查于 {1}", [status, stamp]);
        // Auto-fill canonical release asset URLs when empty, and refresh
        // ones the app filled in earlier so they follow the newest release.
        // Custom (non-canonical) URLs are never overwritten.
        if (tag != null) {
          final urls = appUrlsForTag(tag);
          final zip = _appZipUrl.text.trim();
          if (zip.isEmpty || isManagedReleaseUrl(zip)) {
            _appZipUrl.text = urls.zip;
          }
          final sums = _appSumsUrl.text.trim();
          if (sums.isEmpty || isManagedReleaseUrl(sums)) {
            _appSumsUrl.text = urls.sums;
          }
        }
      });
      _log("主体最新版本：${v ?? '未知'}（$status）");
    } catch (e) {
      _log("主体版本检查失败 ${e.toString().split("\n").first}");
      if (mounted) {
        setState(() {
          _appLatest = tr("检查失败");
          _appCheckText = tr("检查失败：网络或源不可用");
        });
      }
    }
    try {
      final rss = await getText(
        "https://sourceforge.net/projects/lmsclients/rss?path=/squeezelite/osx/m1",
      );
      final asset = parseCoreRss(rss);
      if (!mounted) return;
      setState(() => _coreAsset = asset);
      _log(
        tr("核心最新版本：{0} {1}", [
          asset?.displayVersion ?? tr("未知"),
          asset != null && asset.md5.isNotEmpty ? tr("md5 可用") : tr("md5 缺失"),
        ]),
      );
    } catch (e) {
      _log("核心版本检查失败 ${e.toString().split("\n").first}");
    }
    if (mounted) {
      setState(() => _busy = false);
      final ok = _appLatest != tr("检查失败") && _appLatest != tr("未知");
      if (ok) {
        _actionDone(tr("检查版本"));
      } else {
        _actionFail(tr("检查版本"), _appCheckText);
      }
    }
  }

  Future<void> _verifyAppDownload() async {
    final zipUrl = _appZipUrl.text.trim();
    final sumsUrl = _appSumsUrl.text.trim();
    if (zipUrl.isEmpty) {
      _actionFail(tr("下载并校验主体"), tr("请填写主体 zip 下载地址"));
      return;
    }
    _actionStart(tr("下载并校验主体"));
    setState(() {
      _busy = true;
      _appVerify = null;
    });
    _log("主体下载校验：$zipUrl");
    final r = await verifyAppArchive(
      zipUrl: zipUrl,
      sumsUrl: sumsUrl.isEmpty ? null : sumsUrl,
      onLog: _log,
    );
    if (!mounted) return;
    setState(() {
      _appVerify = r;
      _busy = false;
    });
    if (r.ok) {
      _actionDone(tr("下载并校验主体"));
    } else {
      _actionFail(tr("下载并校验主体"), "${r.stage}：${r.detail}");
    }
    _log("主体校验${r.ok ? '通过' : '失败'}（${r.stage}）：${r.detail}");
  }

  Future<void> _verifyCoreDownload() async {
    final asset = _coreAsset;
    if (asset == null) {
      _actionFail(tr("下载并校验核心"), tr("请先检查更新以获取核心下载地址"));
      return;
    }
    _actionStart(tr("下载并校验核心"));
    setState(() {
      _busy = true;
      _coreVerify = null;
    });
    _log("核心下载校验：${asset.filename}");
    // extractBinary is required: without it binaryPath stays empty and the
    // "install core" gate can never open, even after a successful verify.
    final r = await verifyCoreArchive(
      release: asset,
      extractBinary: true,
      onLog: _log,
    );
    if (!mounted) return;
    setState(() {
      _coreVerify = r;
      _busy = false;
    });
    if (r.ok) {
      _actionDone(tr("下载并校验核心"));
    } else {
      _actionFail(tr("下载并校验核心"), "${r.stage}：${r.detail}");
    }
    _log("核心校验${r.ok ? '通过' : '失败'}（${r.stage}）：${r.detail}");
  }

  Future<void> _installApp() async {
    final v = _appVerify;
    if (v == null || !v.ok) {
      _actionFail(tr("安装替换主体"), tr("请先下载并校验主体，再执行替换"));
      return;
    }
    _actionStart(tr("安装替换主体"));
    if (mounted) setState(() => _busy = true);
    final r = await _ensureInstaller().installApp(
      zipPath: v.path,
      expectedSha: v.sha256,
    );
    if (!mounted) return;
    setState(() {
      _appInstall = r;
      _busy = false;
    });
    if (r.ok) {
      _actionDone(tr("安装替换主体"));
    } else {
      _actionFail(tr("安装替换主体"), "${r.stage}：${r.detail}");
    }
    _refreshBackups();
    _log("主体替换${r.ok ? '成功' : '失败'}（${r.stage}）：${r.detail}");
  }

  Future<void> _installCore() async {
    final v = _coreVerify;
    final asset = _coreAsset;
    if (v == null || !v.ok || v.binaryPath.isEmpty || asset == null) {
      _actionFail(tr("安装替换核心"), tr("请先下载并校验核心，再执行替换"));
      return;
    }
    _actionStart(tr("安装替换核心"));
    final wasRunning = _runner?.isRunning ?? false;
    if (wasRunning) await _stopCore();
    if (mounted) setState(() => _busy = true);
    late final InstallResult r;
    try {
      r = await _ensureInstaller().installCore(
        verification: v,
        version: asset.version,
        revision: asset.revision,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (wasRunning && r.ok && _target != null) await _startCore(_target!);
    if (!mounted) return;
    setState(() => _coreInstall = r);
    if (r.ok) {
      _actionDone(tr("安装替换核心"));
    } else {
      _actionFail(tr("安装替换核心"), "${r.stage}：${r.detail}");
    }
    _reloadCoreVersion();
    _refreshBackups();
    _log("核心替换${r.ok ? '成功' : '失败'}（${r.stage}）：${r.detail}");
  }

  Future<void> _rollbackApp() async {
    final id = _appBackupId;
    if (id == null) {
      _log("没有可回滚的主体备份");
      return;
    }
    if (mounted) setState(() => _busy = true);
    final r = await _ensureInstaller().rollback(
      track: UpdateTrack.app,
      backupId: id,
    );
    if (!mounted) return;
    setState(() {
      _appInstall = r;
      _busy = false;
    });
    _refreshBackups();
    _log("主体回滚${r.ok ? '成功' : '失败'}（${r.stage}）：${r.detail}");
  }

  Future<void> _rollbackCore() async {
    final id = _coreBackupId;
    if (id == null) {
      _log("没有可回滚的核心备份");
      return;
    }
    final wasRunning = _runner?.isRunning ?? false;
    if (wasRunning) await _stopCore();
    if (mounted) setState(() => _busy = true);
    late final InstallResult r;
    try {
      r = await _ensureInstaller().rollback(
        track: UpdateTrack.core,
        backupId: id,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (wasRunning && r.ok && _target != null) await _startCore(_target!);
    if (!mounted) return;
    setState(() => _coreInstall = r);
    _reloadCoreVersion();
    _refreshBackups();
    _log("核心回滚${r.ok ? '成功' : '失败'}（${r.stage}）：${r.detail}");
  }
}

/// 意愿收集入口所用的外部链接。
///
/// 这些是"验证用户与付费意愿"的落点，全部为只读外链，不锁任何现有功能：
/// - 投票帖：需求验证，决定第一个 Pro 功能；
/// - 反馈：GitHub Issues；
/// - 支持项目：赞助/购买链接的占位，Sponsors 开通后改 [kSupportUrl] 一处即可。
class DorynthSupportLinks {
  static const vote = "https://github.com/songboxiang/dorynth/issues/1";
  static const feedback =
      "https://github.com/songboxiang/dorynth/issues/new/choose";
  static const repository = "https://github.com/songboxiang/dorynth";

  /// 默认指向仓库 README 的支持章节。申请到 GitHub Sponsors 后，把这里
  /// 改成 https://github.com/sponsors/songboxiang 即可，无需改其它代码。
  static const kSupportUrl = "https://github.com/songboxiang/dorynth#支持项目";
}

extension _DorynthHomeSupportMethods on _DorynthHomeState {
  /// 用 macOS 原生 `open` 打开外链，不引入 url_launcher 依赖。
  Future<void> _openSupportLink(String url) async {
    try {
      final r = await Process.run("open", [url]);
      if (r.exitCode != 0) {
        _log("打开链接失败：$url");
      }
    } catch (e) {
      _log("打开链接失败：${e.toString().split("\n").first}");
    }
  }

  /// 关于页底部的"支持与反馈"入口：投票、反馈、支持项目。
  /// 克制呈现，只在关于页内，不做 app 内弹窗、不打断使用。
  List<Widget> _supportWidgets() {
    final row = TextStyle(
      fontSize: 12,
      height: 1.5,
      color: DorynthColors.text2,
    );
    Widget link(IconData icon, String label, String url) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        onTap: () => unawaited(_openSupportLink(url)),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 15, color: DorynthColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(tr(label), style: row)),
            Icon(Icons.open_in_new, size: 13, color: DorynthColors.text3),
          ],
        ),
      ),
    );
    return <Widget>[
      Divider(height: 28),
      Text(tr("支持与反馈"), style: DorynthType.displayOf(15)),
      const SizedBox(height: 6),
      Text(tr("Dorynth 现有功能永久免费。我们正在通过投票决定下一个 Pro 功能，欢迎参与。"), style: row),
      const SizedBox(height: 10),
      link(
        Icons.how_to_vote_outlined,
        "投票：下一个 Pro 功能",
        DorynthSupportLinks.vote,
      ),
      link(
        Icons.bug_report_outlined,
        "反馈问题 / 提需求",
        DorynthSupportLinks.feedback,
      ),
      link(Icons.favorite_border, "支持项目", DorynthSupportLinks.kSupportUrl),
      const Divider(height: 28),
    ];
  }
}
