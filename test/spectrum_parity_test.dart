import "dart:io";

import "package:dorynth/squeezelite/vis_reader.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  test("LMS and Navidrome share the same FFT analysis settings", () {
    final lmsFft = File("lib/audio/lms_fft.dart").readAsStringSync();
    final reader = File("lib/squeezelite/vis_reader.dart").readAsStringSync();
    final nav = File("lib/navidrome/audio.dart").readAsStringSync();

    expect(lmsFft, contains("const alpha = 0.16"));
    expect(reader, contains("Duration(milliseconds: 12)"));
    // Both analyzers pick the same rate-aware window length (~45 ms), so a
    // 192 kHz squeezelite output and a 44.1/48 kHz SoLoud engine still share
    // the same time and frequency resolution.
    expect(reader, contains("fftWindowSizeForSampleRate(rate)"));
    expect(nav, contains("fftWindowSizeForSampleRate(_engineSampleRate)"));
    // SoLoud normalizes by |X| / N. The LMS bridge's 2/N scale is halved
    // before both go through the same dB window (-66..-18 dB).
    expect(nav, contains("setFftDecibelRange(kSpectrumFloorDb, kSpectrumCeilingDb)"));
    expect(nav, contains("setFftSmoothing(0)"));
    expect(reader, contains("fftMagnitudesToNormalized(fft, gain: 0.5)"));
    expect(reader, contains("fftToFrequencyBars("));
  });

  test("the LMS reader only analyzes once per full window, like SoLoud", () {
    final reader = File("lib/squeezelite/vis_reader.dart").readAsStringSync();
    // SoLoud dispatches only after a whole new window has been captured
    // (hop == window). The LMS reader must hop the same way so the shared
    // SpectrumSmoother has the same time constant on both paths.
    expect(reader, contains("framesNow - _lastFrame < frames"));
    expect(reader, contains("_lastFrame = framesNow"));
  });

  test("both display paths trim and smooth bars identically", () {
    final mainSource = File("lib/main.dart").readAsStringSync();
    final localSource = File("lib/home_local.dart").readAsStringSync();
    final reader = File("lib/squeezelite/vis_reader.dart").readAsStringSync();
    expect(
      mainSource,
      allOf(
        contains("_navBarsSmoother.apply("),
        contains("sampleRate: _audio?.engineSampleRate ?? 0"),
      ),
    );
    expect(localSource, contains("sampleRate: _audio?.engineSampleRate ?? 0"));
    expect(reader, contains("_smoother.apply(shapeDisplayBars(bars))"));
    // Missing-rate fallback in normalizedFftToBars still exists for callers
    // without sample rate information.
    expect(
      File("lib/audio/quality.dart").readAsStringSync(),
      contains("fftToFrequencyBars(fft, barCount, sampleRate: sampleRate)"),
    );
  });

  test("LMS reader compensates the post-volume vis export", () {
    expect(LmsVisReader.lmsVolumeGain(100), closeTo(1.0, 1e-9));
    // Slider 42 => LMS raw volume 18 => about -40.6 dB baked into the PCM.
    expect(LmsVisReader.lmsVolumeGain(18), closeTo(107.1, 0.5));
    expect(
      LmsVisReader.lmsVolumeGain(50),
      greaterThan(LmsVisReader.lmsVolumeGain(60)),
    );
    expect(LmsVisReader.lmsVolumeGain(0), 0);
    expect(
      LmsVisReader.lmsVolumeGain(150),
      LmsVisReader.lmsVolumeGain(100),
    );
    final reader = File(
      "lib/squeezelite/vis_reader.dart",
    ).readAsStringSync();
    final vis = File("lib/home_vis.dart").readAsStringSync();
    expect(reader, contains("lmsVolumeGain(volume?.call() ?? 100)"));
    expect(reader, contains("* volumeGain"));
    expect(vis, contains("volume: () => sliderToLms(_status.volume)"));
  });
}
