import "dart:async";
import "dart:ffi";
import "dart:math" as math;
import "dart:typed_data";

import "package:ffi/ffi.dart";

import "../audio/lms_fft.dart";
import "../audio/quality.dart";

/// Reader for squeezelite's `-v` visualization export.
///
/// The core writes 16-bit stereo PCM into a process-shared POSIX shm ring.
/// This class only observes it; it never changes the audio output path.
/// Offsets are the macOS layout verified against squeezelite 2.0.0-1610:
/// rwlock(200), buf_size@200, buf_index@204, running@208, rate@212,
/// updated@216, buffer@224 (16384 int16 samples).
class LmsVisReader {
  LmsVisReader({
    required this.shmName,
    this.barCount = 32,
    // SoLoud dispatches an FFT packet about every 12 ms. Match that cadence
    // so the two libraries animate at the same speed.
    this.interval = const Duration(milliseconds: 12),
    this.onBars,
    this.volume,
  }) : _smoother = SpectrumSmoother(barCount);

  final String shmName;
  final SpectrumSmoother _smoother;
  final int barCount;
  final Duration interval;
  final void Function(List<double>? bars)? onBars;

  /// Current LMS mixer volume (perceptual 0..100). squeezelite-R2's
  /// PortAudio output applies the mixer gain in place before `_vis_export`
  /// copies the output buffer, so the shm ring holds post-volume audio.
  /// Without compensating it the LMS bars collapse at normal listening
  /// volumes while the SoLoud path keeps drawing them.
  final int Function()? volume;

  Timer? _timer;
  int _fd = -1;
  Pointer<Void> _addr = nullptr;
  // Consecutive frames where the writer held the shm lock. If this stays high
  // the segment is stale (core exited mid-write); we drop and remap it instead
  // of letting the UI spin forever on a lock nobody will release.
  int _lockFailures = 0;

  static const int _oRdwr = 2;
  static const int _protRead = 1;
  static const int _protWrite = 2;
  static const int _mapShared = 1;
  static const int _structSize = 32992;
  static const int _bufSizeOffset = 200;
  static const int _bufIndexOffset = 204;
  static const int _runningOffset = 208;
  static const int _updatedOffset = 216;
  static const int _bufferOffset = 224;
  static const int _bufferSamples = 16384;
  static const int _rateOffset = 212;

  // Analysis state. SoLoud only analyzes once a full window of new frames has
  // arrived (hop == window, ~45 ms), so the bars refresh at the same cadence
  // and the shared SpectrumSmoother has the same time constant on both paths.
  int _windowFrames = 0;
  int _lastFrame = -1;

  static const int _defaultRate = 44100;

  /// LMS `Squeezebox2::getVolume`: -50 dB across 100 steps
  /// (slope 50 / 101 dB per unit, 0 dB at 100).
  static const double lmsVolumeDbPerStep = 50.0 / 101.0;

  /// Linear gain that undoes the LMS mixer attenuation baked into the
  /// exported PCM. 1.0 at full volume, 0 when muted.
  static double lmsVolumeGain(int rawVolume) {
    if (rawVolume <= 0) return 0;
    final v = rawVolume > 100 ? 100 : rawVolume;
    return math
        .pow(10.0, (100 - v) * lmsVolumeDbPerStep / 20.0)
        .toDouble();
  }

  void start() {
    if (_timer != null) return;
    _open();
    _timer = Timer.periodic(interval, (_) => _tick());
    _tick();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _lastFrame = -1;
    _windowFrames = 0;
    _close();
    onBars?.call(null);
  }

  void _open() {
    if (_fd >= 0 && _addr != nullptr) return;
    _Native.ensure();
    final name = shmName.toNativeUtf8();
    try {
      _fd = _Native.shmOpen(name.cast<Int8>(), _oRdwr, 0);
    } catch (_) {
      _fd = -1;
    } finally {
      malloc.free(name);
    }
    if (_fd < 0) return;

    final p = _Native.mmap(
      nullptr,
      _structSize,
      _protRead | _protWrite,
      _mapShared,
      _fd,
      0,
    );
    // A read-only mapping is not enough: pthread_rwlock_rdlock writes the
    // lock word and faults with SIGBUS on macOS.
    if (p.address == -1) {
      _Native.closeFd(_fd);
      _fd = -1;
      return;
    }
    _addr = p;
  }

  void _close() {
    if (_addr != nullptr) {
      _Native.munmap(_addr, _structSize);
      _addr = nullptr;
    }
    if (_fd >= 0) {
      _Native.closeFd(_fd);
      _fd = -1;
    }
    _lastFrame = -1;
  }

