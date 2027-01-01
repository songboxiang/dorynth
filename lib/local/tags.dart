import "dart:convert";
import "dart:io";
import "dart:math" as math;
import "dart:typed_data";

import "package:dorynth/core/models.dart";

/// 本地音频文件的标签与技术信息。
///
/// 解析失败时由 [LocalTagInfo.fallback] 提供按文件名生成的最低限度信息，
/// 保证扫描器不会因为个别坏文件丢歌。
class LocalTagInfo {
  const LocalTagInfo({
    this.title = "",
    this.artist = "",
    this.album = "",
    this.albumArtist = "",
    this.year = 0,
    this.genre = "",
    this.track = 0,
    this.disc = 0,
    this.durationSec = 0,
    this.audio,
    this.coverBytes,
    this.coverMime = "",
    this.replayGainTrack = "",
    this.replayGainAlbum = "",
  });

  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final int year;
  final String genre;
  final int track;
  final int disc;
  final int durationSec;
  final AudioInfo? audio;
  final Uint8List? coverBytes;
  final String coverMime;

  /// 阶段 0 仅解析保留，不参与增益处理。
  final String replayGainTrack;
  final String replayGainAlbum;

  /// 文件名降级：标题取去扩展名的文件名，艺人/专辑留空由扫描器填「未知」。
  factory LocalTagInfo.fallback(String path) {
    final name = _baseName(path);
    return LocalTagInfo(title: name.isEmpty ? "未知曲目" : name);
  }

  LocalTagInfo copyWith({String? title}) => LocalTagInfo(
    title: title ?? this.title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    genre: genre,
    track: track,
    disc: disc,
    durationSec: durationSec,
    audio: audio,
    coverBytes: coverBytes,
    coverMime: coverMime,
    replayGainTrack: replayGainTrack,
    replayGainAlbum: replayGainAlbum,
  );
}

/// 头部读取上限：MP4 的 moov 或内嵌封面可能较大，8 MiB 覆盖绝大多数曲目。
const int _maxHeaderBytes = 8 * 1024 * 1024;

/// 解析本地音频文件。只读文件头部，任何异常都降级为 [LocalTagInfo.fallback]。
LocalTagInfo parseLocalTags(String path) {
  final fallback = LocalTagInfo.fallback(path);
  try {
    final file = File(path);
    if (!file.existsSync()) return fallback;
    final raf = file.openSync(mode: FileMode.read);
    try {
      final max = raf.lengthSync() < _maxHeaderBytes
          ? raf.lengthSync()
          : _maxHeaderBytes;
      final data = raf.readSync(max);
      final tag = parseLocalTagBytes(
        data,
        _extension(path),
        fallbackPath: path,
      );
      // 有技术信息但没有 TITLE 标签时，标题回退到文件名。
      if (tag.title.isEmpty && tag.audio != null) {
        return tag.copyWith(title: fallback.title);
      }
      return tag;
    } finally {
      raf.closeSync();
    }
  } catch (_) {
    return fallback;
  }
}

/// 从字节解析标签，供测试与内存场景直接使用。
/// 支持 `.flac`、`.mp3` (ID3v2.3/2.4)、`.m4a/.mp4/.alac`、`.wav`、`.aiff/.aif`。
LocalTagInfo parseLocalTagBytes(
  Uint8List bytes,
  String extension, {
  String fallbackPath = "",
}) {
  final fallback = LocalTagInfo.fallback(fallbackPath);
  try {
    switch (extension.toLowerCase()) {
      case ".flac":
        return _parseFlac(_Reader(bytes));
      case ".mp3":
        return _parseMp3(_Reader(bytes));
      case ".m4a":
      case ".mp4":
      case ".alac":
        return _parseMp4(bytes);
      case ".wav":
        return _parseWav(_Reader(bytes));
      case ".aiff":
      case ".aif":
        return _parseAiff(_Reader(bytes));
      default:
        return fallback;
    }
  } catch (_) {
    return fallback;
  }
}

// ---------------------------------------------------------------------------
// FLAC: fLaC + METADATA_BLOCK (STREAMINFO / VORBIS_COMMENT / PICTURE)
// ---------------------------------------------------------------------------

