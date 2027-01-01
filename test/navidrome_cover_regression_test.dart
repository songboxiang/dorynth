import "package:flutter_test/flutter_test.dart";

import "package:dorynth/core/models.dart";
import "package:dorynth/core/services.dart";
import "package:dorynth/navidrome/audio.dart";
import "package:dorynth/navidrome/subsonic.dart";

/// Regression: the library mirror once stored cover URLs as
/// "http://https://domain:port/rest/getCoverArt?..." because a host that
/// already carried a scheme was blindly prefixed with "http://". Every grid
/// cover then failed to decode and fell back to the placeholder icon.
void main() {
  group("cover URL regression (mirror http://https://)", () {
    const bad =
        "http://https://navidrome.example.com:60305/rest/getCoverArt?id=al-1&u=admin";

    test("AlbumInfo.fromJson repairs legacy malformed coverUrl", () {
      final a = AlbumInfo.fromJson(<String, dynamic>{
        "id": "a1",
        "name": "t",
        "coverUrl": bad,
      });
      expect(a.coverUrl, startsWith("https://"));
      expect(a.coverUrl, isNot(contains("http://https")));
    });

    test("SongInfo.fromJson repairs legacy malformed coverUrl", () {
      final s = SongInfo.fromJson(<String, dynamic>{
        "id": "s1",
        "title": "t",
        "coverUrl": "http://http://192.168.1.2:4533/rest/getCoverArt?id=x",
      });
      expect(s.coverUrl, startsWith("http://192.168.1.2"));
    });

    test("normalizeHttpUrl is idempotent on clean URLs", () {
      const clean = "https://host/rest/getCoverArt?id=1";
      expect(normalizeHttpUrl(clean), clean);
      const lan = "http://192.168.1.2:4533/rest/getCoverArt?id=1";
      expect(normalizeHttpUrl(lan), lan);
    });
  });

  group("NavidromeTarget.origin", () {
    test("LAN host keeps http scheme", () {
      final t = NavidromeTarget(host: "192.168.199.2:4533", auth: _auth());
      expect(t.origin, "http://192.168.199.2:4533");
      expect(t.baseUrl, "http://192.168.199.2:4533/rest");
    });

    test("full https URL keeps scheme and drops path", () {
      final t = NavidromeTarget(
        host: "https://navidrome.example.com:60305",
        auth: _auth(),
      );
      expect(t.origin, "https://navidrome.example.com:60305");
      expect(t.baseUrl, "https://navidrome.example.com:60305/rest");
    });
  });

  group("NavidromeAudio.streamUrl", () {
    test("https host is not blind-prefixed with http://", () {
      final url = NavidromeAudio.streamUrl(
        host: "https://navidrome.example.com:60305",
        auth: _auth(),
        songId: "song1",
      );
      expect(
        url,
        startsWith("https://navidrome.example.com:60305/rest/stream"),
      );
      expect(url, isNot(contains("http://https")));
    });

    test("LAN host keeps http scheme", () {
      final url = NavidromeAudio.streamUrl(
        host: "192.168.199.2:4533",
        auth: _auth(),
        songId: "song1",
      );
      expect(url, startsWith("http://192.168.199.2:4533/rest/stream"));
    });
  });
}

SubsonicAuth _auth() =>
    const SubsonicAuth(user: "admin", password: "secret", salt: "12345");
