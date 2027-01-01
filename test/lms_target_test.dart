import "package:flutter_test/flutter_test.dart";

import "package:dorynth/core/services.dart";

/// Regression: a pasted LMS host like "http://192.168.1.10" was blindly
/// prefixed with "http://" producing "http://http://192.168.1.10:9000",
/// which broke baseUrl, raw socket probes and the squeezelite "-s" argument.
void main() {
  group("LmsTarget host sanitization", () {
    test("bare host is preserved", () {
      final t = LmsTarget(
        host: "192.168.1.10",
        port: 9000,
        slimPort: 3483,
        user: null,
        pass: null,
      );
      expect(t.host, "192.168.1.10");
      expect(t.baseUrl, "http://192.168.1.10:9000");
    });

    test("scheme prefix and trailing slash are stripped", () {
      final t = LmsTarget(
        host: "http://192.168.1.10/",
        port: 9000,
        slimPort: 3483,
        user: null,
        pass: null,
      );
      expect(t.host, "192.168.1.10");
      expect(t.baseUrl, "http://192.168.1.10:9000");
    });

    test("full URL with path keeps only host", () {
      final t = LmsTarget(
        host: "https://lms.example.com/lms",
        port: 9000,
        slimPort: 3483,
        user: null,
        pass: null,
      );
      expect(t.host, "lms.example.com");
      expect(t.baseUrl, "http://lms.example.com:9000");
    });
  });
}