LocalTagInfo _parseFlac(_Reader r) {
  if (r.ascii(4) != "fLaC") throw const FormatException("not flac");
  var title = "", artist = "", album = "", albumArtist = "";
  var year = 0, genre = "", track = 0, disc = 0;
  var replayGainTrack = "", replayGainAlbum = "";
  var sampleRate = 0, bitDepth = 0, channels = 0, durationSec = 0;
  Uint8List? cover;
  var coverMime = "";

  while (r.remaining >= 4) {
    final header = r.u8();
    final isLast = (header & 0x80) != 0;
    final type = header & 0x7F;
    final length = ((r.u8() << 16) | (r.u8() << 8) | r.u8());
    if (!r.has(length)) break;
    final block = r.take(length);

    if (type == 0 && block.length >= 18) {
      // STREAMINFO: 10 字节头 + 64 bit 打包参数
      sampleRate = (block[10] << 12) | (block[11] << 4) | (block[12] >> 4);
      channels = ((block[12] >> 1) & 0x07) + 1;
      bitDepth = (((block[12] & 0x01) << 4) | (block[13] >> 4)) + 1;
      final totalSamples =
          ((block[13] & 0x0F) << 32) |
          (block[14] << 24) |
          (block[15] << 16) |
          (block[16] << 8) |
          block[17];
      if (sampleRate > 0 && totalSamples > 0) {
        durationSec = (totalSamples / sampleRate).round();
      }
    } else if (type == 4) {
      // VORBIS_COMMENT
      final c = _Reader(block);
      final vendorLen = c.u32le();
      c.skip(vendorLen);
      final count = c.u32le();
      for (var i = 0; i < count && c.remaining >= 4; i++) {
        final len = c.u32le();
        if (!c.has(len)) break;
        final entry = utf8.decode(c.take(len), allowMalformed: true);
        final eq = entry.indexOf("=");
        if (eq <= 0) continue;
        final key = entry.substring(0, eq).toUpperCase().trim();
        final val = entry.substring(eq + 1).trim();
        switch (key) {
          case "TITLE":
            title = val;
          case "ARTIST":
            artist = val;
          case "ALBUM":
            album = val;
          case "ALBUMARTIST":
            albumArtist = val;
          case "DATE":
          case "YEAR":
            year = _yearFrom(val);
          case "GENRE":
            genre = val;
          case "TRACKNUMBER":
            track = _leadingInt(val);
          case "DISCNUMBER":
            disc = _leadingInt(val);
          case "REPLAYGAIN_TRACK_GAIN":
            replayGainTrack = val;
          case "REPLAYGAIN_ALBUM_GAIN":
            replayGainAlbum = val;
        }
      }
    } else if (type == 6) {
      // PICTURE：优先 front cover (type 3)，其次任意第一张
      final p = _Reader(block);
      final picType = p.u32be();
      final mimeLen = p.u32be();
      final mime = p.has(mimeLen)
          ? utf8.decode(p.take(mimeLen), allowMalformed: true)
          : "";
      final descLen = p.u32be();
      p.skip(descLen);
      p.skip(16); // width, height, color depth, indexed colors
      final dataLen = p.u32be();
      if (p.has(dataLen)) {
        final data = p.take(dataLen);
        if (data.isNotEmpty && (cover == null || picType == 3)) {
          cover = data;
          coverMime = mime;
        }
      }
    }

    if (isLast) break;
  }

  // STREAMINFO 是 FLAC 必需块；缺失说明文件损坏或截断。
  if (sampleRate <= 0) throw const FormatException("invalid flac streaminfo");

  return _build(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    genre: genre,
    track: track,
    disc: disc,
    durationSec: durationSec,
    format: "FLAC",
    sampleRate: sampleRate,
    bitDepth: bitDepth,
    channels: channels,
    cover: cover,
    coverMime: coverMime,
    replayGainTrack: replayGainTrack,
    replayGainAlbum: replayGainAlbum,
  );
}

// ---------------------------------------------------------------------------
// MP3: ID3v2.3 / ID3v2.4
// ---------------------------------------------------------------------------

