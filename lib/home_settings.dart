part of "main.dart";

// Settings screen reorganized as a macOS-style list-detail page (Phase 2).
// Four groups on the left rail; each entry renders its own scrollable detail
// page. Legacy `initialTab` indexes (0-5) from old callers are remapped.

class _SettingsNavItem {
  const _SettingsNavItem(
    this.label,
    this.icon,
    this.build, {
    this.subtitle = "",
    this.onTap,
  });

  final String label;
  final IconData icon;
  final List<Widget> Function() build;
  final String subtitle;
  final VoidCallback? onTap;
}

extension _DorynthHomeSettingsMethods on _DorynthHomeState {
  static const List<(String, List<int>)> _settingsNavGroups =
      <(String, List<int>)>[
        ("服务器与曲库", <int>[0, 1, 2, 3]),
        ("播放与音质", <int>[4, 5, 6]),
        ("外观", <int>[7, 8]),
        ("通用", <int>[9, 10, 11, 12]),
      ];

  int _remapLegacyTab(int tab) {
    const map = <int>[0, 4, 6, 9, 7, 10];
    if (tab < 0 || tab >= map.length) return 0;
    return map[tab];
  }

  List<_SettingsNavItem> _settingsNavItemList() => <_SettingsNavItem>[
    _SettingsNavItem(
      tr("LMS 服务器"),
      Icons.dns_outlined,
      _lmsServerPageWidgets,
      subtitle: tr("服务器列表、连接与核心状态。"),
    ),
    _SettingsNavItem(
      tr("OpenSubsonic 服务器"),
      Icons.cloud_outlined,
      _subsonicServerPageWidgets,
      subtitle: tr("Navidrome 等 Subsonic 兼容服务器。"),
    ),
    _SettingsNavItem(
      tr("本地音乐目录"),
      Icons.folder_open_outlined,
      _localLibraryPageWidgets,
      subtitle: tr("登记本地文件夹并扫描入库。"),
    ),
    _SettingsNavItem(
      tr("多房间同步"),
      Icons.speaker_group_outlined,
      _multiroomPageWidgets,
      subtitle: tr("LMS 播放器同步组管理。"),
    ),
    _SettingsNavItem(
      tr("输出设备"),
      Icons.speaker_outlined,
      _outputPageWidgets,
      subtitle: tr("LMS 与 Navidrome 的输出设备与核心参数。"),
    ),
    _SettingsNavItem(
      tr("DSP 与均衡器"),
      Icons.graphic_eq_outlined,
      _dspPageWidgets,
      subtitle: tr("频谱、均衡器与采样率重建。"),
    ),
    _SettingsNavItem(
      tr("音频缓存"),
      Icons.storage_outlined,
      _cachePageWidgets,
      subtitle: tr("缓存容量、过期与预缓存。"),
    ),
    _SettingsNavItem(
      tr("皮肤"),
      Icons.palette_outlined,
      _skinPageWidgets,
      subtitle: tr("内置皮肤即时切换。"),
    ),
    _SettingsNavItem(
      tr("界面语言"),
      Icons.translate,
      _languagePageWidgets,
      subtitle: tr("切换界面语言。"),
    ),
    _SettingsNavItem(
      tr("关于与升级"),
      Icons.info_outline,
      _aboutPageWidgets,
      subtitle: tr("版本信息、检查更新与手动升级。"),
    ),
    _SettingsNavItem(
      tr("使用手册"),
      Icons.menu_book_outlined,
      _helpPageWidgets,
      subtitle: tr("连接服务器到日常播放的指南。"),
    ),
    _SettingsNavItem(
      tr("歌词服务器"),
      Icons.lyrics,
      _lyricsPageWidgets,
      subtitle: tr("自定义歌词内容源。"),
    ),
    _SettingsNavItem(
      tr("运行日志"),
      Icons.article_outlined,
      _logPageWidgets,
      subtitle: tr("查看连接、刮削与升级日志。"),
      onTap: () => _settingsScaffoldKey.currentState?.openEndDrawer(),
    ),
  ];

  Widget _settingsScreen({int initialTab = 0, int? initialNav}) {
    _settingsNavIndex = initialNav ?? _remapLegacyTab(initialTab);
    return ValueListenableBuilder<AppLocale>(
      valueListenable: appLocaleNotifier,
      builder: (context, locale, _) => ValueListenableBuilder<int>(
        valueListenable: _settingsRevision,
        builder: (context, revision, _) => _settingsScreenBody(),
      ),
    );
  }

