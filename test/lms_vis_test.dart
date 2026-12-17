import "dart:io";
import "dart:math";
import "dart:typed_data";

import "package:flutter_test/flutter_test.dart";
import "package:dorynth/audio/lms_fft.dart";
import "package:dorynth/audio/quality.dart";

void main() {
  group("LMS 频谱 FFT", () {
    test("1 kHz 正弦波落在预期频率区间", () {
      const rate = 44100;
      const n = 4096;
      final mono = Float32List(n);
      for (var i = 0; i < n; i++) {
        mono[i] = 0.5 * sin(2 * pi * 1000 * i / rate);
      }
      final fft = lmsSpectrum(mono);
      expect(fft.length, n ~/ 2);
      var peak = 0;
      for (var i = 1; i < fft.length; i++) {
        if (fft[i] > fft[peak]) peak = i;
      }
      final expected = (1000 / (rate / n)).round();
      expect(peak, greaterThanOrEqualTo(expected - 4));
      expect(peak, lessThanOrEqualTo(expected + 4));
      expect(fft[peak], greaterThan(0.1));
    });

    test("静音输出接近零，条形不会无中生有", () {
      final fft = lmsSpectrum(Float32List(2048), window: false);
      expect(fft.every((v) => v < 1e-6), isTrue);
      final bars = fftToBars(fft, 32);
      expect(bars.every((v) => v == 0), isTrue);
    });

    test("非 2 的幂长度安全截断", () {
      final fft = lmsSpectrum(Float32List(3000), window: false);
      expect(fft.length, 1024);
      expect(fft.every((v) => v.isFinite), isTrue);
    });
  });

  group("LMS 频谱 UI 线程安全（防卡死回归）", () {
    test("reader 使用非阻塞锁，不在 UI isolate 等待 writer", () {
      final reader = File("lib/squeezelite/vis_reader.dart").readAsStringSync();
      expect(reader, contains("pthread_rwlock_tryrdlock"));
      // The blocking variant must never be looked up/called from the UI tick.
      expect(reader, isNot(contains('"pthread_rwlock_rdlock"')));
      expect(reader, contains("_Native.tryrdlock(_addr)"));
      // Stale segments are dropped after repeated lock contention.
      expect(reader, contains("_lockFailures > 80"));
    });

    test("FFT 窗函数预计算缓存，避免每帧重复三角运算", () {
      final fft = File("lib/audio/lms_fft.dart").readAsStringSync();
      expect(fft, contains("_windowCache"));
      expect(fft, contains("_blackmanWindow(n)"));
    });
  });
}