LocalTagInfo _parseMp3(_Reader r) {
  if (r.ascii(3) != "ID3") throw const FormatException("not id3v2");
  final major = r.u8();
  if (major != 3 && major != 4) throw const FormatException("id3 version");
  final flags = r.u8();
  final tagSize = r.synchsafe4();
  if (!r.has(tagSize)) throw const FormatException("truncated id3");
  final body = r.take(tagSize);
  var p = 0;
  if ((flags & 0x40) != 0 && body.length >= 4) {
    // Extended header
    final extSize = major == 4
        ? _synchsafe4(body, 0)
        : ((body[0] << 24) | (body[1] << 16) | (body[2] << 8) | body[3]);
    p += major == 4 ? extSize : extSize + 4;
  }

  var title = "", artist = "", album = "", albumArtist = "";
  var year = 0, genre = "", track = 0, disc = 0;
  Uint8List? cover;
  var coverMime = "";

  while (p + 10 <= body.length) {
    final id = _asciiAt(body, p, 4);
    if (!RegExp(r"^[A-Z0-9]{4}$").hasMatch(id)) break;
    final frameSize = major == 4
        ? _synchsafe4(body, p + 4)
        : _u32be(body, p + 4);
    p += 10;
    if (frameSize <= 0 || p + frameSize > body.length) break;
    final data = Uint8List.sublistView(body, p, p + frameSize);
    p += frameSize;

    switch (id) {
      case "TIT2":
        title = _id3Text(data);
      case "TPE1":
        artist = _id3Text(data);
      case "TALB":
        album = _id3Text(data);
      case "TPE2":
        albumArtist = _id3Text(data);
      case "TYER":
      case "TDRC":
        year = _yearFrom(_id3Text(data));
      case "TCON":
        genre = _id3Text(data);
      case "TRCK":
        track = _leadingInt(_id3Text(data));
      case "TPOS":
        disc = _leadingInt(_id3Text(data));
      case "APIC":
        if (cover == null && data.length >= 4) {
          final enc = data[0];
          final mimeEnd = _terminator(data, 1, 0);
          final mime = utf8.decode(
            Uint8List.sublistView(data, 1, mimeEnd),
            allowMalformed: true,
          );
          final descStart = mimeEnd + 1;
          if (descStart < data.length) {
            final descEnd = _terminator(data, descStart, enc);
            final imageStart = descEnd + (enc == 1 || enc == 2 ? 2 : 1);
            if (imageStart < data.length) {
              cover = Uint8List.sublistView(data, imageStart);
              coverMime = mime;
            }
          }
        }
    }
  }

  return _build(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    genre: genre,
    track: track,
    disc: disc,
    durationSec: 0,
    format: "MP3",
    cover: cover,
    coverMime: coverMime,
  );
}

// ---------------------------------------------------------------------------
// MP4 / M4A / ALAC: ISO BMFF
// ---------------------------------------------------------------------------

class _Box {
  const _Box(this.type, this.start, this.end);
  final String type;
  final int start;
  final int end;
}

_Box? _readBox(Uint8List bytes, int off, int end) {
  if (off < 0 || off + 8 > end) return null;
  var size = _u32be(bytes, off);
  final type = _asciiAt(bytes, off + 4, 4);
  var start = off + 8;
  if (size == 1) {
    if (off + 16 > end) return null;
    final large = _u64be(bytes, off + 8);
    if (large <= 0 || large > 0x7FFFFFFFFFFFFFFF) return null;
    size = large;
    start = off + 16;
  } else if (size == 0) {
    size = end - off;
  }
  if (size < start - off || off + size > end) return null;
  return _Box(type, start, off + size);
}

LocalTagInfo _parseMp4(Uint8List bytes) {
  var title = "", artist = "", album = "", albumArtist = "";
  var year = 0, genre = "", track = 0, disc = 0, durationSec = 0;
  Uint8List? cover;
  var coverMime = "";
  var format = "M4A";

  for (
    var b = _readBox(bytes, 0, bytes.length);
    b != null;
    b = _readBox(bytes, b.end, bytes.length)
  ) {
    if (b.type == "moov") {
      for (
        var c = _readBox(bytes, b.start, b.end);
        c != null;
        c = _readBox(bytes, c.end, b.end)
      ) {
        if (c.type == "mvhd") {
          durationSec = _mvhdDuration(bytes, c.start, c.end);
        } else if (c.type == "udta") {
          for (
            var u = _readBox(bytes, c.start, c.end);
            u != null;
            u = _readBox(bytes, u.end, c.end)
          ) {
            if (u.type == "meta") {
              // meta 盒前 4 字节为 version/flags
              for (
                var m = _readBox(bytes, u.start + 4, u.end);
                m != null;
                m = _readBox(bytes, m.end, u.end)
              ) {
                if (m.type == "ilst") {
                  _parseIlst(
                    bytes,
                    m.start,
                    m.end,
                    onTag: (code, dataType, payload) {
                      switch (code) {
                        case "\u00A9nam":
                          title = _mp4Text(payload, dataType);
                        case "\u00A9ART":
                          artist = _mp4Text(payload, dataType);
                        case "\u00A9alb":
                          album = _mp4Text(payload, dataType);
                        case "aART":
                          albumArtist = _mp4Text(payload, dataType);
                        case "\u00A9day":
                          year = _yearFrom(_mp4Text(payload, dataType));
                        case "\u00A9gen":
                          genre = _mp4Text(payload, dataType);
                        case "trkn":
                          if (payload.length >= 8) {
                            track = (payload[6] << 8) | payload[7];
                          }
                        case "disk":
                          if (payload.length >= 8) {
                            disc = (payload[6] << 8) | payload[7];
                          }
                        case "covr":
                          if (cover == null && payload.isNotEmpty) {
                            cover = payload;
                            coverMime = _imageMime(payload);
                          }
                      }
                    },
                  );
                }
              }
            }
          }
        } else if (c.type == "trak") {
          final codec = _detectMp4Codec(bytes, c.start, c.end);
          if (codec != null) format = codec;
        }
      }
    }
  }

  if (title.isEmpty && durationSec == 0 && cover == null) {
    throw const FormatException("no usable mp4 metadata");
  }
  return _build(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    genre: genre,
    track: track,
    disc: disc,
    durationSec: durationSec,
    format: format,
    cover: cover,
    coverMime: coverMime,
  );
}

