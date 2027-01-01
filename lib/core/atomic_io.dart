import "dart:io";

int _atomicSeq = 0;

Future<void> _replaceFile(File tmp, File dest) async {
  try {
    await tmp.rename(dest.path);
  } on FileSystemException {
    // Windows cannot rename over an existing file. Remove the old file first
    // (the temp copy is complete, so the content is already safe on disk).
    if (dest.existsSync()) {
      await dest.delete();
    }
    await tmp.rename(dest.path);
  }
}

/// Writes text to [path] through a sibling temp file and an atomic rename, so
/// a crash or kill mid-write can never leave a truncated file behind.
Future<void> writeStringAtomic(String path, String content) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  final tmp = File("$path.${pid}_${_atomicSeq++}.tmp");
  try {
    await tmp.writeAsString(content, flush: true);
    await _replaceFile(tmp, file);
  } finally {
    if (tmp.existsSync()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
  }
}

/// Byte variant of [writeStringAtomic] for cover art and other blobs.
Future<void> writeBytesAtomic(String path, List<int> bytes) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  final tmp = File("$path.${pid}_${_atomicSeq++}.tmp");
  try {
    await tmp.writeAsBytes(bytes, flush: true);
    await _replaceFile(tmp, file);
  } finally {
    if (tmp.existsSync()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
  }
}
