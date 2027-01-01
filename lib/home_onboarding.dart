part of "main.dart";

/// Result handed back to [_DorynthHomeState._finishOnboarding] when the
/// first-run wizard completes.
class OnboardingOutcome {
  const OnboardingOutcome({
    required this.locale,
    required this.library,
    this.lmsHost = "",
    this.lmsPort = "",
    this.lmsSlimPort = "",
    this.lmsUser = "",
    this.lmsPassword = "",
    this.navHost = "",
    this.navUser = "",
    this.navPassword = "",
    this.localPath = "",
  });

  final AppLocale locale;
  final String library; // "lms" | "navidrome" | "local"
  final String lmsHost;
  final String lmsPort;
  final String lmsSlimPort;
  final String lmsUser;
  final String lmsPassword;
  final String navHost;
  final String navUser;
  final String navPassword;
  final String localPath;
}

/// First-run wizard shown on a fresh install: language selection followed by
/// a library setup step (LMS / OpenSubsonic / local music). Skippable — the
/// user can always configure everything later in Settings.
class DorynthOnboarding extends StatefulWidget {
  const DorynthOnboarding({super.key, required this.onFinished});

  final void Function(OnboardingOutcome result) onFinished;

  @override
  State<DorynthOnboarding> createState() => _DorynthOnboardingState();
}

class _DorynthOnboardingState extends State<DorynthOnboarding> {
  static const _libraryChoices = <String, (IconData, String)>{
    "lms": (Icons.dns_outlined, "连接你的 Lyrion / Logitech Media Server"),
    "navidrome": (Icons.cloud_outlined, "连接 Navidrome / OpenSubsonic 服务器"),
    "local": (Icons.library_music_outlined, "索引本机音乐文件"),
  };

  int _step = 0; // 0 language, 1 library, 2 credentials
  AppLocale _locale = AppLocale.zh;
  String? _choice;

  final _lmsHost = TextEditingController();
  final _lmsPort = TextEditingController(text: "9000");
  final _lmsSlim = TextEditingController(text: "3483");
  final _lmsUser = TextEditingController();
  final _lmsPass = TextEditingController();
  final _navHost = TextEditingController();
  final _navUser = TextEditingController();
  final _navPass = TextEditingController();