  Widget _settingsScreenBody() {
    final items = _settingsNavItemList();
    if (_settingsNavIndex < 0 || _settingsNavIndex >= items.length) {
      _settingsNavIndex = 0;
    }
    final item = items[_settingsNavIndex];
    return Scaffold(
      key: _settingsScaffoldKey,
      appBar: AppBar(
        leadingWidth: 92,
        leading: dorynthBackLeading(),
        titleSpacing: 0,
        title: Text(tr("设置"), style: DorynthType.displayOf(17)),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.article_outlined),
            tooltip: tr("日志"),
            onPressed: () => _settingsScaffoldKey.currentState?.openEndDrawer(),
          ),
        ],
      ),
      endDrawer: _logDrawer(),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            width: 208,
            color: DorynthColors.surface,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SizedBox(height: 8),
                  for (final group in _settingsNavGroups) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 12, 4),
                      child: Text(
                        tr(group.$1),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: DorynthColors.text3,
                        ),
                      ),
                    ),
                    for (final idx in group.$2)
                      _settingsNavTile(items[idx], idx),
                  ],
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
          Container(width: 1, color: DorynthColors.line),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(item.label, style: DorynthType.displayOf(20)),
                      if (item.subtitle.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          item.subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: DorynthColors.text3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: DorynthColors.line),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: item.build(),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingsNavTile(_SettingsNavItem item, int index) {
    final selected = _settingsNavIndex == index && item.onTap == null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: selected ? DorynthColors.surface2 : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap:
              item.onTap ??
              () {
                setState(() => _settingsNavIndex = index);
                _settingsRevision.value++;
              },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: <Widget>[
                Icon(
                  item.icon,
                  size: 17,
                  color: selected ? DorynthColors.primary : DorynthColors.text2,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 13,
                      color: selected
                          ? DorynthColors.primary
                          : DorynthColors.text,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _advancedFold(
    bool open,
    void Function() toggle,
    List<Widget> children,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          onTap: toggle,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: <Widget>[
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  size: 17,
                  color: DorynthColors.text2,
                ),
                const SizedBox(width: 6),
                Text(
                  tr("高级参数"),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: DorynthColors.text2,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                  size: 14,
                  color: DorynthColors.text3,
                ),
              ],
            ),
          ),
        ),
        if (open) ...<Widget>[
          Text(
            tr("以下参数影响底层音频链路，保持默认值即可获得推荐音质。"),
            style: TextStyle(fontSize: 11, color: DorynthColors.text3),
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ],
    );
  }

  // ---- 服务器与曲库 ----

  List<Widget> _lmsServerPageWidgets() {
    return <Widget>[
      ..._lmsServerListWidgets(),
      const Divider(height: 28),
      ..._lmsConnectionWidgets(),
      const Divider(height: 28),
      _statusRow(tr("LMS 版本"), _lmsVersion),
      _statusRow(tr("播放器数量"), _playerCount < 0 ? "-" : "$_playerCount"),
      _statusRow(tr("核心状态"), _coreStatus),
      _statusRow(
        tr("当前曲库"),
        _activeLibrary == "lms"
            ? "LMS"
            : (_activeLibrary == "local"
                  ? "本地音乐"
                  : "OpenSubsonic · $_currentServerName"),
      ),
      if (_busy) const SizedBox(height: 10),
      if (_busy) const LinearProgressIndicator(minHeight: 2),
    ];
  }

  List<Widget> _lmsServerListWidgets() {
    final items = <Widget>[
      Text(tr("LMS 音乐服务器"), style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
    ];
    for (final lms in _settings.lmsServers) {
      final active = _settings.activeLmsId == lms.id && _activeLibrary == "lms";
      items.add(
        Card(
          child: ListTile(
            selected:
                _selectedServerKey == "lms" && _settings.activeLmsId == lms.id,
            leading: Icon(Icons.dns_outlined),
            title: Text(lms.name),
            subtitle: Text(
              lms.host.isEmpty
                  ? tr("未设置地址")
                  : "${lms.host}:${lms.port} · ${active ? _lmsVersion : "未选中"}",
            ),
            trailing: Wrap(
              spacing: 4,
              children: <Widget>[
                if (active)
                  Icon(Icons.check_circle, color: Colors.indigo)
                else
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_switchLmsServer(lms.id)),
                    child: Text(tr("切换")),
                  ),
                TextButton(
                  onPressed: () =>
                      unawaited(_showServerEditor(editKey: "lms:${lms.id}")),
                  child: Text(tr("修改")),
                ),
                IconButton(
                  tooltip: tr("删除服务器"),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _settings.lmsServers.length <= 1
                      ? null
                      : () => unawaited(_deleteLmsServer(lms.id)),
                ),
              ],
            ),
          ),
        ),
      );
    }
    items.add(
      OutlinedButton.icon(
        onPressed: () => unawaited(_showServerEditor()),
        icon: Icon(Icons.add),
        label: Text(tr("添加服务器")),
      ),
    );
    return items;
  }

  List<Widget> _subsonicServerPageWidgets() {
    return <Widget>[
      ..._subsonicServerListWidgets(),
      const Divider(height: 28),
      ..._navConnectionWidgets(),
      const Divider(height: 28),
      _statusRow(tr("OpenSubsonic 状态"), _navStatusText),
    ];
  }

  List<Widget> _subsonicServerListWidgets() {
    final items = <Widget>[
      Text(
        tr("Subsonic REST 服务器"),
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 6),
    ];
    for (final server in _settings.servers) {
      final active =
          _settings.activeServerId == server.id &&
          _activeLibrary == "navidrome";
      items.add(
        Card(
          child: ListTile(
            selected: _selectedServerKey == server.id,
            leading: Icon(Icons.cloud_outlined),
            title: Text(server.name),
            subtitle: Text(
              server.host.isEmpty && server.externalHost.isEmpty
                  ? tr("未设置地址")
                  : "${server.host}${server.externalHost.isNotEmpty ? " → ${server.externalHost}" : ""} · ${server.id == _settings.activeServerId ? _navStatusText : "未选中"}",
            ),
            trailing: Wrap(
              spacing: 4,
              children: <Widget>[
                if (active)
                  Icon(Icons.check_circle, color: Colors.indigo)
                else
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_switchServer(server.id)),
                    child: Text(tr("切换")),
                  ),
                TextButton(
                  onPressed: () => unawaited(
                    _showServerEditor(editKey: "subsonic:${server.id}"),
                  ),
                  child: Text(tr("修改")),
                ),
                IconButton(
                  tooltip: tr("删除服务器"),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _settings.servers.length <= 1
                      ? null
                      : () => unawaited(_deleteServer(server.id)),
                ),
              ],
            ),
          ),
        ),
      );
    }
    items.add(
      OutlinedButton.icon(
        onPressed: () => unawaited(_showServerEditor()),
        icon: Icon(Icons.add),
        label: Text(tr("添加服务器")),
      ),
    );
    return items;
  }

  List<Widget> _lmsConnectionWidgets() {
    return <Widget>[
      _actionFeedbackWidget(),
      _field(tr("服务器名称"), _lmsNameCtrl),
      _field(tr("主机"), _host),
      _field(tr("JSON-RPC 端口"), _port),
      _field(tr("用户名（可留空，用配置文件）"), _user),
      _field(tr("密码"), _pass, obscure: true),
      _advancedFold(
        _lmsConnAdvancedOpen,
        () {
          setState(() => _lmsConnAdvancedOpen = !_lmsConnAdvancedOpen);
          _settingsRevision.value++;
        },
        <Widget>[
          _field(tr("slimproto 端口"), _slim),
          _field(tr("旧配置路径（只读导入）"), _lmsCreds),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          ElevatedButton.icon(
            onPressed: _busy ? null : _importLmsCreds,
            icon: Icon(Icons.file_open_outlined),
            label: Text(tr("导入凭证")),
          ),
          ElevatedButton.icon(
            onPressed: _busy ? null : () => unawaited(_connect()),
            icon: Icon(Icons.link),
            label: Text(tr("连接并自动拉起核心")),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => unawaited(_stopCore()),
            icon: Icon(Icons.stop_circle_outlined),
            label: Text(tr("停止核心")),
          ),
          OutlinedButton.icon(
            onPressed: () => unawaited(_saveSettings()),
            icon: Icon(Icons.save),
            label: Text(tr("保存配置")),
          ),
        ],
      ),
    ];
  }

  List<Widget> _navConnectionWidgets() {
    return <Widget>[
      Text(tr("服务器配置"), style: TextStyle(fontWeight: FontWeight.bold)),
      SizedBox(height: 6),
      _field(tr("服务器名称"), _navName),
      _field(tr("内网地址（IP:端口）"), _navHost),
      _field(tr("外网地址（域名，可选）"), _navExternalHost),
      _field(tr("账号"), _navUser),
      _field(tr("密码"), _navPass, obscure: true),
      _field(tr("凭证路径（账号密码为空时读取）"), _navCreds),
      SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: <Widget>[
          ElevatedButton.icon(
            onPressed: _busy ? null : () => unawaited(_testNavConnection()),
            icon: Icon(Icons.link),
            label: Text(tr("测试连接")),
          ),
          OutlinedButton.icon(
            onPressed: () => unawaited(_saveSettings()),
            icon: Icon(Icons.save),
            label: Text(tr("保存配置")),
          ),
        ],
      ),
      SizedBox(height: 8),
      Text(
        _navStatusText,
        style: TextStyle(
          color: _navConnected ? Colors.green.shade700 : Colors.grey.shade700,
        ),
      ),
    ];
  }

  List<Widget> _localLibraryPageWidgets() {
    return <Widget>[..._localRootWidgets()];
  }

  List<Widget> _multiroomPageWidgets() {
    return <Widget>[_multiroomSyncWidget()];
  }

  // ---- 播放与音质 ----

  List<Widget> _outputPageWidgets() {
    return <Widget>[
      ..._lmsOutputWidgets(),
      const Divider(height: 28),
      ..._navOutputWidgets(),
    ];
  }

  List<Widget> _lmsOutputWidgets() {
    void markCustom() {
      if (_coreParams.profile != "custom") {
        _coreParams = _coreParams.copyWith(profile: "custom");
      }
    }

    return <Widget>[
      Text("LMS · squeezelite", style: DorynthType.displayOf(14)),
      const SizedBox(height: 6),
      _statusRow(tr("核心状态"), _coreStatus),
      _statusRow(tr("独占输出"), lmsOutputModeLabel(_coreParams)),
      Text(
        lmsExclusiveBoundary,
        style: TextStyle(fontSize: 11, color: DorynthColors.text3, height: 1.5),
      ),
      const SizedBox(height: 4),
      Builder(
        builder: (ctx) => OutlinedButton.icon(
          onPressed: () {
            _runAudioDiagnostic();
            Navigator.of(ctx).push(
              MaterialPageRoute<void>(builder: (_) => _audioDiagnosticScreen()),
            );
          },
          icon: Icon(Icons.graphic_eq_outlined, size: 16),
          label: Text(tr("验证输出链路")),
        ),
      ),
      Wrap(
        spacing: 8,
        children: <Widget>[
          ElevatedButton.icon(
            onPressed: () => unawaited(_scanOutputDevices()),
            icon: Icon(Icons.radar),
            label: Text(tr("扫描设备")),
          ),
        ],
      ),
      if (_deviceOptions.isEmpty)
        Text(
          tr("尚未扫描。上一次使用的设备会自动作为默认值；点「扫描设备」列出可用输出。"),
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      DropdownButtonFormField<String>(
        initialValue: _deviceOptions.any((d) => d.name == _coreParams.device)
            ? _coreParams.device
            : null,
        hint: Text(tr("选择输出设备（-o）")),
        isExpanded: true,
        dropdownColor: DorynthColors.surface,
        style: TextStyle(fontSize: 12, color: DorynthColors.text),
        items: _deviceOptions
            .map(
              (d) => DropdownMenuItem<String>(
                value: d.name,
                child: Text(
                  d.name,
                  style: TextStyle(fontSize: 12, color: DorynthColors.text),
                ),
              ),
            )
            .toList(),
        onChanged: _deviceOptions.isEmpty
            ? null
            : (v) {
                if (v == null) return;
                setState(
                  () => _coreParams = _coreParams.copyWith(
                    device: v,
                    deviceName: v,
                    profile: "custom",
                  ),
                );
              },
      ),
      _helpText("device"),
      _field(
        tr("设备显示名称（重命名）"),
        _deviceNameCtrl,
        onChanged: (_) => markCustom(),
      ),
      _helpText("deviceName"),
      const Divider(height: 28),
      Text(tr("参数配置"), style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        children: coreProfiles.entries
            .map(
              (e) => FilterChip(
                label: Text(
                  tr(e.value),
                  style: TextStyle(
                    fontSize: 12,
                    color: _coreParams.profile == e.key
                        ? DorynthColors.background
                        : DorynthColors.text,
                  ),
                ),
                selected: _coreParams.profile == e.key,
                selectedColor: DorynthColors.primary,
                checkmarkColor: DorynthColors.background,
                backgroundColor: DorynthColors.surface2,
                side: BorderSide(color: DorynthColors.line),
                onSelected: (_) => _applyCoreProfile(e.key),
              ),
            )
            .toList(),
      ),
      const SizedBox(height: 8),
      _field(tr("播放器名称（-n）"), _playerNameCtrl, onChanged: (_) => markCustom()),
      _helpText("playerName"),
      _field(
        tr("目标延迟毫秒（-a 第一段）"),
        _latencyCtrl,
        onChanged: (_) => markCustom(),
      ),
      _helpText("latencyMs"),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr("独占输出（LMS · 码率直通）")),
        subtitle: Text(tr("开启 = 禁止 macOS 重采样（-a 第二段 0）；关闭 = 允许重采样（1）。")),
        value: !_coreParams.allowResample,
        onChanged: (v) => setState(
          () => _coreParams = _coreParams.copyWith(
            allowResample: !v,
            profile: "custom",
          ),
        ),
      ),
      _helpText("allowResample"),
      _advancedFold(
        _lmsParamsAdvancedOpen,
        () {
          setState(() => _lmsParamsAdvancedOpen = !_lmsParamsAdvancedOpen);
          _settingsRevision.value++;
        },
        <Widget>[
          _field(tr("支持采样率（-r）"), _ratesCtrl, onChanged: (_) => markCustom()),
          _helpText("rates"),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr("DSD over PCM 直通（-D）")),
            value: _coreParams.dop,
            onChanged: (v) => setState(
              () =>
                  _coreParams = _coreParams.copyWith(dop: v, profile: "custom"),
            ),
          ),
          _helpText("dop"),
          Row(
            children: <Widget>[
              Expanded(
                child: _field(
                  tr("流缓冲 KB"),
                  _streamBufCtrl,
                  onChanged: (_) => markCustom(),
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: _field(
                  tr("输出缓冲 KB"),
                  _outBufCtrl,
                  onChanged: (_) => markCustom(),
                ),
              ),
            ],
          ),
          _helpText("buffers"),
          _field(
            tr("播放器型号（-M，可留空）"),
            _modelCtrl,
            onChanged: (_) => markCustom(),
          ),
          _helpText("modelName"),
          _field(tr("额外参数"), _extraCtrl, onChanged: (_) => markCustom()),
          _helpText("extraArgs"),
        ],
      ),
    ];
  }

  List<Widget> _navOutputWidgets() {
    final devices = _navDevices;
    final selected = _settings.navOutputDevice;
    final rates = <int>[44100, 48000, 96000, 192000];
    return <Widget>[
      Text("Navidrome · SoLoud", style: DorynthType.displayOf(14)),
      const SizedBox(height: 6),
      Row(
        children: <Widget>[
          SizedBox(width: 90, child: Text(tr("输出设备"))),
          Expanded(
            child: DropdownButton<String>(
              isExpanded: true,
              value: devices.contains(selected) ? selected : "",
              items: <DropdownMenuItem<String>>[
                DropdownMenuItem<String>(value: "", child: Text(tr("系统默认输出"))),
                for (final name in devices)
                  DropdownMenuItem<String>(value: name, child: Text(name)),
              ],
              onChanged: (value) async {
                if (value == null) return;
                final ok = await _audio?.setOutputDevice(value) ?? true;
                if (!mounted) return;
                if (!ok) {
                  _log("无法切换到输出设备 $value，已保留原设置");
                  return;
                }
                _applySetting(() => _settings.navOutputDevice = value);
                await _saveSettings();
              },
            ),
          ),
          SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => unawaited(_scanNavDevices()),
            icon: Icon(Icons.refresh, size: 14),
            label: Text(tr("扫描")),
          ),
        ],
      ),
      Row(
        children: <Widget>[
          SizedBox(width: 90, child: Text(tr("引擎采样率"))),
          Expanded(
            child: DropdownButton<int>(
              isExpanded: true,
              value: rates.contains(_settings.navEngineSampleRate)
                  ? _settings.navEngineSampleRate
                  : 44100,
              items: <DropdownMenuItem<int>>[
                for (final rate in rates)
                  DropdownMenuItem<int>(value: rate, child: Text("$rate Hz")),
              ],
              onChanged: (value) async {
                if (value == null) return;
                _applySetting(() => _settings.navEngineSampleRate = value);
                _audio?.configureOutput(sampleRate: value);
                await _saveSettings();
              },
            ),
          ),
        ],
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(tr("按源采样率重建（实验）")),
        subtitle: Text(tr("切歌时按曲目采样率重建引擎；尚未经 DAC 实测，不保证无 SRC。")),
        value: _settings.navMatchSourceRate,
        onChanged: (value) async {
          _applySetting(() => _settings.navMatchSourceRate = value);
          _audio?.configureOutput(matchSourceRate: value);
          await _saveSettings();
        },
      ),
      Text(
        tr("Navidrome 经 SoLoud 走系统混音器，其他应用仍可发声；这不是 Audirvana 式设备独占。"),
        style: TextStyle(fontSize: 11, color: DorynthColors.text3),
      ),
    ];
  }

  List<Widget> _navVisWidgets() {
    return <Widget>[
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(tr("Navidrome 实时频谱")),
        subtitle: Text(tr("仅作用于当前 Navidrome 播放链路。")),
        value: _settings.navVisualization,
        onChanged: (value) async {
          _applySetting(() => _settings.navVisualization = value);
          _audio?.setVisualization(value);
          if (!value) _spectrumBars.value = const <double>[];
          await _saveSettings();
        },
      ),
    ];
  }

  List<Widget> _dspPageWidgets() {
    return <Widget>[..._dspSettingsWidgets()];
  }

  List<Widget> _cachePageWidgets() {
    return <Widget>[..._cacheWidgets()];
  }

  // ---- 外观 ----

  void _reloadSkinPacks() {
    setState(() {
      _skinPacks = _skinPackStore.loadAll();
    });
    DorynthSkins.custom = _skinPacks.map((pack) => pack.skin).toList();
    _settingsRevision.value++;
  }

  Future<void> _importSkinPack() async {
    const groups = <XTypeGroup>[
      XTypeGroup(label: "skin.json", extensions: <String>["json"]),
    ];
    final file = await openFile(acceptedTypeGroups: groups);
    if (file == null) return;
    try {
      final pack = _skinPackStore.importFile(file.path);
      _reloadSkinPacks();
      DorynthSkinController.use(pack.skin.id);
      _applySetting(() => _settings.skinId = pack.skin.id);
      await _saveSettings();
      _actionDone(tr("导入皮肤"));
    } on SkinPackException catch (e) {
      _actionFail(tr("导入皮肤"), e.message);
    } catch (e) {
      _actionFail(tr("导入皮肤"), "$e");
    }
  }

  Future<void> _exportSkinTemplate() async {
    final location = await getSaveLocation(
      suggestedName: "dorynth-skin-template.json",
    );
    if (location == null) return;
    try {
      await File(location.path).writeAsString(SkinPackStore.templateJson);
      _actionDone(tr("导出皮肤模板"));
    } catch (e) {
      _actionFail(tr("导出皮肤模板"), "$e");
    }
  }

  Future<void> _deleteSkinPack(SkinPackInfo pack) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: DorynthColors.surface,
        title: Text(tr("删除皮肤"), style: DorynthType.displayOf(16)),
        content: Text(
          tr("确定删除皮肤「{0}」？正在使用时会回落到默认皮肤。", [pack.skin.name]),
          style: TextStyle(fontSize: 13, color: DorynthColors.text2),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr("取消")),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr("删除")),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      // Capture activity BEFORE removing: after _reloadSkinPacks() the pack
      // is gone from DorynthSkins.custom and  has already been
      // clamped to the default, so comparing against  never fires.
      final wasActive = DorynthSkinController.skinId.value == pack.skin.id;
      _skinPackStore.remove(pack.skin.id);
      _reloadSkinPacks();
      if (wasActive) {
        DorynthSkinController.use(DorynthSkins.defaultId);
        _applySetting(() => _settings.skinId = DorynthSkins.defaultId);
        await _saveSettings();
      }
      _actionDone(tr("删除皮肤"));
    } catch (e) {
      _actionFail(tr("删除皮肤"), "$e");
    }
  }

  List<Widget> _skinPageWidgets() {
    final packs = _skinPacks;
    return <Widget>[
      Row(
        children: <Widget>[
          for (final skin in DorynthSkins.builtin)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: skin == DorynthSkins.builtin.last ? 0 : 10,
                ),
                child: _skinCard(skin),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        tr("皮肤即时生效，切换不丢失页面状态。"),
        style: TextStyle(fontSize: 11, color: DorynthColors.text3),
      ),
      const SizedBox(height: 18),
      Row(
        children: <Widget>[
          Text(tr("自定义皮肤"), style: DorynthType.displayOf(14)),
          const Spacer(),
          IconButton(
            tooltip: tr("导入皮肤包（skin.json）"),
            icon: const Icon(Icons.file_open_outlined, size: 18),
            onPressed: _importSkinPack,
          ),
          IconButton(
            tooltip: tr("导出皮肤模板"),
            icon: const Icon(Icons.download_outlined, size: 18),
            onPressed: _exportSkinTemplate,
          ),
        ],
      ),
      if (packs.isEmpty)
        Text(
          tr("还没有自定义皮肤。先「导出皮肤模板」拿到 skin.json，修改颜色后「导入皮肤包」。"),
          style: TextStyle(fontSize: 12, color: DorynthColors.text3),
        )
      else
        for (final pack in packs)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: _skinCard(pack.skin)),
                const SizedBox(width: 10),
                SizedBox(
                  width: 96,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        "${tr("作者")} ${pack.author}",
                        style: TextStyle(
                          fontSize: 11,
                          color: DorynthColors.text2,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "${tr("版本")} ${pack.version}",
                        style: TextStyle(
                          fontSize: 11,
                          color: DorynthColors.text3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      IconButton(
                        tooltip: tr("删除皮肤"),
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: DorynthColors.text3,
                        ),
                        onPressed: () => _deleteSkinPack(pack),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      const SizedBox(height: 4),
      _actionFeedbackWidget(),
    ];
  }

  List<Widget> _languagePageWidgets() {
    return <Widget>[
      Text(
        tr("界面语言说明"),
        style: TextStyle(fontSize: 12, color: DorynthColors.text2),
      ),
      const SizedBox(height: 16),
      Row(
        children: <Widget>[
          Text(tr("界面语言"), style: DorynthType.displayOf(14)),
          const SizedBox(width: 14),
          DropdownButton<AppLocale>(
            value: appLocaleNotifier.value,
            items: <DropdownMenuItem<AppLocale>>[
              for (final locale in AppLocale.values)
                DropdownMenuItem<AppLocale>(
                  value: locale,
                  child: Text(locale.nativeName),
                ),
            ],
            onChanged: (value) async {
              if (value == null) return;
              setState(() {
                appLocaleNotifier.value = value;
                _settings.localeCode = value.code;
              });
              await _saveSettings();
            },
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        tr("语言切换后立即生效，无需重启应用。"),
        style: TextStyle(fontSize: 11, color: DorynthColors.text3),
      ),
    ];
  }

  // ---- 通用 ----

  List<Widget> _aboutPageWidgets() {
    return <Widget>[..._aboutWidgets()];
  }

  List<Widget> _helpPageWidgets() {
    return <Widget>[..._helpWidgets()];
  }

  List<Widget> _lyricsPageWidgets() {
    return <Widget>[
      Row(
        children: <Widget>[
          Text(tr("歌词服务器（自定义）"), style: TextStyle(fontWeight: FontWeight.bold)),
          Spacer(),
          OutlinedButton.icon(
            onPressed: () => unawaited(_showLyricServerDialog()),
            icon: Icon(Icons.add, size: 16),
            label: Text(tr("添加")),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        tr("默认只从音乐服务器读取歌词；歌词区点「更换歌词」时才搜索内置 QQ / 网易云 / 酷狗与下列自定义源。"),
        style: TextStyle(fontSize: 11, color: DorynthColors.text3),
      ),
      ..._lyricServerWidgets(),
    ];
  }

  List<Widget> _logPageWidgets() {
    return <Widget>[
      Text(
        tr("运行日志在窗口右侧抽屉中查看。"),
        style: TextStyle(fontSize: 12, color: DorynthColors.text2),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => _settingsScaffoldKey.currentState?.openEndDrawer(),
        icon: Icon(Icons.article_outlined, size: 15),
        label: Text(tr("打开日志")),
      ),
    ];
  }

  // ---- 基础组件（自 main.dart 迁入） ----

  Widget _field(
    String label,
    TextEditingController controller, {
    bool obscure = false,
    void Function(String)? onChanged,
    Widget? suffix,
    void Function(String)? onSubmitted,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: TextStyle(fontSize: 13, color: DorynthColors.text),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(fontSize: 12, color: DorynthColors.text2),
          floatingLabelStyle: TextStyle(
            fontSize: 11,
            color: DorynthColors.primary,
          ),
          border: OutlineInputBorder(),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: DorynthColors.primary),
          ),
          isDense: true,
          suffixIcon: suffix,
        ),
      ),
    );
  }

  Widget _statusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          SizedBox(width: 90, child: Text("$label：")),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _helpText(String key) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        tr(coreParamHelp[key] ?? ""),
        style: TextStyle(fontSize: 12, color: DorynthColors.text2),
      ),
    );
  }

  Widget _logDrawer() {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: <Widget>[
            ListTile(
              title: Text(tr("运行日志")),
              trailing: TextButton(
                onPressed: () => _logs.value = <String>[],
                child: Text(tr("清空")),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<List<String>>(
                valueListenable: _logs,
                builder: (context, entries, _) => ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, i) => Text(
                    entries[entries.length - 1 - i],
                    style: TextStyle(fontSize: 11, fontFamily: "monospace"),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Multi-room synchronized playback controls (LMS sync groups).
  Widget _multiroomSyncWidget() {
    return ValueListenableBuilder<int>(
      valueListenable: _syncRevision,
      builder: (context, revision, _) {
        final isLms = _activeLibrary == "lms";
        final others = _onlinePlayers.where((p) => p.id != _playerId).toList();
        return DorynthGlassPanel(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.speaker_group_outlined,
                      size: 18,
                      color: DorynthColors.primary,
                    ),
                    SizedBox(width: 8),
                    Text(tr("多房间同步播放"), style: DorynthType.displayOf(15)),
                    if (_syncGroups.isNotEmpty)
                      Text(
                        tr("{0} 组", [_syncGroups.length]),
                        style: TextStyle(
                          fontSize: 11,
                          color: DorynthColors.text3,
                        ),
                      ),
                    Spacer(),
                    OutlinedButton.icon(
                      onPressed: (_busy || _syncBusy || !isLms)
                          ? null
                          : () => unawaited(_refreshSyncState()),
                      icon: Icon(Icons.refresh, size: 14),
                      label: Text(tr("刷新")),
                    ),
                  ],
                ),
                SizedBox(height: 6),
                Text(
                  !isLms
                      ? tr("同步播放仅适用于 LMS 模式。请先切到 LMS 曲库并连接。")
                      : (_playerId == null
                            ? tr("尚未连接 LMS 播放器，连接后即可选择同步。")
                            : tr("勾选其它播放器加入同步组，主播放器播放时全组同步出声。")),
                  style: TextStyle(fontSize: 11, color: DorynthColors.text3),
                ),
                if (isLms && _playerId != null) ...<Widget>[
                  SizedBox(height: 8),
                  if (others.isEmpty)
                    Text(
                      tr("没有检测到其它在线播放器。"),
                      style: TextStyle(
                        fontSize: 12,
                        color: DorynthColors.text2,
                      ),
                    ),
                  ...others.map((peer) {
                    final synced = _mySyncPeers.contains(peer.id);
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: synced,
                      onChanged: _syncBusy
                          ? null
                          : (_) => unawaited(_toggleSyncPeer(peer)),
                      title: Text(peer.name, style: TextStyle(fontSize: 13)),
                      subtitle: Text(
                        synced
                            ? tr("已同步")
                            : (peer.connected ? tr("在线") : tr("离线")),
                        style: TextStyle(
                          fontSize: 11,
                          color: synced
                              ? DorynthColors.primary
                              : DorynthColors.text3,
                        ),
                      ),
                      secondary: Icon(
                        synced ? Icons.link : Icons.link_off,
                        size: 18,
                        color: synced
                            ? DorynthColors.primary
                            : DorynthColors.text3,
                      ),
                    );
                  }),
                  if (_mySyncPeers.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _syncBusy
                            ? null
                            : () => unawaited(_unsyncAllPeers()),
                        icon: Icon(Icons.link_off, size: 15),
                        label: Text(tr("解散同步组")),
                      ),
                    ),
                  if (_syncBusy) const LinearProgressIndicator(minHeight: 2),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _aboutWidgets() {
    final aboutText = TextStyle(
      fontSize: 12,
      height: 1.65,
      color: DorynthColors.text2,
    );
    final content = <Widget>[
      Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: <Widget>[
            DorynthBrandMark(size: 24, active: _status.isPlaying),
            const SizedBox(width: 10),
            Text("DORYNTH", style: DorynthType.wordmark),
          ],
        ),
      ),
      Text(tr("听音室里的音乐播放器"), style: DorynthType.displayOf(20)),
      SizedBox(height: 4),
      Text(tr("一个专注于本地曲库与网络音乐服务器的桌面播放终端。"), style: aboutText),
      Divider(height: 28),
      _statusRow(tr("版本"), _appCurrent),
      _statusRow(tr("构建"), _readBuildNumber()),
      _statusRow(tr("平台"), "macOS · Flutter"),
      _statusRow(tr("音乐服务器"), "LMS / Navidrome（Subsonic） / 本地音乐"),
      _statusRow(tr("项目主页"), "github.com/songboxiang/dorynth"),
      Divider(height: 28),
      Text(tr("版权"), style: DorynthType.displayOf(15)),
      SizedBox(height: 6),
      Text(tr("© 2026 Dorynth. 保留所有权利。"), style: aboutText),
      Text(tr("本软件按“原样”提供，不提供任何明示或暗示的保证。"), style: aboutText),
      SizedBox(height: 18),
      Text(tr("致谢"), style: DorynthType.displayOf(15)),
      SizedBox(height: 6),
      Text(
        tr("感谢 LMS、Navidrome、squeezelite 与 Flutter 开源社区。"),
        style: aboutText,
      ),
      Divider(height: 28),
      Text(tr("音频链路诊断"), style: DorynthType.displayOf(15)),
      SizedBox(height: 6),
      Text(
        tr("验证送到 USB DAC 的数据是否为绕过 macOS 重采样的原始格式（bit-perfect）。"),
        style: aboutText,
      ),
      SizedBox(height: 8),
      Builder(
        builder: (ctx) => ElevatedButton.icon(
          onPressed: () => Navigator.of(ctx).push(
            MaterialPageRoute<void>(builder: (_) => _audioDiagnosticScreen()),
          ),
          icon: Icon(Icons.graphic_eq_outlined),
          label: Text(tr("打开音频诊断")),
        ),
      ),
      ..._supportWidgets(),
      Text(tr("升级与更新"), style: DorynthType.displayOf(15)),
      const SizedBox(height: 6),
      ..._upgradeWidgets(),
    ];
    return <Widget>[
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: content,
          ),
        ),
      ),
    ];
  }

  List<Widget> _upgradeWidgets() {
    return <Widget>[
      _actionFeedbackWidget(),
      Text(tr("主体（程序）"), style: TextStyle(fontWeight: FontWeight.bold)),
      _statusRow(tr("检查状态"), _appCheckText),
      _statusRow(tr("当前版本"), _appCurrent),
      _statusRow(tr("最新版本"), _appLatest),
      if (_appNotes.isNotEmpty)
        Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: DorynthColors.surface2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: DorynthColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _appNotes
                .map(
                  (n) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      "· $n",
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: DorynthColors.text,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      _field(tr("主体 zip 下载地址（留空则只检查版本）"), _appZipUrl),
      _field(tr("SHA256SUMS 地址（zip 同目录）"), _appSumsUrl),
      ElevatedButton.icon(
        onPressed: _busy ? null : () => unawaited(_verifyAppDownload()),
        icon: Icon(Icons.download_outlined),
        label: Text(tr("下载并校验主体")),
      ),
      if (_appVerify != null)
        _statusRow(
          tr("主体校验"),
          "${_appVerify!.ok ? tr("通过") : tr("失败")} · ${_appVerify!.stage} · ${_appVerify!.detail}",
        ),
      SizedBox(height: 6),
      ElevatedButton.icon(
        onPressed: (_busy || _appVerify?.ok != true)
            ? null
            : () => unawaited(_installApp()),
        icon: Icon(Icons.swap_horiz),
        label: Text(tr("安装替换主体")),
      ),
      if (_appInstall != null)
        _statusRow(
          tr("主体替换"),
          "${_appInstall!.ok ? tr("成功") : tr("失败")} · ${_appInstall!.stage} · ${_appInstall!.detail}",
        ),
      if (_appBackups.isNotEmpty) ...<Widget>[
        _backupSelector(_appBackups, _appBackupId, (v) {
          if (mounted) setState(() => _appBackupId = v);
        }),
        ElevatedButton.icon(
          onPressed: _busy ? null : () => unawaited(_rollbackApp()),
          icon: Icon(Icons.undo),
          label: Text(tr("回滚主体")),
        ),
      ],
      Divider(),
      Text(tr("Squeezelite 核心"), style: TextStyle(fontWeight: FontWeight.bold)),
      _statusRow(tr("当前版本"), _coreCurrent),
      _statusRow(tr("最新版本"), _coreAsset?.displayVersion ?? "-"),
      _statusRow(tr("来源"), _coreAsset?.filename ?? "-"),
      ElevatedButton.icon(
        onPressed: _busy ? null : () => unawaited(_verifyCoreDownload()),
        icon: Icon(Icons.download_outlined),
        label: Text(tr("下载并校验核心")),
      ),
      if (_coreVerify != null)
        _statusRow(
          tr("核心校验"),
          "${_coreVerify!.ok ? tr("通过") : tr("失败")} · ${_coreVerify!.stage} · ${_coreVerify!.detail}",
        ),
      SizedBox(height: 6),
      ElevatedButton.icon(
        onPressed:
            (_busy ||
                _coreVerify?.ok != true ||
                _coreVerify!.binaryPath.isEmpty)
            ? null
            : () => unawaited(_installCore()),
        icon: Icon(Icons.swap_horiz),
        label: Text(tr("安装替换核心")),
      ),
      if (_coreInstall != null)
        _statusRow(
          tr("核心替换"),
          "${_coreInstall!.ok ? tr("成功") : tr("失败")} · ${_coreInstall!.stage} · ${_coreInstall!.detail}",
        ),
      if (_coreBackups.isNotEmpty) ...<Widget>[
        _backupSelector(_coreBackups, _coreBackupId, (v) {
          if (mounted) setState(() => _coreBackupId = v);
        }),
        ElevatedButton.icon(
          onPressed: _busy ? null : () => unawaited(_rollbackCore()),
          icon: Icon(Icons.undo),
          label: Text(tr("回滚核心")),
        ),
      ],
      SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: <Widget>[
          ElevatedButton.icon(
            onPressed: _busy ? null : () => unawaited(_checkUpdates()),
            icon: Icon(Icons.refresh),
            label: Text(tr("重新检查版本")),
          ),
        ],
      ),
      if (_busy) LinearProgressIndicator(),
      SizedBox(height: 12),
      Text(
        tr(
          "替换前自动备份到 ~/Library/Application Support/Dorynth/Backups；健康检查失败会尝试自动回滚，也可在上方手动选择备份回滚。主体替换需重启生效；核心替换会短暂停止核心并自动拉起。核心 md5 / 文件大小来自 SourceForge RSS，无需手动填写。",
        ),
        style: TextStyle(fontSize: 12),
      ),
    ];
  }

  List<Widget> _lyricServerWidgets() {
    final out = <Widget>[];
    for (final server in _settings.lyricServers) {
      out.add(
        Card(
          child: ListTile(
            dense: true,
            leading: Icon(Icons.lyrics_outlined),
            title: Text(server.name, style: TextStyle(fontSize: 12)),
            subtitle: Text(
              tr("搜索：{0}\n歌词：{1}", [server.searchUrl, server.lyricUrl]),
              style: TextStyle(fontSize: 11, color: DorynthColors.text3),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Wrap(
              spacing: 2,
              children: <Widget>[
                IconButton(
                  tooltip: tr("编辑歌词服务器"),
                  icon: Icon(Icons.edit_outlined, size: 18),
                  onPressed: () => unawaited(_showLyricServerDialog(server)),
                ),
                IconButton(
                  tooltip: tr("删除歌词服务器"),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => unawaited(_deleteLyricServer(server.id)),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return out;
  }
}
