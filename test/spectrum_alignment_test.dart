import "dart:math" as math;
import "dart:typed_data";

import "package:flutter_test/flutter_test.dart";
import "package:dorynth/audio/lms_fft.dart";
import "package:dorynth/audio/quality.dart";

List<double> _barsForTone(int sampleRate, double hz) {
  final n = fftWindowSizeForSampleRate(sampleRate);
  final mono = Float32List(n);
  for (var i = 0; i < n; i++) {
    mono[i] = 0.5 * math.sin(2 * math.pi * hz * i / sampleRate);
  }
  final fft = lmsSpectrum(mono);
  final bins = fftMagnitudesToNormalized(fft, gain: 0.5);
  return normalizedFftToBars(bins, 32, sampleRate: sampleRate);
}

void main() {
  group("频谱跨引擎对齐", () {
    test("窗口长度随采样率保持约 45 ms", () {
      expect(fftWindowSizeForSampleRate(44100), 2048);
      expect(fftWindowSizeForSampleRate(48000), 2048);
      expect(fftWindowSizeForSampleRate(96000), 4096);
      expect(fftWindowSizeForSampleRate(192000), 8192);
      expect(fftWindowSizeForSampleRate(0), 2048);
    });

    test("1 kHz 测试音在不同采样率下落在同一根柱", () {
      final bars = <int>[];
      for (final rate in <int>[44100, 48000, 96000, 192000]) {
        final v = _barsForTone(rate, 1000);
        var peak = 0;
        for (var i = 1; i < v.length; i++) {
          if (v[i] > v[peak]) peak = i;
        }
        bars.add(peak);
        expect(v[peak], greaterThan(0.6));
      }
      expect(bars.toSet().length, 1, reason: "bar indices: $bars");
      // log(1000/40) / log(20000/40) * 32 ~= 16.57 -> bar 16.
      expect(bars.first, inInclusiveRange(15, 17));
    });

    test("不同采样率下同一音的柱高一致", () {
      final levels = <double>[];
      for (final rate in <int>[44100, 96000, 192000]) {
        final v = _barsForTone(rate, 1000);
        levels.add(v.reduce(math.max));
      }
      // Same dB window and dB-based bin values: the normalised peak should
      // match within a small tolerance across engines / rates.
      expect((levels.first - levels[1]).abs(), lessThan(0.1));
      expect((levels.first - levels[2]).abs(), lessThan(0.1));
    });

    test("频率轴上静音与异常输入归零", () {
      final bars = fftToFrequencyBars(
        Float32List(1024),
        32,
        sampleRate: 44100,
      );
      expect(bars.length, 32);
      expect(bars.every((v) => v == 0), isTrue);
      expect(
        fftToFrequencyBars(Float32List(0), 32, sampleRate: 44100).length,
        32,
      );
      expect(
        fftToFrequencyBars(Float32List(1024), 32, sampleRate: 0).length,
        32,
      );
    });

    test("线性幅度到归一化 dB 映射与 SoLoud 窗口一致", () {
      final mags = Float32List(5);
      mags[0] = math.pow(10, -70 / 20).toDouble(); // below floor
      mags[1] = math.pow(10, -60 / 20).toDouble(); // 0.125
      mags[2] = math.pow(10, -42 / 20).toDouble(); // 0.5
      mags[3] = 1.0; // ceiling clamp
      mags[4] = double.nan;
      final out = fftMagnitudesToNormalized(mags);
      expect(out[0], 0);
      expect(out[1], closeTo(0.125, 1e-6));
      expect(out[2], closeTo(0.5, 1e-6));
      expect(out[3], 1.0);
      expect(out[4], 0);
    });

    test("Hz 映射不再随采样率把 1 kHz 推到不同柱", () {
      // Build the same physical tone with a fixed window size and different
      // rates: the legacy bin-index mapping puts it in different bars, the
      // frequency mapping keeps it on the same bar.
      const n = 2048;
      final binsPerRate = <int, Float32List>{};
      for (final rate in <int>[44100, 96000, 192000]) {
        final bins = Float32List(n ~/ 2);
        final bin = (1000 * n / rate).round();
        bins[bin] = 0.5;
        binsPerRate[rate] = bins;
      }
      final legacy = <int>[];
      final mapped = <int>[];
      for (final entry in binsPerRate.entries) {
        legacy.add(fftToBars(entry.value, 32).indexOf(0.5));
        mapped.add(
          fftToFrequencyBars(
            entry.value,
            32,
            sampleRate: entry.key,
          ).indexOf(0.5),
        );
      }
      expect(legacy.toSet().length, greaterThan(1));
      expect(mapped.toSet().length, 1);
    });
  });
}