  bool _testing = false;
  String? _testResult; // null = not tested; message otherwise
  bool _testOk = false;
  String _localPath = "";

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _lmsHost,
      _lmsPort,
      _lmsSlim,
      _lmsUser,
      _lmsPass,
      _navHost,
      _navUser,
      _navPass,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ UI helpers
  InputDecoration _box(String label) => InputDecoration(
    labelText: tr(label),
    filled: true,
    fillColor: DorynthColors.surface2,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: DorynthColors.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: DorynthColors.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: DorynthColors.primary),
    ),
  );

  Widget _title(String text) =>
      Text(tr(text), style: DorynthType.displayOf(22));

  Widget _subtitle(String text) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      tr(text),
      style: DorynthType.displayOf(13).copyWith(color: DorynthColors.text2),
    ),
  );

  Widget _stepDots() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          for (var i = 0; i < 3; i++)
            Container(
              width: i == _step ? 22 : 8,
              height: 8,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: i == _step ? DorynthColors.primary : DorynthColors.line,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card({
    required Widget child,
    required VoidCallback onTap,
    required bool selected,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: DorynthColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? DorynthColors.primary : DorynthColors.line,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: child,
      ),
    );
  }

  // ------------------------------------------------------------- step 0
  Widget _languagePage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _title("欢迎使用 Dorynth"),
        _subtitle("本向导将帮助你选择界面语言并配置第一个音乐曲库。"),
        Padding(
          padding: const EdgeInsets.only(top: 28, bottom: 10),
          child: Text(tr("选择界面语言"), style: DorynthType.displayOf(15)),
        ),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          childAspectRatio: 3.4,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          physics: const NeverScrollableScrollPhysics(),
          children: <Widget>[
            for (final l in AppLocale.values)
              _card(
                selected: _locale == l,
                onTap: () {
                  setState(() => _locale = l);
                  appLocaleNotifier.value = l; // applies immediately
                },
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(l.nativeName, style: DorynthType.displayOf(15)),
                      Text(
                        l.code,
                        style: DorynthType.displayOf(11)
                            .copyWith(color: DorynthColors.text3),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            tr("语言随时可以在设置中更改。"),
            style: DorynthType.displayOf(12)
                .copyWith(color: DorynthColors.text3),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------- step 1
  Widget _libraryPage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _title("选择要使用的音乐曲库"),
        _subtitle("曲库可以在设置中随时添加或切换。"),
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 10),
          child: Column(
            children: <Widget>[
              for (final entry in _libraryChoices.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _card(
                    selected: _choice == entry.key,
                    onTap: () {
                      setState(() {
                        _choice = entry.key;
                        _testResult = null;
                      });
                    },
                    child: Row(
                      children: <Widget>[
                        Icon(
                          entry.value.$1,
                          size: 30,
                          color: _choice == entry.key
                              ? DorynthColors.primary
                              : DorynthColors.text3,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                _libraryTitle(entry.key),
                                style: DorynthType.displayOf(15),
                              ),
                              Text(
                                tr(entry.value.$2),
                                style: DorynthType.displayOf(12)
                                    .copyWith(color: DorynthColors.text2),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _libraryTitle(String id) => switch (id) {
    "lms" => "LMS",
    "navidrome" => "Navidrome / OpenSubsonic",
    _ => tr("本地音乐"),
  };

  // ------------------------------------------------------------- step 2
  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      if (_choice == "lms") {
        if (_lmsHost.text.trim().isEmpty) {
          setState(() {
            _testOk = false;
            _testResult = tr("请先填写服务器地址");
          });
          return;
        }
        final info = await probeLms(
          LmsTarget(
            host: _lmsHost.text.trim(),
            port: int.tryParse(_lmsPort.text.trim()) ?? 9000,
            slimPort: int.tryParse(_lmsSlim.text.trim()) ?? 3483,
            user: _lmsUser.text.trim().isEmpty ? null : _lmsUser.text.trim(),
            pass: _lmsPass.text.isEmpty ? null : _lmsPass.text,
          ),
          onError: (_) {},
        );
        setState(() {
          _testOk = info.reachable;
          _testResult = info.reachable
              ? tr("连接成功 · {0}", [
                  info.version.isEmpty ? tr("版本未知") : info.version,
                ])
              : tr("连接失败 · {0}", [info.statusText]);
        });
      } else if (_choice == "navidrome") {
        if (_navHost.text.trim().isEmpty) {
          setState(() {
            _testOk = false;
            _testResult = tr("请先填写服务器地址");
          });
          return;
        }
        final info = await probeNavidrome(
          NavidromeTarget(
            host: _navHost.text.trim(),
            auth: SubsonicAuth(
              user: _navUser.text.trim(),
              password: _navPass.text,
              salt: DateTime.now().microsecondsSinceEpoch.toString(),
            ),
          ),
          onError: (_) {},
        );
        setState(() {
          _testOk = info.reachable;
          _testResult = info.reachable
              ? tr("连接成功 · {0}", [
                  info.version.isEmpty ? tr("版本未知") : info.version,
                ])
              : tr("连接失败 · {0}", [info.statusText]);
        });
      }
    } catch (e) {
      setState(() {
        _testOk = false;
        _testResult = tr("连接失败 · {0}", [e.toString().split("\n").first]);
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _pickLocalFolder() async {
    try {
      final path = await getDirectoryPath();
      if (path == null || path.trim().isEmpty) return;
      setState(() => _localPath = path);
    } catch (_) {
      // The picker is best-effort; the user can still finish without it.
    }
  }

  Widget _credentialsPage() {
    final children = <Widget>[];
    if (_choice == "lms") {
      children.addAll(<Widget>[
        TextField(controller: _lmsHost, decoration: _box("主机（IP 或域名）")),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _lmsPort,
                keyboardType: TextInputType.number,
                decoration: _box("端口"),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _lmsSlim,
                keyboardType: TextInputType.number,
                decoration: _box("SLIM 端口"),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(controller: _lmsUser, decoration: _box("用户名")),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _lmsPass,
                obscureText: true,
                decoration: _box("密码"),
              ),
            ),
          ],
        ),
      ]);
    } else if (_choice == "navidrome") {
      children.addAll(<Widget>[
        TextField(controller: _navHost, decoration: _box("主机（IP 或域名）")),
        const SizedBox(height: 12),
        TextField(controller: _navUser, decoration: _box("用户名")),
        const SizedBox(height: 12),
        TextField(
          controller: _navPass,
          obscureText: true,
          decoration: _box("密码"),
        ),
      ]);
    } else {
      children.add(
        OutlinedButton.icon(
          onPressed: _pickLocalFolder,
          icon: const Icon(Icons.folder_open, size: 18),
          label: Text(tr("选择目录")),
        ),
      );
      if (_localPath.isNotEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              tr("已选择目录：{0}", [_localPath]),
              style: DorynthType.displayOf(12)
                  .copyWith(color: DorynthColors.text2),
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _title(_libraryTitle(_choice ?? "lms")),
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Column(children: children),
        ),
        if (_choice != "local") ...<Widget>[
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              OutlinedButton(
                onPressed: _testing ? null : _testConnection,
                child: Text(_testing ? tr("正在测试连接…") : tr("测试连接")),
              ),
              if (_testResult != null) ...<Widget>[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _testResult!,
                    style: DorynthType.displayOf(12).copyWith(
                      color: _testOk
                          ? DorynthColors.primary
                          : const Color(0xFFE07A6C),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  // ------------------------------------------------------------ footer
  Widget _footer() {
    final canFinish =
        _step == 0 ||
        _step == 1 ||
        _choice == "local" ||
        _lmsHost.text.trim().isNotEmpty ||
        _navHost.text.trim().isNotEmpty;
    return Row(
      children: <Widget>[
        if (_step == 1)
          TextButton(
            onPressed: () => _finish("lms", skip: true),
            child: Text(
              tr("先跳过，直接进入"),
              style: DorynthType.displayOf(13)
                  .copyWith(color: DorynthColors.text3),
            ),
          ),
        const Spacer(),
        if (_step > 0)
          TextButton(
            onPressed: () => setState(() {
              _step--;
              _testResult = null;
            }),
            child: Text(tr("上一步")),
          ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: canFinish
              ? () {
                  if (_step == 0) {
                    setState(() => _step = 1);
                  } else if (_step == 1) {
                    if (_choice != null) {
                      setState(() {
                        _step = 2;
                        _testResult = null;
                      });
                    } else {
                      // No library picked: enter with defaults (LMS).
                      _finish("lms", skip: true);
                    }
                  } else {
                    _finish(_choice ?? "lms");
                  }
                }
              : null,
          child: Text(_step == 2 ? tr("完成设置") : tr("下一步")),
        ),
      ],
    );
  }

  void _finish(String library, {bool skip = false}) {
    final skipLocal = skip;
    widget.onFinished(
      OnboardingOutcome(
        locale: _locale,
        library: library,
        lmsHost: skipLocal ? "" : _lmsHost.text.trim(),
        lmsPort: _lmsPort.text.trim(),
        lmsSlimPort: _lmsSlim.text.trim(),
        lmsUser: skipLocal ? "" : _lmsUser.text.trim(),
        lmsPassword: skipLocal ? "" : _lmsPass.text,
        navHost: skipLocal ? "" : _navHost.text.trim(),
        navUser: skipLocal ? "" : _navUser.text.trim(),
        navPassword: skipLocal ? "" : _navPass.text,
        localPath: library == "local" ? _localPath : "",
      ),
    );
  }

  // -------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DorynthColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: ValueListenableBuilder<AppLocale>(
                valueListenable: appLocaleNotifier,
                builder: (context, _, __) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: 28),
                    Padding(
                      padding: const EdgeInsets.only(left: 86),
                      child: Row(
                        children: <Widget>[
                          const DorynthBrandMark(size: 22, active: false),
                          const SizedBox(width: 10),
                          Text("DORYNTH", style: DorynthType.wordmark),
                        ],
                      ),
                    ),
                    _stepDots(),
                    Expanded(
                      child: SingleChildScrollView(
                        child: switch (_step) {
                          0 => _languagePage(),
                          1 => _libraryPage(),
                          _ => _credentialsPage(),
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 24),
                      child: _footer(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