int _mvhdDuration(Uint8List bytes, int start, int end) {
  if (start + 20 > end) return 0;
  final version = bytes[start];
  if (version == 1) {
    if (start + 32 > end) return 0;
    final timescale = _u32be(bytes, start + 20);
    final dur = _u64be(bytes, start + 24);
    return timescale > 0 && dur > 0 ? (dur / timescale).round() : 0;
  }
  final timescale = _u32be(bytes, start + 12);
  final dur = _u32be(bytes, start + 16);
  return timescale > 0 && dur > 0 ? (dur / timescale).round() : 0;
}

void _parseIlst(
  Uint8List bytes,
  int start,
  int end, {
  required void Function(String code, int dataType, Uint8List payload) onTag,
}) {
  for (
    var item = _readBox(bytes, start, end);
    item != null;
    item = _readBox(bytes, item.end, end)
  ) {
    for (
      var d = _readBox(bytes, item.start, item.end);
      d != null;
      d = _readBox(bytes, d.end, item.end)
    ) {
      if (d.type != "data" || d.start + 8 > d.end) continue;
      final dataType = _u32be(bytes, d.start + 4);
      final payload = Uint8List.sublistView(bytes, d.start + 8, d.end);
      onTag(item.type, dataType, payload);
      break;
    }
  }
}

String? _detectMp4Codec(Uint8List bytes, int start, int end) {
  for (
    var c = _readBox(bytes, start, end);
    c != null;
    c = _readBox(bytes, c.end, end)
  ) {
    if (c.type != "mdia") continue;
    for (
      var m = _readBox(bytes, c.start, c.end);
      m != null;
      m = _readBox(bytes, m.end, c.end)
    ) {
      if (m.type != "minf") continue;
      for (
        var n = _readBox(bytes, m.start, m.end);
        n != null;
        n = _readBox(bytes, n.end, m.end)
      ) {
        if (n.type != "stbl") continue;
        for (
          var s = _readBox(bytes, n.start, n.end);
          s != null;
          s = _readBox(bytes, s.end, n.end)
        ) {
          if (s.type != "stsd") continue;
          for (
            var e = _readBox(bytes, s.start + 8, s.end);
            e != null;
            e = _readBox(bytes, e.end, s.end)
          ) {
            if (e.type == "alac") return "ALAC";
            if (e.type == "mp4a") return "AAC";
          }
        }
      }
    }
  }
  return null;
}

String _mp4Text(Uint8List payload, int dataType) {
  if (payload.isEmpty) return "";
  // ilst data type: 1 = UTF-8, 2 = UTF-16BE
  if (dataType == 2) {
    return _decodeUtf16(payload, false).replaceAll("\u0000", "").trim();
  }
  return utf8
      .decode(payload, allowMalformed: true)
      .replaceAll("\u0000", "")
      .trim();
}

// ---------------------------------------------------------------------------
// WAV (RIFF) / AIFF (FORM)
// ---------------------------------------------------------------------------

