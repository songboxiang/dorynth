part of "main.dart";

/// One-shot action feedback shown above the LMS control buttons. A tap must
/// always produce a visible, unambiguous acknowledgement: a spinner while the
/// work runs, then a success or failure line. Without this, "Stop Core" and
/// "Connect" looked like no-ops on slower machines.
class _ActionFeedback {
  const _ActionFeedback(this.label, this.phase, [this.detail = ""]);
  final String label;
  // 0 = running, 1 = success, 2 = failure
  final int phase;
  final String detail;
}

/// LMS visualization lifecycle and settings widget.
///
/// Kept in its own part so main.dart stays below the split threshold. The
/// reader is pure observation: changing this switch only adds/removes
/// squeezelite's `-v` flag and never touches bit-perfect output parameters.
extension _DorynthHomeVisMethods on _DorynthHomeState {
  /// All core starts/stops go through one queue. Two rapid taps on the
  /// visualization switch used to interleave and start two cores, giving
  /// two unsynchronized audio tracks on the same output device.
  Future<void> _withCoreTransition(Future<void> Function() action) async {
    final previous = _coreTransition;
    final done = Completer<void>();
    _coreTransition = done.future;
    try {
      await previous;
      if (!mounted) return;
      setState(() => _coreBusy = true);
      _settingsRevision.value++;
      await action();
    } catch (e) {
      _log("核心操作失败 ${e.toString().split('\\n').first}");
    } finally {
      if (mounted) {
        setState(() => _coreBusy = false);
        _settingsRevision.value++;
      }
      if (!done.isCompleted) done.complete();
    }
  }

  /// Show an immediate "working" banner, then resolve it to success/failure.
  /// Settings is a pushed route rebuilt only by [_settingsRevision], so every
  /// feedback change must bump it (setState here alone won't repaint it).
  void _actionStart(String label) {
    _actionFeedback = _ActionFeedback(label, 0);
    if (mounted) setState(() {});
    _settingsRevision.value++;
  }

  void _actionDone(String label, [String detail = ""]) {
    _actionFeedback = _ActionFeedback(label, 1, detail);
    if (mounted) setState(() {});
    _settingsRevision.value++;
  }

  void _actionFail(String label, String detail) {
    _actionFeedback = _ActionFeedback(label, 2, detail);
    if (mounted) setState(() {});
    _settingsRevision.value++;
  }

  Widget _actionFeedbackWidget() {
    final fb = _actionFeedback;
    if (fb == null) return const SizedBox.shrink();
    final running = fb.phase == 0;
    final ok = fb.phase == 1;
    final color = running
        ? DorynthColors.primary
        : (ok ? const Color(0xFF7FB77E) : const Color(0xFFE07A6C));
    final icon = ok ? Icons.check_circle_outline : Icons.error_outline;
    final text = running
        ? tr("正在{0}…", [fb.label])
        : (ok
              ? tr("{0}成功", [fb.label])
              : tr("{0}失败：{1}", [fb.label, fb.detail]));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          if (running)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          else
            Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12, color: color)),
          ),
        ],
      ),
    );
  }

  void _startLmsVis(String mac, {bool force = false}) {
    final shmName = CoreRunner.visShmName(mac);
    // Idempotent for ordinary re-entry. After a core restart force a fresh
    // reader: the old mapping can stay attached to a stale shm segment
    // whose updated stamp never moves, leaving the spectrum blank.
    if (!force && _lmsVis != null && _lmsVis!.shmName == shmName) return;
    _lmsVis?.stop();
    _lmsVis = null;
    if (!_coreParams.visualization) {
      _spectrumBars.value = const <double>[];
      return;
    }
    _lmsVis = LmsVisReader(
      shmName: shmName,
      // The core exports already-attenuated PCM; hand the reader the
      // current LMS mixer volume (slider is perceptual, raw = slider^2).
      volume: () => sliderToLms(_status.volume),
      onBars: (bars) {
        if (!mounted) return;
        _spectrumBars.value = bars ?? const <double>[];
      },
    );
    _lmsVis!.start();
  }

  void _detachLmsVis() {
    _lmsVis?.stop();
    _lmsVis = null;
  }

  List<Widget> _lmsQualityWidgets(String device) {
    final audio = _audioInfo;
    Widget row(String label, String value) => Row(
      children: <Widget>[
        SizedBox(
          width: 54,
          child: Text(
            "$label：",
            style: TextStyle(fontSize: 11, color: DorynthColors.text3),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: DorynthColors.text2),
          ),
        ),
      ],
    );
    return <Widget>[
      row(tr("输出模式"), lmsOutputModeLabel(_coreParams)),
      row(tr("音质"), audio == null ? "-" : audio.summary),
      row(
        tr("无损"),
        audio == null ? "-" : (audio.lossless ? tr("是") : tr("否 / 未知")),
      ),
      row(tr("输出"), device.isEmpty ? "-" : device),
      row(tr("频谱"), _coreParams.visualization ? tr("旁路实时可视化") : tr("关闭")),
      if (_coreParams.visualization) ...<Widget>[
        const SizedBox(height: 4),
        SpectrumBars(bars: _spectrumBars, height: 36),
      ],
    ];
  }

  void _stopLmsVis() {
    _lmsVis?.stop();
    _lmsVis = null;
    if (mounted) _spectrumBars.value = const <double>[];
  }

  Widget _lmsVisSwitch() {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(tr("LMS 实时频谱")),
      subtitle: Text(tr("核心加 -v 旁路导出；在「DSP 与均衡器」页或播放器实时频谱入口查看。")),
      value: _coreParams.visualization,
      onChanged: _coreBusy
          ? null
          : (value) async {
              if (_coreBusy) return;
              _applySetting(
                () => _coreParams = _coreParams.copyWith(visualization: value),
              );
              await _saveSettings();
              if (!value) _stopLmsVis();
              final target = _target;
              if (_activeLibrary == "lms" && target != null) {
                await _withCoreTransition(() async {
                  await _stopCoreUnlocked();
                  await _startCoreUnlocked(target);
                  _startLmsVis(CoreRunner.resolveMac(null), force: true);
                });
              }
            },
    );
  }
}