  void _tick() {
    try {
      _open();
      if (_addr == nullptr) {
        onBars?.call(null);
        return;
      }
      final base = _addr.cast<Uint8>();
      final bufSize = _at<Uint32>(base, _bufSizeOffset).value;
      final index = _at<Uint32>(base, _bufIndexOffset).value;
      final running = _at<Uint8>(base, _runningOffset).value != 0;
      final updated = _at<Int64>(base, _updatedOffset).value;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      if (bufSize != _bufferSamples || !running) {
        onBars?.call(null);
        return;
      }
      if (updated > 0 && now - updated > 5) {
        // Core restarted and left us attached to the old segment.
        _close();
        onBars?.call(null);
        return;
      }

      // The core writes the output sample rate into the shared header. Using
      // it keeps the frequency axis (and the window length) identical to the
      // SoLoud analyzer even when squeezelite resamples to 96/192 kHz.
      final rateRaw = _at<Uint32>(base, _rateOffset).value;
      final rate = rateRaw >= 8000 && rateRaw <= 384000
          ? rateRaw.toInt()
          : _defaultRate;
      final available = bufSize ~/ 2;
      var frames = fftWindowSizeForSampleRate(rate);
      if (frames > available) frames = available;
      if (frames < 256) {
        onBars?.call(null);
        return;
      }
      if (frames != _windowFrames) {
        _windowFrames = frames;
        _lastFrame = -1;
      }
      // Hop by a whole window, matching SoLoud's analyzer: wait until at
      // least `frames` new frames have been written since the last analysis.
      final framesNow = index ~/ 2;
      if (_lastFrame >= 0 &&
          framesNow >= _lastFrame &&
          framesNow - _lastFrame < frames) {
        return;
      }
      if (_lastFrame >= 0 && framesNow < _lastFrame) {
        // Writer restarted (index reset). Analyze the latest window now.
        _lastFrame = -1;
      }
      // Undo the LMS volume attenuation baked into the exported PCM so the
      // bars stay comparable to the SoLoud path at every volume setting.
      final volumeGain = lmsVolumeGain(volume?.call() ?? 100);
      if (volumeGain <= 0) {
        _lastFrame = framesNow;
        onBars?.call(List<double>.filled(barCount, 0));
        return;
      }
      final mono = Float32List(frames);
      // CRITICAL: use the non-blocking read lock. A blocking rdlock here runs
      // on the UI isolate every 12ms; if squeezelite dies while holding the
      // write lock, the whole UI freezes while audio keeps playing in the
      // native engine. tryrdlock never waits - we simply skip this frame.
      if (_Native.tryrdlock(_addr) != 0) {
        _lockFailures++;
        // ~1s of consecutive lock failures => stale segment, remap it.
        if (_lockFailures > 80) {
          _close();
          _lockFailures = 0;
        }
        return;
      }
      _lockFailures = 0;
      try {
        for (var j = 0; j < frames; j++) {
          final back = 2 * (frames - j);
          final li = _wrap(index - back, bufSize);
          final ri = _wrap(index - back + 1, bufSize);
          final l = _at<Int16>(base, _bufferOffset + li * 2).value;
          final r = _at<Int16>(base, _bufferOffset + ri * 2).value;
          // Both samples are int16; average and scale to -1..1 before FFT.
          mono[j] = (l + r) / 65536.0 * volumeGain;
        }
      } finally {
        _Native.unlock(_addr);
      }
      _lastFrame = framesNow;

      // lmsSpectrum returns 2*|X|/N; halve it onto SoLoud's |X|/N scale and
      // map both through the same dB window and the same Hz-based bar layout.
      final fft = lmsSpectrum(mono);
      final normalized = fftMagnitudesToNormalized(fft, gain: 0.5);
      final bars = fftToFrequencyBars(
        normalized,
        barCount,
        sampleRate: rate,
      );
      onBars?.call(_smoother.apply(shapeDisplayBars(bars)));
    } catch (_) {
      // Visualization is strictly best-effort; never surface a core failure.
      onBars?.call(null);
    }
  }

  static int _wrap(int value, int size) => ((value % size) + size) % size;

  static Pointer<T> _at<T extends NativeType>(
    Pointer<Uint8> base,
    int offset,
  ) => Pointer<T>.fromAddress(base.address + offset);
}

// Newer Dart FFI separates native signatures (typed integers) from the Dart
// facing signatures (plain int). Keeping both avoids implicit conversions.
typedef _ShmOpenNative = Int32 Function(Pointer<Int8>, Int32, Int32);
typedef _ShmOpenDart = int Function(Pointer<Int8>, int, int);
typedef _MmapNative = Pointer<Void> Function(
  Pointer<Void>,
  IntPtr,
  Int32,
  Int32,
  Int32,
  Int64,
);
typedef _MmapDart = Pointer<Void> Function(
  Pointer<Void>,
  int,
  int,
  int,
  int,
  int,
);
typedef _MunmapNative = Int32 Function(Pointer<Void>, IntPtr);
typedef _MunmapDart = int Function(Pointer<Void>, int);
typedef _CloseNative = Int32 Function(Int32);
typedef _CloseDart = int Function(int);
typedef _LockNative = Int32 Function(Pointer<Void>);
typedef _LockDart = int Function(Pointer<Void>);

class _Native {
  static bool _loaded = false;
  static late final _ShmOpenDart shmOpen;
  static late final _MmapDart mmap;
  static late final _MunmapDart munmap;
  static late final _CloseDart closeFd;
  static late final _LockDart tryrdlock;
  static late final _LockDart unlock;

  static void ensure() {
    if (_loaded) return;
    final lib = DynamicLibrary.open("/usr/lib/libSystem.B.dylib");
    shmOpen = lib.lookupFunction<_ShmOpenNative, _ShmOpenDart>("shm_open");
    mmap = lib.lookupFunction<_MmapNative, _MmapDart>("mmap");
    munmap = lib.lookupFunction<_MunmapNative, _MunmapDart>("munmap");
    closeFd = lib.lookupFunction<_CloseNative, _CloseDart>("close");
    // Non-blocking variant: returns EBUSY immediately instead of parking the
    // calling (UI) thread on a writer that may never unlock.
    tryrdlock = lib.lookupFunction<_LockNative, _LockDart>(
      "pthread_rwlock_tryrdlock",
    );
    unlock = lib.lookupFunction<_LockNative, _LockDart>(
      "pthread_rwlock_unlock",
    );
    _loaded = true;
  }
}
