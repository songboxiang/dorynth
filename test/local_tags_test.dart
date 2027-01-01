import "dart:convert";
import "dart:io";
import "dart:typed_data";

import "package:flutter_test/flutter_test.dart";
import "package:dorynth/core/models.dart";
import "package:dorynth/local/tags.dart";

Uint8List _u32be(int v) => Uint8List.fromList([
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ]);

Uint8List _u32le(int v) => Uint8List.fromList([
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ]);

Uint8List _concat(List<List<int>> parts) =>
    Uint8List.fromList(parts.expand((e) => e).toList());

Uint8List _ascii(String s) => Uint8List.fromList(s.codeUnits);

Uint8List _synchsafe(int v) => Uint8List.fromList([
      (v >> 21) & 0x7F,
      (v >> 14) & 0x7F,
      (v >> 7) & 0x7F,
      v & 0x7F,
    ]);

Uint8List _flacBlock(int type, Uint8List data, {bool last = false}) =>
    _concat([
      [(last ? 0x80 : 0) | type, (data.length >> 16) & 0xFF, (data.length >> 8) & 0xFF, data.length & 0xFF],
      data,
    ]);

Uint8List _flacStreamInfo({
  int sampleRate = 96000,
  int channels = 2,
  int bitDepth = 24,
  int totalSamples = 96000 * 18,
}) {
  final b = Uint8List(34);
  b[10] = (sampleRate >> 12) & 0xFF;
  b[11] = (sampleRate >> 4) & 0xFF;
  b[12] = ((sampleRate & 0x0F) << 4) |
      (((channels - 1) & 0x07) << 1) |
      (((bitDepth - 1) >> 4) & 0x01);
  b[13] = (((bitDepth - 1) & 0x0F) << 4) | ((totalSamples >> 32) & 0x0F);
  b[14] = (totalSamples >> 24) & 0xFF;
  b[15] = (totalSamples >> 16) & 0xFF;
  b[16] = (totalSamples >> 8) & 0xFF;
  b[17] = totalSamples & 0xFF;
  return b;
}

Uint8List _flacVorbisComment(List<String> entries) {
  final out = <List<int>>[_u32le(4), _ascii("test")];
  final encoded = entries.map((e) => utf8.encode(e)).toList();
  out.add(_u32le(encoded.length));
  for (final e in encoded) {
    out.add(_u32le(e.length));
    out.add(e);
  }
  return _concat(out);
}

Uint8List _flacPicture({int picType = 3, Uint8List? image}) {
  final mime = _ascii("image/jpeg");
  final img = image ?? Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00]);
  return _concat([
    _u32be(picType),
    _u32be(mime.length),
    mime,
    _u32be(0), // description length
    List.filled(16, 0), // width, height, depth, colors
    _u32be(img.length),
    img,
  ]);
}

Uint8List _id3Frame(String id, Uint8List payload, {bool v24 = false}) =>
    _concat([
      _ascii(id),
      v24 ? _synchsafe(payload.length) : _u32be(payload.length),
      [0, 0],
      payload,
    ]);

Uint8List _id3TextFrame(String id, String text, {bool v24 = false}) =>
    _id3Frame(id, _concat([[3], utf8.encode(text)]), v24: v24);

Uint8List _mp4Box(String type, List<int> payload) =>
    _concat([_u32be(payload.length + 8), _ascii(type), payload]);

Uint8List _mp4DataBox(int dataType, List<int> payload) => _mp4Box(
      "data",
      _concat([
        [0, 0, 0, 0],
        _u32be(dataType),
        payload,
      ]),
    );

Uint8List _mp4IlstItem(String type, int dataType, List<int> payload) =>
    _mp4Box(type, _mp4DataBox(dataType, payload));