LocalTagInfo _parseWav(_Reader r) {
  if (r.ascii(4) != "RIFF") throw const FormatException("not riff");
  r.skip(4);
  if (r.ascii(4) != "WAVE") throw const FormatException("not wave");

  var sampleRate = 0, bitDepth = 0, channels = 0, dataSize = 0, byteRate = 0;
  while (r.remaining >= 8) {
    final id = r.ascii(4);
    final size = r.u32le();
    if (id == "data") dataSize = size;
    if (!r.has(size)) break;
    final block = r.take(size);
    if (id == "fmt " && block.length >= 16) {
      final formatTag = block[0] | (block[1] << 8);
      channels = block[2] | (block[3] << 8);
      sampleRate = _u32le(block, 4);
      byteRate = _u32le(block, 8);
      final blockAlign = block[12] | (block[13] << 8);
      bitDepth = block[14] | (block[15] << 8);
      if (formatTag == 0xFFFE && block.length >= 40) {
        final validBits = block[18] | (block[19] << 8);
        if (validBits > 0) bitDepth = validBits;
      }
      if (byteRate <= 0 && sampleRate > 0 && channels > 0 && blockAlign > 0) {
        byteRate = sampleRate * blockAlign;
      }
    }
  }
  if (sampleRate <= 0 || channels <= 0) {
    throw const FormatException("invalid wav fmt");
  }
  final durationSec = byteRate > 0 ? (dataSize / byteRate).round() : 0;
  return _build(
    durationSec: durationSec,
    format: "WAV",
    sampleRate: sampleRate,
    bitDepth: bitDepth,
    channels: channels,
  );
}

LocalTagInfo _parseAiff(_Reader r) {
  if (r.ascii(4) != "FORM") throw const FormatException("not form");
  r.skip(4);
  final form = r.ascii(4);
  if (form != "AIFF" && form != "AIFC") {
    throw const FormatException("not aiff");
  }

  var sampleRate = 0, bitDepth = 0, channels = 0, frames = 0;
  while (r.remaining >= 8) {
    final id = r.ascii(4);
    final size = r.u32be();
    if (!r.has(size)) break;
    final block = r.take(size);
    if (id == "COMM" && block.length >= 18) {
      channels = (block[0] << 8) | block[1];
      frames = _u32be(block, 2);
      bitDepth = (block[6] << 8) | block[7];
      sampleRate = _aiffExtendedRate(block, 8).round();
    }
  }
  if (sampleRate <= 0 || channels <= 0) {
    throw const FormatException("invalid aiff comm");
  }
  final durationSec = sampleRate > 0 ? (frames / sampleRate).round() : 0;
  return _build(
    durationSec: durationSec,
    format: "AIFF",
    sampleRate: sampleRate,
    bitDepth: bitDepth,
    channels: channels,
  );
}

/// AIFF 80-bit IEEE 754 extended float: 15 bit exponent (bias 16383) + 64 bit mantissa。
/// 用 double 累加避免 64 位显式最高位导致 Dart int 溢出为负数。
double _aiffExtendedRate(Uint8List b, int off) {
  if (off + 10 > b.length) return 0;
  final exponent = (b[off] << 8) | b[off + 1];
  if (exponent == 0) return 0;
  double mantissa = 0;
  for (var i = 2; i < 10; i++) {
    mantissa = mantissa * 256 + b[off + i];
  }
  final power = exponent - 16383 - 63;
  if (power < -1074 || power > 1023) return 0;
  return mantissa * math.pow(2.0, power);
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

LocalTagInfo _build({
  String title = "",
  String artist = "",
  String album = "",
  String albumArtist = "",
  int year = 0,
  String genre = "",
  int track = 0,
  int disc = 0,
  int durationSec = 0,
  String format = "",
  int sampleRate = 0,
  int bitDepth = 0,
  int channels = 0,
  Uint8List? cover,
  String coverMime = "",
  String replayGainTrack = "",
  String replayGainAlbum = "",
}) {
  return LocalTagInfo(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist.isNotEmpty ? albumArtist : artist,
    year: year,
    genre: genre,
    track: track,
    disc: disc,
    durationSec: durationSec,
    audio: AudioInfo.fromLocal(
      format: format,
      sampleRate: sampleRate,
      bitDepth: bitDepth,
      channels: channels,
    ),
    coverBytes: cover,
    coverMime: coverMime,
    replayGainTrack: replayGainTrack,
    replayGainAlbum: replayGainAlbum,
  );
}

String _id3Text(Uint8List data) {
  if (data.isEmpty) return "";
  final enc = data[0];
  final payload = Uint8List.sublistView(data, 1);
  if (enc == 0 || enc == 3) {
    return utf8
        .decode(payload, allowMalformed: true)
        .replaceAll("\u0000", "")
        .trim();
  }
  final start = payload.length >= 2 ? 2 : 0;
  return _decodeUtf16(
    Uint8List.sublistView(payload, start),
    enc == 1,
  ).replaceAll("\u0000", "").trim();
}

String _decodeUtf16(Uint8List bytes, bool littleEndian) {
  final lo = littleEndian ? 0 : 1;
  final hi = littleEndian ? 1 : 0;
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    units.add(bytes[i + lo] | (bytes[i + hi] << 8));
  }
  return String.fromCharCodes(units);
}

