import "dart:io";
import "dart:typed_data";
import "dart:ui" as ui;

import "package:flutter/material.dart";

import "../core/services.dart";

/// LMS cover art requires HTTP Basic Auth in a header; query parameters are
/// rejected with 401 and NetworkImage cannot set headers. This provider uses
/// the shared HttpClient so the same credentials as JSON-RPC are applied.
class LmsCoverImage extends ImageProvider<LmsCoverImage> {
  const LmsCoverImage({
    required this.target,
    required this.coverId,
    this.size = 160,
  });

  final LmsTarget target;
  final String coverId;
  final int size;

  @override
  Future<LmsCoverImage> obtainKey(ImageConfiguration configuration) async =>
      this;

  @override
  ImageStreamCompleter loadImage(
    LmsCoverImage key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(_loadInfo(key, decode));
  }

  Future<ImageInfo> _loadInfo(
    LmsCoverImage key,
    ImageDecoderCallback decode,
  ) async {
    final image = await _load(key, decode);
    return ImageInfo(image: image);
  }

  static const int _maxCoverBytes = 16 * 1024 * 1024;
  static const Duration _coverTimeout = Duration(seconds: 12);

  Future<ui.Image> _load(LmsCoverImage key, ImageDecoderCallback decode) async {
    final url = "${key.target.baseUrl}/music/${key.coverId}/cover";
    // Bound every stage: a stalled LMS must not leave image requests (and
    // their connections) pending for the lifetime of the app.
    final req = await httpClient.getUrl(Uri.parse(url)).timeout(_coverTimeout);
    final auth = key.target.auth;
    if (auth != null) req.headers.set(HttpHeaders.authorizationHeader, auth);
    req.headers.set(HttpHeaders.connectionHeader, "close");
    final resp = await req.close().timeout(_coverTimeout);
    if (resp.statusCode != 200) {
      try {
        await resp.drain<void>().timeout(const Duration(seconds: 3));
      } catch (_) {}
      throw FlutterError("LMS 封面 HTTP ${resp.statusCode}");
    }
    // Only cap one dimension. Forcing both makes a non-square cover stretch
    // into a square before BoxFit.cover ever sees it, which visibly distorts
    // faces and album art.
    final chunks = BytesBuilder();
    await for (final chunk in resp.timeout(const Duration(seconds: 15))) {
      if (chunks.length + chunk.length > _maxCoverBytes) {
        throw FlutterError("LMS 封面超过 ${_maxCoverBytes ~/ (1024 * 1024)}MB");
      }
      chunks.add(chunk);
    }
    final codec = await ui.instantiateImageCodec(
      chunks.takeBytes(),
      targetWidth: key.size,
    );
    try {
      final frame = await codec.getNextFrame().timeout(_coverTimeout);
      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LmsCoverImage &&
          other.coverId == coverId &&
          other.target.baseUrl == target.baseUrl &&
          other.size == size);

  @override
  int get hashCode => Object.hash(coverId, target.baseUrl, size);
}