void main() {
  group("AudioInfo.fromLocal", () {
    test("无损格式计算码率并标记为 lossless", () {
      final info = AudioInfo.fromLocal(
        format: "flac",
        sampleRate: 96000,
        bitDepth: 24,
        channels: 2,
      );
      expect(info.format, "FLAC");
      expect(info.sampleRate, 96000);
      expect(info.bitDepth, 24);
      expect(info.channels, 2);
      expect(info.lossless, isTrue);
      expect(info.bitrate, "4608kbps");
      expect(info.summary, contains("FLAC · 96 kHz · 24 bit"));
      expect(info.summary, contains("2 声道"));
    });

    test("有损格式不标记 lossless，未给码率时不臆造", () {
      final info = AudioInfo.fromLocal(
        format: "AAC",
        sampleRate: 44100,
        channels: 2,
      );
      expect(info.lossless, isFalse);
      expect(info.bitrate, "");
      expect(info.summary, contains("AAC · 44.1 kHz"));
    });
  });

  group("FLAC 标签与技术信息", () {
    test("解析 STREAMINFO、VORBIS_COMMENT 与 PICTURE", () {
      final bytes = _concat([
        _ascii("fLaC"),
        _flacBlock(0, _flacStreamInfo()),
        _flacBlock(
          4,
          _flacVorbisComment([
            "TITLE=夜曲",
            "ARTIST=张三",
            "ALBUM=深夜集",
            "ALBUMARTIST=合辑艺人",
            "DATE=2024",
            "GENRE=Jazz",
            "TRACKNUMBER=3/12",
            "DISCNUMBER=2",
            "REPLAYGAIN_TRACK_GAIN=-3.20 dB",
            "REPLAYGAIN_ALBUM_GAIN=-1.50 dB",
          ]),
        ),
        _flacBlock(6, _flacPicture(), last: true),
      ]);
      final tag = parseLocalTagBytes(bytes, ".flac", fallbackPath: "/music/a.flac");
      expect(tag.title, "夜曲");
      expect(tag.artist, "张三");
      expect(tag.album, "深夜集");
      expect(tag.albumArtist, "合辑艺人");
      expect(tag.year, 2024);
      expect(tag.genre, "Jazz");
      expect(tag.track, 3);
      expect(tag.disc, 2);
      expect(tag.durationSec, 18);
      expect(tag.replayGainTrack, "-3.20 dB");
      expect(tag.replayGainAlbum, "-1.50 dB");
      expect(tag.audio?.format, "FLAC");
      expect(tag.audio?.sampleRate, 96000);
      expect(tag.audio?.bitDepth, 24);
      expect(tag.audio?.channels, 2);
      expect(tag.audio?.lossless, isTrue);
      expect(tag.coverMime, "image/jpeg");
      expect(tag.coverBytes, isNotNull);
      expect(tag.coverBytes!.first, 0xFF);
    });

    test("front cover 优先覆盖其他类型封面", () {
      final bytes = _concat([
        _ascii("fLaC"),
        _flacBlock(0, _flacStreamInfo()),
        _flacBlock(6, _flacPicture(picType: 1, image: Uint8List.fromList([1, 2]))),
        _flacBlock(6, _flacPicture(picType: 3, image: Uint8List.fromList([0xFF, 0xD8, 0xFF])), last: true),
      ]);
      final tag = parseLocalTagBytes(bytes, ".flac");
      expect(tag.coverBytes, [0xFF, 0xD8, 0xFF]);
    });
  });

  group("ID3v2 (MP3) 标签", () {
    test("解析 v2.3 文本帧与 APIC", () {
      final apic = _concat([
        [0], // encoding: latin1
        _ascii("image/png"),
        [0], // mime terminator
        [3], // front cover
        [0], // empty description
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A],
      ]);
      final body = _concat([
        _id3TextFrame("TIT2", "Bohemian Rhapsody"),
        _id3TextFrame("TPE1", "Queen"),
        _id3TextFrame("TALB", "A Night at the Opera"),
        _id3TextFrame("TPE2", "Queen"),
        _id3TextFrame("TYER", "1975"),
        _id3TextFrame("TCON", "Rock"),
        _id3TextFrame("TRCK", "11/12"),
        _id3TextFrame("TPOS", "1"),
        _id3Frame("APIC", apic),
      ]);
      final bytes = _concat([
        _ascii("ID3"),
        [3, 0],
        _synchsafe(body.length),
        body,
      ]);
      final tag = parseLocalTagBytes(bytes, ".mp3", fallbackPath: "/music/q.mp3");
      expect(tag.title, "Bohemian Rhapsody");
      expect(tag.artist, "Queen");
      expect(tag.album, "A Night at the Opera");
      expect(tag.albumArtist, "Queen");
      expect(tag.year, 1975);
      expect(tag.genre, "Rock");
      expect(tag.track, 11);
      expect(tag.disc, 1);
      expect(tag.durationSec, 0);
      expect(tag.audio?.format, "MP3");
      expect(tag.coverMime, "image/png");
      expect(tag.coverBytes, isNotNull);
    });

    test("解析 v2.4 synchsafe 帧长与 TDRC", () {
      final body = _concat([
        _id3TextFrame("TIT2", "新歌", v24: true),
        _id3TextFrame("TDRC", "2026-12-31", v24: true),
      ]);
      final bytes = _concat([_ascii("ID3"), [4, 0], _synchsafe(body.length), body]);
      final tag = parseLocalTagBytes(bytes, ".MP3");
      expect(tag.title, "新歌");
      expect(tag.year, 2026);
    });
  });

  group("MP4 / M4A / ALAC 标签", () {
    Uint8List buildMp4({required String codec, required int timescale, required int duration}) {
      final mvhd = _mp4Box(
        "mvhd",
        _concat([
          [0, 0, 0, 0], // version + flags
          [0, 0, 0, 0], // creation
          [0, 0, 0, 0], // modification
          _u32be(timescale),
          _u32be(duration),
        ]),
      );
      final ilst = _mp4Box(
        "ilst",
        _concat([
          _mp4IlstItem("\u00A9nam", 1, utf8.encode("Amaranth")),
          _mp4IlstItem("\u00A9ART", 1, utf8.encode("夜叉")),
          _mp4IlstItem("\u00A9alb", 1, utf8.encode("深海")),
          _mp4IlstItem("aART", 1, utf8.encode("合辑")),
          _mp4IlstItem("\u00A9day", 1, _ascii("2021")),
          _mp4IlstItem("\u00A9gen", 1, utf8.encode("Rock")),
          _mp4IlstItem("trkn", 0, Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 7, 0, 12])),
          _mp4IlstItem("disk", 0, Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 1, 0, 2])),
          _mp4IlstItem("covr", 13, Uint8List.fromList([0xFF, 0xD8, 0xFF])),
        ]),
      );
      final meta = _mp4Box("meta", _concat([[0, 0, 0, 0], ilst]));
      final udta = _mp4Box("udta", meta);
      final stsd = _mp4Box("stsd", _concat([[0, 0, 0, 0], _u32be(1), _mp4Box(codec, [0])]));
      final trak = _mp4Box(
        "trak",
        _mp4Box(
          "mdia",
          _mp4Box("minf", _mp4Box("stbl", stsd)),
        ),
      );
      final moov = _mp4Box("moov", _concat([mvhd, udta, trak]));
      return _concat([_mp4Box("ftyp", _ascii("M4A ")), moov]);
    }

    test("识别 alac 无损、时长与 ilst 标签", () {
      final tag = parseLocalTagBytes(
        buildMp4(codec: "alac", timescale: 44100, duration: 44100 * 215),
        ".m4a",
      );
      expect(tag.title, "Amaranth");
      expect(tag.artist, "夜叉");
      expect(tag.album, "深海");
      expect(tag.albumArtist, "合辑");
      expect(tag.year, 2021);
      expect(tag.genre, "Rock");
      expect(tag.track, 7);
      expect(tag.disc, 1);
      expect(tag.durationSec, 215);
      expect(tag.audio?.format, "ALAC");
      expect(tag.audio?.lossless, isTrue);
      expect(tag.coverBytes, [0xFF, 0xD8, 0xFF]);
      expect(tag.coverMime, "image/jpeg");
    });

    test("识别 mp4a 为有损 AAC", () {
      final tag = parseLocalTagBytes(
        buildMp4(codec: "mp4a", timescale: 48000, duration: 48000 * 10),
        ".alac",
      );
      expect(tag.audio?.format, "AAC");
      expect(tag.audio?.lossless, isFalse);
      expect(tag.durationSec, 10);
    });
  });

  group("WAV / AIFF 技术信息", () {
    test("解析 PCM WAV 采样率/位深/时长（data 块超过头部时仍可算时长）", () {
      final fmt = _concat([
        _u32le(16),
        [1, 0], // PCM
        [2, 0], // channels
        _u32le(48000),
        _u32le(288000), // byteRate = 48000 * 2 * 3
        [6, 0], // blockAlign
        [24, 0], // bitDepth
      ]);
      final bytes = _concat([
        _ascii("RIFF"),
        _u32le(0),
        _ascii("WAVE"),
        _ascii("fmt "),
        fmt,
        _ascii("data"),
        _u32le(288000 * 10),
        // 不写入真实 2.8MB 音频数据，模拟只读头部
      ]);
      final tag = parseLocalTagBytes(bytes, ".wav");
      expect(tag.durationSec, 10);
      expect(tag.audio?.format, "WAV");
      expect(tag.audio?.sampleRate, 48000);
      expect(tag.audio?.bitDepth, 24);
      expect(tag.audio?.channels, 2);
      expect(tag.audio?.lossless, isTrue);
    });

    test("解析 AIFF 80-bit 扩展浮点采样率", () {
      // 44100 = 0x400E AC44 0000 0000 0000 (80-bit extended)
      final comm = _concat([
        [0, 2], // channels
        _u32be(44100 * 5), // frames
        [0, 16], // sampleSize
        [0x40, 0x0E, 0xAC, 0x44, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
      ]);
      final bytes = _concat([
        _ascii("FORM"),
        _u32be(comm.length + 12),
        _ascii("AIFF"),
        _ascii("COMM"),
        _u32be(comm.length),
        comm,
      ]);
      final tag = parseLocalTagBytes(bytes, ".aiff");
      expect(tag.audio?.sampleRate, 44100);
      expect(tag.audio?.bitDepth, 16);
      expect(tag.audio?.channels, 2);
      expect(tag.durationSec, 5);
      expect(tag.audio?.lossless, isTrue);
    });
  });

  group("坏文件与文件系统降级", () {
    test("空字节、截断头与不支持扩展名都不抛异常", () {
      for (final sample in [
        (Uint8List(0), ".flac"),
        (_ascii("fLaC"), ".flac"),
        (_ascii("ID3\x03"), ".mp3"),
        (_ascii("RIFF....WAVX"), ".wav"),
        (_ascii("not an audio file"), ".txt"),
      ]) {
        final tag = parseLocalTagBytes(sample.$1, sample.$2);
        expect(tag.title, "未知曲目");
        expect(tag.audio, isNull);
      }
    });

    test("parseLocalTags 读真实文件并按文件名降级", () async {
      final dir = await Directory.systemTemp.createTemp("dorynth_tags_");
      try {
        final good = File("${dir.path}/track.flac");
        await good.writeAsBytes(_concat([
          _ascii("fLaC"),
          _flacBlock(0, _flacStreamInfo(sampleRate: 48000, bitDepth: 16), last: true),
        ]));
        final tag = parseLocalTags(good.path);
        expect(tag.title, "track");
        expect(tag.audio?.sampleRate, 48000);
        expect(tag.audio?.bitDepth, 16);

        final broken = File("${dir.path}/broken.mp3");
        await broken.writeAsBytes(_ascii("garbage"));
        final fallback = parseLocalTags(broken.path);
        expect(fallback.title, "broken");
        expect(fallback.audio, isNull);

        final missing = parseLocalTags("${dir.path}/missing.wav");
        expect(missing.title, "missing");
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
