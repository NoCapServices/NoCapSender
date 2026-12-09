import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

/// Thrown when an incoming filename or path attempts directory traversal or is unsafe.
class UnsafeFilenameException implements Exception {
  UnsafeFilenameException(this.rawName);
  final String rawName;

  @override
  String toString() => 'UnsafeFilenameException: rejected "$rawName"';
}

/// Filename sandboxing and streaming SHA-256 verification utilities.
abstract final class FileSanitizer {
  static final Sha256 _sha256 = Sha256();
  static final RegExp _drivePrefix = RegExp(r'^[A-Za-z]:');
  static final RegExp _illegalChars = RegExp(r'[<>:"/\\|?*\x00-\x1F]');

  /// Sanitizes [rawName] to a safe single-segment basename that cannot escape [saveDirectory].
  static String sanitizeFilename(String rawName) {
    if (rawName.contains('\x00')) {
      throw UnsafeFilenameException(rawName);
    }

    var cleaned = rawName.trim();
    cleaned = cleaned.replaceAll(_drivePrefix, '');
    cleaned = cleaned.replaceAll('\\', '/');

    // Extract last non-empty segment after splitting by '/'
    final segments = cleaned
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) {
      throw UnsafeFilenameException(rawName);
    }

    var base = segments.last.trim();
    if (base == '.' || base == '..' || base.contains('..')) {
      // Strip any leading/trailing dot-dot traversal attempts
      base = base.replaceAll('..', '');
      base = base.trim();
    }

    base = base.replaceAll(_illegalChars, '_');
    if (base.isEmpty || base == '.' || base == '..') {
      throw UnsafeFilenameException(rawName);
    }
    return base;
  }

  /// Resolves a sanitized destination file inside [saveDirectory], verifying containment.
  static File resolveSandboxedTarget({
    required String saveDirectory,
    required String rawFilename,
    bool overwrite = false,
  }) {
    final safeName = sanitizeFilename(rawFilename);
    final normalizedDir = p.normalize(p.absolute(saveDirectory));
    var candidatePath = p.normalize(p.join(normalizedDir, safeName));

    if (!p.isWithin(normalizedDir, candidatePath)) {
      throw UnsafeFilenameException(rawFilename);
    }

    if (!overwrite) {
      final ext = p.extension(safeName);
      final stem = p.basenameWithoutExtension(safeName);
      var counter = 1;
      while (File(candidatePath).existsSync()) {
        final nextName = '$stem ($counter)$ext';
        candidatePath = p.normalize(p.join(normalizedDir, nextName));
        if (!p.isWithin(normalizedDir, candidatePath)) {
          throw UnsafeFilenameException(rawFilename);
        }
        counter++;
      }
    }

    return File(candidatePath);
  }

  /// Computes full-file SHA-256 hex digest using chunked disk streaming (zero full-file RAM buffer).
  static Future<String> computeFileSha256(
    File file, {
    int chunkSize = 128 * 1024,
  }) async {
    final sink = _sha256.newHashSink();
    final raf = await file.open(mode: FileMode.read);
    try {
      while (true) {
        final bytes = await raf.read(chunkSize);
        if (bytes.isEmpty) break;
        sink.add(bytes);
      }
      sink.close();
      final hash = await sink.hash();
      return bytesToHex(hash.bytes);
    } finally {
      await raf.close();
    }
  }

  static HashSink newSha256Sink() => _sha256.newHashSink();

  static String bytesToHex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static bool constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
