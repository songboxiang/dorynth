import "dart:math" as math;
import "dart:typed_data";

/// Radix-2 FFT for the LMS visualization bridge.
///
/// Input is mono samples (already downmixed from the 16-bit stereo ring).
/// Uses the same Blackman window as SoLoud's analyzer so both libraries
/// resolve the same frequency bins. Output is amplitude-normalized magnitudes
/// (2 * |X| / N, i.e. +6 dB over SoLoud's |X| / N); the caller halves it with
/// [fftMagnitudesToNormalized] before folding into 32 display bars.

// The window coefficients are constant for a given length. Recomputing two
// cos() calls per sample at 12ms intervals burned ~340k trig ops/sec on the
// UI isolate and made weaker machines stutter. Cache them per length.
final Map<int, Float64List> _windowCache = <int, Float64List>{};

Float64List _blackmanWindow(int n) {
  final cached = _windowCache[n];
  if (cached != null) return cached;
  const alpha = 0.16;
  const a0 = 0.5 * (1 - alpha);
  const a1 = 0.5;
  const a2 = 0.5 * alpha;
  final denom = n - 1;
  final w = Float64List(n);
  for (var i = 0; i < n; i++) {
    w[i] =
        a0 -
        a1 * math.cos(2 * math.pi * i / denom) +
        a2 * math.cos(4 * math.pi * i / denom);
  }
  _windowCache[n] = w;
  return w;
}

Float32List lmsSpectrum(Float32List mono, {bool window = true}) {
  var n = mono.length;
  if (n < 16) return Float32List(0);
  if ((n & (n - 1)) != 0) {
    var p = 1;
    while (p * 2 <= n) {
      p *= 2;
    }
    n = p;
  }

  final re = Float64List(n);
  final im = Float64List(n);
  // Blackman(alpha=0.16), identical to flutter_soloud's analyzer window.
  final coeffs = window ? _blackmanWindow(n) : null;
  for (var i = 0; i < n; i++) {
    re[i] = mono[i] * (coeffs != null ? coeffs[i] : 1.0);
  }

  // Bit-reversal permutation.
  for (var i = 1, j = 0; i < n; i++) {
    var bit = n >> 1;
    while ((j & bit) != 0) {
      j ^= bit;
      bit >>= 1;
    }
    j ^= bit;
    if (i < j) {
      final tr = re[i];
      re[i] = re[j];
      re[j] = tr;
      final ti = im[i];
      im[i] = im[j];
      im[j] = ti;
    }
  }

  for (var len = 2; len <= n; len <<= 1) {
    final half = len >> 1;
    final angle = -2 * math.pi / len;
    final wr = math.cos(angle);
    final wi = math.sin(angle);
    for (var base = 0; base < n; base += len) {
      var cr = 1.0;
      var ci = 0.0;
      for (var k = 0; k < half; k++) {
        final ar = re[base + k];
        final ai = im[base + k];
        final br = re[base + k + half] * cr - im[base + k + half] * ci;
        final bi = re[base + k + half] * ci + im[base + k + half] * cr;
        re[base + k] = ar + br;
        im[base + k] = ai + bi;
        re[base + k + half] = ar - br;
        im[base + k + half] = ai - bi;
        final next = cr * wr - ci * wi;
        ci = cr * wi + ci * wr;
        cr = next;
      }
    }
  }

  final out = Float32List(n >> 1);
  for (var i = 0; i < out.length; i++) {
    out[i] = math.sqrt(re[i] * re[i] + im[i] * im[i]) * 2.0 / n;
  }
  return out;
}