int _terminator(Uint8List b, int start, int encoding) {
  if (encoding == 1 || encoding == 2) {
    for (var i = start; i + 1 < b.length; i += 2) {
      if (b[i] == 0 && b[i + 1] == 0) return i;
    }
    return b.length;
  }
  for (var i = start; i < b.length; i++) {
    if (b[i] == 0) return i;
  }
  return b.length;
}

String _imageMime(Uint8List data) {
  if (data.length >= 3 &&
      data[0] == 0xFF &&
      data[1] == 0xD8 &&
      data[2] == 0xFF) {
    return "image/jpeg";
  }
  if (data.length >= 4 &&
      data[0] == 0x89 &&
      data[1] == 0x50 &&
      data[2] == 0x4E &&
      data[3] == 0x47) {
    return "image/png";
  }
  return "";
}

int _yearFrom(String raw) {
  final m = RegExp(r"(1[89]\d{2}|20\d{2})").firstMatch(raw);
  return m != null ? int.tryParse(m.group(1) ?? "") ?? 0 : 0;
}

int _leadingInt(String raw) {
  final m = RegExp(r"\d+").firstMatch(raw);
  return m != null ? int.tryParse(m.group(0) ?? "") ?? 0 : 0;
}

String _extension(String path) {
  final i = path.lastIndexOf(".");
  return i >= 0 ? path.substring(i) : "";
}

String _baseName(String path) {
  final normalized = path.replaceAll("\\", "/");
  final name = normalized.substring(normalized.lastIndexOf("/") + 1);
  final dot = name.lastIndexOf(".");
  return dot > 0 ? name.substring(0, dot) : name;
}

int _synchsafe4(List<int> b, int off) =>
    ((b[off] & 0x7F) << 21) |
    ((b[off + 1] & 0x7F) << 14) |
    ((b[off + 2] & 0x7F) << 7) |
    (b[off + 3] & 0x7F);

int _u16be(List<int> b, int off) => (b[off] << 8) | b[off + 1];
int _u32be(List<int> b, int off) =>
    (b[off] << 24) | (b[off + 1] << 16) | (b[off + 2] << 8) | b[off + 3];
int _u32le(List<int> b, int off) =>
    b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24);
int _u64be(List<int> b, int off) => (_u32be(b, off) << 32) | _u32be(b, off + 4);

String _asciiAt(Uint8List b, int off, int n) =>
    String.fromCharCodes(Uint8List.sublistView(b, off, off + n));

class _Reader {
  _Reader(this.bytes);

  final Uint8List bytes;
  int offset = 0;

  int get remaining => bytes.length - offset;

  bool has(int n) => n >= 0 && offset >= 0 && offset + n <= bytes.length;

  int u8() {
    if (!has(1)) throw const FormatException("eof");
    return bytes[offset++];
  }

  int u16be() {
    if (!has(2)) throw const FormatException("eof");
    final v = _u16be(bytes, offset);
    offset += 2;
    return v;
  }

  int u32be() {
    if (!has(4)) throw const FormatException("eof");
    final v = _u32be(bytes, offset);
    offset += 4;
    return v;
  }

  int u32le() {
    if (!has(4)) throw const FormatException("eof");
    final v = _u32le(bytes, offset);
    offset += 4;
    return v;
  }

  int synchsafe4() {
    if (!has(4)) throw const FormatException("eof");
    final v = _synchsafe4(bytes, offset);
    offset += 4;
    return v;
  }

  String ascii(int n) {
    if (!has(n)) throw const FormatException("eof");
    final s = _asciiAt(bytes, offset, n);
    offset += n;
    return s;
  }

  Uint8List take(int n) {
    if (!has(n)) throw const FormatException("eof");
    final v = Uint8List.sublistView(bytes, offset, offset + n);
    offset += n;
    return v;
  }

  void skip(int n) {
    if (!has(n)) throw const FormatException("eof");
    offset += n;
  }
}
