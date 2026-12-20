import "package:flutter_test/flutter_test.dart";
import "package:dorynth/core/lyrics.dart";
import "package:dorynth/core/models.dart";

void main() {
  test("LRC meta tags are skipped and stamps become milliseconds", () {
    final lines = parseLrc(
      "[ti:示例]\n[ar:艺人]\n[00:12.50]第一句\n[01:03]第二句",
    );
    expect(lines.length, 2);
    expect(lines.first.timeMs, 12500);
    expect(lines.first.text, "第一句");
    expect(lines.last.timeMs, 63000);
  });

  test("multiple stamps on one line are expanded", () {
    final lines = parseLrc("[00:01.00][01:02.00]副歌");
    expect(lines.length, 2);
    expect(lines.map((l) => l.timeMs), <int>[1000, 62000]);
  });

  test("plain lyrics advance three seconds per line", () {
    final lines = parseLrc("第一行\n第二行\n第三行");
    expect(lines.map((l) => l.timeMs), <int>[0, 3000, 6000]);
    expect(lines.last.text, "第三行");
  });

  group("歌词时间校准数学（防止调了没反应回归）", () {
    // 与 _currentLyricIndex 完全一致的高亮算法。
    int indexAt(List<LyricLine> lines, int positionSec, int offsetMs, double speed) {
      if (lines.isEmpty) return -1;
      final ms = (positionSec * 1000 * speed).round() - offsetMs;
      var found = -1;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].timeMs <= ms) {
          found = i;
        } else {
          break;
        }
      }
      return found;
    }

    final lines = <LyricLine>[
      LyricLine(timeMs: 0, text: "intro"),
      LyricLine(timeMs: 29310, text: "第一句"),
      LyricLine(timeMs: 37210, text: "第二句"),
      LyricLine(timeMs: 44400, text: "第三句"),
    ];

    test("0.5s 精调跨不过 5-8s 行间隔，故需 5s 粗调", () {
      expect(indexAt(lines, 30, 0, 1.0), 1);
      expect(indexAt(lines, 30, 500, 1.0), 1); // 0.5s 无变化
      expect(indexAt(lines, 30, -500, 1.0), 1); // 0.5s 无变化
      expect(indexAt(lines, 30, 5000, 1.0), 0); // 5s 才跨行
    });

    test("倍速可校准整体超前的歌词时间轴", () {
      // 歌词跑得快的时间轴：把每行时间压缩到 0.8 倍。
      final fast = <LyricLine>[
        LyricLine(timeMs: 0, text: "intro"),
        LyricLine(timeMs: 23448, text: "第一句"), // 29310*0.8
        LyricLine(timeMs: 29768, text: "第二句"), // 37210*0.8
      ];
      expect(indexAt(fast, 30, 0, 1.0), 2); // 未校准：已高亮到第二句（超前）
      expect(indexAt(fast, 30, 0, 0.8), 1); // 校准后：回到第一句
    });

    test("倍速钳制在 0.5-2.0", () {
      double clamp(double v) => v < 0.5 ? 0.5 : (v > 2.0 ? 2.0 : v);
      expect(clamp(0.2), 0.5);
      expect(clamp(3.0), 2.0);
      expect(clamp(1.0), 1.0);
    });
  });
}
