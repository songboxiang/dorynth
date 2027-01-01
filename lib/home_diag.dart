part of "main.dart";

// Full-screen audio path diagnostics, split from home state.
extension _DorynthHomeDiagMethods on _DorynthHomeState {
  Widget _audioDiagnosticScreen() {
    return ValueListenableBuilder<int>(
      valueListenable: _settingsRevision,
      builder: (context, revision, _) => Scaffold(
        appBar: AppBar(
          leading: dorynthBackLeading(),
          title: Text(tr("音频链路诊断"), style: DorynthType.displayOf(17)),
          actions: <Widget>[
            IconButton(
              icon: Icon(Icons.refresh),
              tooltip: tr("重新诊断"),
              onPressed: _runAudioDiagnostic,
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(tr("USB DAC 原始数据流验证"), style: DorynthType.displayOf(20)),
                  SizedBox(height: 6),
                  Text(
                    tr(
                      "诊断依据：squeezelite 的 -a <延迟>:0 禁止 macOS 重采样，-o 指定 USB DAC，并比对核心日志里锁定的采样率与曲目原始采样率。",
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: DorynthColors.text2,
                      height: 1.6,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    lmsExclusiveBoundary,
                    style: TextStyle(
                      fontSize: 11,
                      color: DorynthColors.text3,
                      height: 1.5,
                    ),
                  ),
                  SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      ElevatedButton.icon(
                        onPressed: _runAudioDiagnostic,
                        icon: Icon(Icons.play_arrow),
                        label: Text(tr("运行诊断")),
                      ),
                      SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: _audioDiagnostic == null
                            ? null
                            : _exportAudioDiagnostic,
                        icon: Icon(Icons.save_alt_outlined),
                        label: Text(tr("导出报告")),
                      ),
                    ],
                  ),
                  SizedBox(height: 16),
                  if (_audioDiagnostic == null)
                    Text(
                      tr("点击「运行诊断」开始。"),
                      style: TextStyle(
                        fontSize: 13,
                        color: DorynthColors.text3,
                      ),
                    )
                  else ...<Widget>[
                    DorynthGlassPanel(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _audioDiagnostic!.verdict,
                              style: DorynthType.displayOf(16).copyWith(
                                color: _audioDiagnostic!.score >= 85
                                    ? DorynthColors.primary
                                    : DorynthColors.gold,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              tr("可信度 {0} / 100", [_audioDiagnostic!.score]),
                              style: TextStyle(
                                fontSize: 12,
                                color: DorynthColors.text2,
                              ),
                            ),
                            const SizedBox(height: 10),
                            LinearProgressIndicator(
                              value: _audioDiagnostic!.score / 100,
                              minHeight: 4,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ..._audioDiagnostic!.checks.map(
                      (c) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Icon(
                              c.ok
                                  ? Icons.check_circle
                                  : Icons.warning_amber_rounded,
                              size: 18,
                              color: c.ok
                                  ? DorynthColors.primary
                                  : DorynthColors.gold,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    "${c.label} · ${c.mark}",
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    c.detail,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: DorynthColors.text2,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      color: DorynthColors.surface2,
                      child: SelectableText(
                        _audioDiagnostic!.reportText,
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: "monospace",
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
