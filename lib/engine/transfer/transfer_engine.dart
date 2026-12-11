import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:nocapsender/engine/connection/connection_manager.dart';
import 'package:nocapsender/engine/crypto/encrypted_frame_codec.dart';
import 'package:nocapsender/engine/crypto/file_sanitizer.dart';
import 'package:nocapsender/engine/trust/trust_and_permission_engine.dart';
import 'package:path/path.dart' as p;

/// Snapshot of active chunked disk transfer progress.
class TransferProgressSnapshot {
  const TransferProgressSnapshot({
    required this.transferId,
    required this.direction,
    required this.fileCount,
    required this.bytesTransferred,
    required this.totalBytes,
    required this.speedMBps,
    required this.etaSeconds,
    required this.status,
    this.errorMessage,
    this.savedFiles = const <File>[],
  });

  final String transferId;
  final TransferDirection direction;
  final int fileCount;
  final int bytesTransferred;
  final int totalBytes;
  final double speedMBps;
  final int etaSeconds;
  final TransferStatus status;
  final String? errorMessage;
  final List<File> savedFiles;
}

/// Incoming transfer prompt event requiring UI approval when policy requires it.
class IncomingTransferRequest {
  IncomingTransferRequest({
    required this.transferId,
    required this.peerId,
    required this.peerName,
    required this.sasCode,
    required this.files,
    required this.totalBytes,
    required this.isTrustedPeer,
    required this._approvalCompleter,
  });

  final String transferId;
  final String peerId;
  final String peerName;
  final String sasCode;
  final List<({String name, int sizeBytes})> files;
  final int totalBytes;
  final bool isTrustedPeer;
  final Completer<bool> _approvalCompleter;

  void approve() {
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete(true);
  }

  void reject() {
    if (!_approvalCompleter.isCompleted) _approvalCompleter.complete(false);
  }
}

/// Streaming encrypted file transfer engine (`128 KB` disk chunks, zero full-file RAM buffering, SHA-256 verified).
class TransferEngine {
  TransferEngine({
    required this._trustEngine,
    this.chunkSizeBytes = 128 * 1024,
  });

  final TrustAndPermissionEngine _trustEngine;
  final int chunkSizeBytes;

  final StreamController<TransferProgressSnapshot> _progressController =
      StreamController<TransferProgressSnapshot>.broadcast();
  final StreamController<IncomingTransferRequest> _incomingRequestController =
      StreamController<IncomingTransferRequest>.broadcast();

  final Set<String> _cancelledTransfers = <String>{};

  Stream<TransferProgressSnapshot> get progressStream =>
      _progressController.stream;
  Stream<IncomingTransferRequest> get incomingRequestStream =>
      _incomingRequestController.stream;

  void cancelTransfer(String transferId) {
    _cancelledTransfers.add(transferId);
  }

  /// Streams [files] from disk in 128 KB ChaCha20-Poly1305 chunks over [session].
  Future<TransferProgressSnapshot> sendFiles({
    required VerifiedSession session,
    required List<File> files,
    String? transferId,
  }) async {
    final txId = transferId ?? 'tx-${DateTime.now().millisecondsSinceEpoch}';
    _cancelledTransfers.remove(txId);

    final fileMetas = <Map<String, dynamic>>[];
    var totalBytes = 0;
    for (final f in files) {
      final len = await f.length();
      totalBytes += len;
      fileMetas.add(<String, dynamic>{'name': p.basename(f.path), 'size': len});
    }

    // Listen for ACK / CANCEL from peer while sending.
    final ackCompleter = Completer<bool>();
    final sub = session.incomingFrames.listen((frame) {
      if (frame.type == FrameType.ack) {
        final msg =
            jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
        if (msg['transferId'] == txId && !ackCompleter.isCompleted) {
          ackCompleter.complete(msg['accepted'] as bool? ?? false);
        }
      } else if (frame.type == FrameType.cancel) {
        final msg =
            jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
        if (msg['transferId'] == txId) {
          _cancelledTransfers.add(txId);
          if (!ackCompleter.isCompleted) ackCompleter.complete(false);
        }
      }
    });

    try {
      await session.sendJson(FrameType.fileHeader, <String, dynamic>{
        'transferId': txId,
        'files': fileMetas,
        'totalBytes': totalBytes,
      });

      final accepted = await ackCompleter.future.timeout(
        const Duration(seconds: 60),
        onTimeout: () => false,
      );
      if (!accepted || _cancelledTransfers.contains(txId)) {
        final snap = TransferProgressSnapshot(
          transferId: txId,
          direction: TransferDirection.outgoing,
          fileCount: files.length,
          bytesTransferred: 0,
          totalBytes: totalBytes,
          speedMBps: 0,
          etaSeconds: 0,
          status: TransferStatus.cancelled,
        );
        _progressController.add(snap);
        return snap;
      }

      var bytesSent = 0;
      final sw = Stopwatch()..start();

      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        final hashSink = FileSanitizer.newSha256Sink();
        final raf = await file.open(mode: FileMode.read);
        try {
          while (true) {
            if (_cancelledTransfers.contains(txId)) {
              await session.sendJson(FrameType.cancel, <String, dynamic>{
                'transferId': txId,
              });
              final cancelled = TransferProgressSnapshot(
                transferId: txId,
                direction: TransferDirection.outgoing,
                fileCount: files.length,
                bytesTransferred: bytesSent,
                totalBytes: totalBytes,
                speedMBps: 0,
                etaSeconds: 0,
                status: TransferStatus.cancelled,
              );
              _progressController.add(cancelled);
              return cancelled;
            }

            final chunk = await raf.read(chunkSizeBytes);
            if (chunk.isEmpty) break;
            hashSink.add(chunk);

            // Prefix chunk payload with 4-byte big-endian file index
            final framedChunk = Uint8List(4 + chunk.length);
            ByteData.sublistView(framedChunk, 0, 4).setUint32(0, i, Endian.big);
            framedChunk.setRange(4, framedChunk.length, chunk);

            await session.sendFrame(FrameType.fileChunk, framedChunk);
            bytesSent += chunk.length;

            final elapsedSec = (sw.elapsedMilliseconds / 1000.0).clamp(
              0.001,
              1e9,
            );
            final speedMBps = (bytesSent / (1024 * 1024)) / elapsedSec;
            final remainingBytes = totalBytes - bytesSent;
            final eta = speedMBps > 0
                ? ((remainingBytes / (1024 * 1024)) / speedMBps).ceil()
                : 0;

            _progressController.add(
              TransferProgressSnapshot(
                transferId: txId,
                direction: TransferDirection.outgoing,
                fileCount: files.length,
                bytesTransferred: bytesSent,
                totalBytes: totalBytes,
                speedMBps: speedMBps,
                etaSeconds: eta,
                status: TransferStatus.inProgress,
              ),
            );
          }
        } finally {
          await raf.close();
        }

        hashSink.close();
        final digest = await hashSink.hash();
        final shaHex = FileSanitizer.bytesToHex(digest.bytes);

        await session.sendJson(FrameType.fileComplete, <String, dynamic>{
          'transferId': txId,
          'fileIndex': i,
          'sha256': shaHex,
        });
      }

      final completed = TransferProgressSnapshot(
        transferId: txId,
        direction: TransferDirection.outgoing,
        fileCount: files.length,
        bytesTransferred: bytesSent,
        totalBytes: totalBytes,
        speedMBps:
            (bytesSent / (1024 * 1024)) /
            ((sw.elapsedMilliseconds / 1000.0).clamp(0.001, 1e9)),
        etaSeconds: 0,
        status: TransferStatus.completed,
      );
      _progressController.add(completed);
      return completed;
    } finally {
      await sub.cancel();
    }
  }

  /// Attaches an encrypted receive handler writing sandboxed files to [saveDirectory] and verifying SHA-256.
  StreamSubscription<DecryptedFrame> attachReceiver({
    required VerifiedSession session,
    required String saveDirectory,
    bool overwriteDuplicates = false,
  }) {
    String? activeTxId;
    var activeTotalBytes = 0;
    var activeBytesReceived = 0;
    final expectedMeta = <({String name, int size})>[];
    final openWriters = <int, RandomAccessFile>{};
    final targetFiles = <int, File>{};
    final hashSinks = <int, HashSink>{};
    final savedFiles = <File>[];
    final sw = Stopwatch();
    var frameQueue = Future<void>.value();
    Completer<bool>? pendingApprovalCompleter;
    String? pendingApprovalTxId;

    Future<void> cleanupOpenWriters({required bool deletePartial}) async {
      for (final entry in openWriters.entries) {
        await entry.value.close();
        if (deletePartial) {
          final f = targetFiles[entry.key];
          if (f != null && f.existsSync()) {
            await f.delete();
          }
        }
      }
      openWriters.clear();
    }

    Future<void> handleFrame(DecryptedFrame frame) async {
      if (frame.type == FrameType.fileHeader) {
        final json =
            jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
        final txId = json['transferId'] as String;
        final totalBytes = json['totalBytes'] as int;
        final rawFiles = (json['files'] as List<dynamic>)
            .cast<Map<String, dynamic>>();

        expectedMeta
          ..clear()
          ..addAll(
            rawFiles.map(
              (m) => (name: m['name'] as String, size: m['size'] as int),
            ),
          );

        final eval = await _trustEngine.evaluateIncomingTransfer(
          peerId: session.peerId,
          remotePublicKey: session.keys.remotePublicKeyBytes,
          sasCode: session.sasCode,
        );

        var accepted = false;
        if (eval.outcome == TrustOutcome.autoAccept) {
          accepted = true;
        } else if (eval.outcome == TrustOutcome.requireUserConfirmation) {
          final completer = Completer<bool>();
          pendingApprovalCompleter = completer;
          pendingApprovalTxId = txId;
          _incomingRequestController.add(
            IncomingTransferRequest(
              transferId: txId,
              peerId: session.peerId,
              peerName: session.peerName,
              sasCode: session.sasCode,
              files: expectedMeta
                  .map((e) => (name: e.name, sizeBytes: e.size))
                  .toList(growable: false),
              totalBytes: totalBytes,
              isTrustedPeer: eval.isTrustedPeer,
              approvalCompleter: completer,
            ),
          );
          accepted = await completer.future;
          pendingApprovalCompleter = null;
          pendingApprovalTxId = null;
        }

        await session.sendJson(FrameType.ack, <String, dynamic>{
          'transferId': txId,
          'accepted': accepted,
        });

        if (!accepted) {
          _progressController.add(
            TransferProgressSnapshot(
              transferId: txId,
              direction: TransferDirection.incoming,
              fileCount: expectedMeta.length,
              bytesTransferred: 0,
              totalBytes: totalBytes,
              speedMBps: 0,
              etaSeconds: 0,
              status: TransferStatus.cancelled,
            ),
          );
          return;
        }

        activeTxId = txId;
        activeTotalBytes = totalBytes;
        activeBytesReceived = 0;
        savedFiles.clear();
        targetFiles.clear();
        hashSinks.clear();

        var effectiveSaveDir = saveDirectory;
        try {
          await Directory(effectiveSaveDir).create(recursive: true);
          for (var i = 0; i < expectedMeta.length; i++) {
            final safeFile = FileSanitizer.resolveSandboxedTarget(
              saveDirectory: effectiveSaveDir,
              rawFilename: expectedMeta[i].name,
              overwrite: overwriteDuplicates,
            );
            targetFiles[i] = safeFile;
            openWriters[i] = await safeFile.open(mode: FileMode.write);
            hashSinks[i] = FileSanitizer.newSha256Sink();
          }
        } on FileSystemException {
          // Scoped Storage fallback (Android 11+): stage in writable app temp
          // so TransferEngine verifies SHA-256 cleanly before MediaStore export.
          await cleanupOpenWriters(deletePartial: true);
          targetFiles.clear();
          hashSinks.clear();
          final fallbackDir = await Directory.systemTemp.createTemp(
            'nocap_rx_',
          );
          effectiveSaveDir = fallbackDir.path;
          for (var i = 0; i < expectedMeta.length; i++) {
            final safeFile = FileSanitizer.resolveSandboxedTarget(
              saveDirectory: effectiveSaveDir,
              rawFilename: expectedMeta[i].name,
              overwrite: overwriteDuplicates,
            );
            targetFiles[i] = safeFile;
            openWriters[i] = await safeFile.open(mode: FileMode.write);
            hashSinks[i] = FileSanitizer.newSha256Sink();
          }
        }
        sw
          ..reset()
          ..start();
      } else if (frame.type == FrameType.fileChunk && activeTxId != null) {
        if (frame.payload.length < 4) return;
        final fileIndex = ByteData.sublistView(
          frame.payload,
          0,
          4,
        ).getUint32(0, Endian.big);
        final data = frame.payload.sublist(4);

        final raf = openWriters[fileIndex];
        final sink = hashSinks[fileIndex];
        if (raf == null || sink == null) return;

        await raf.writeFrom(data);
        sink.add(data);
        activeBytesReceived += data.length;

        final elapsedSec = (sw.elapsedMilliseconds / 1000.0).clamp(0.001, 1e9);
        final speedMBps = (activeBytesReceived / (1024 * 1024)) / elapsedSec;
        final remaining = activeTotalBytes - activeBytesReceived;
        final eta = speedMBps > 0
            ? ((remaining / (1024 * 1024)) / speedMBps).ceil()
            : 0;

        _progressController.add(
          TransferProgressSnapshot(
            transferId: activeTxId!,
            direction: TransferDirection.incoming,
            fileCount: expectedMeta.length,
            bytesTransferred: activeBytesReceived,
            totalBytes: activeTotalBytes,
            speedMBps: speedMBps,
            etaSeconds: eta,
            status: TransferStatus.inProgress,
          ),
        );
      } else if (frame.type == FrameType.fileComplete && activeTxId != null) {
        final json =
            jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
        final fileIndex = json['fileIndex'] as int;
        final expectedSha = (json['sha256'] as String).toLowerCase();

        final raf = openWriters.remove(fileIndex);
        await raf?.close();
        final sink = hashSinks.remove(fileIndex);
        sink?.close();
        final digest = await sink?.hash();
        final actualSha = digest == null
            ? ''
            : FileSanitizer.bytesToHex(digest.bytes);

        final target = targetFiles[fileIndex];
        if (actualSha != expectedSha) {
          if (target != null && target.existsSync()) {
            await target.delete();
          }
          await cleanupOpenWriters(deletePartial: true);
          _progressController.add(
            TransferProgressSnapshot(
              transferId: activeTxId!,
              direction: TransferDirection.incoming,
              fileCount: expectedMeta.length,
              bytesTransferred: activeBytesReceived,
              totalBytes: activeTotalBytes,
              speedMBps: 0,
              etaSeconds: 0,
              status: TransferStatus.failed,
              errorMessage:
                  'SHA-256 verification failed for file index $fileIndex.',
            ),
          );
          activeTxId = null;
          return;
        }

        if (target != null) savedFiles.add(target);
        if (openWriters.isEmpty) {
          _progressController.add(
            TransferProgressSnapshot(
              transferId: activeTxId!,
              direction: TransferDirection.incoming,
              fileCount: expectedMeta.length,
              bytesTransferred: activeBytesReceived,
              totalBytes: activeTotalBytes,
              speedMBps:
                  (activeBytesReceived / (1024 * 1024)) /
                  ((sw.elapsedMilliseconds / 1000.0).clamp(0.001, 1e9)),
              etaSeconds: 0,
              status: TransferStatus.completed,
              savedFiles: List<File>.unmodifiable(savedFiles),
            ),
          );
          activeTxId = null;
        }
      } else if (frame.type == FrameType.cancel && activeTxId != null) {
        await cleanupOpenWriters(deletePartial: true);
        _progressController.add(
          TransferProgressSnapshot(
            transferId: activeTxId!,
            direction: TransferDirection.incoming,
            fileCount: expectedMeta.length,
            bytesTransferred: activeBytesReceived,
            totalBytes: activeTotalBytes,
            speedMBps: 0,
            etaSeconds: 0,
            status: TransferStatus.cancelled,
          ),
        );
        activeTxId = null;
      }
    }

    return session.incomingFrames.listen((frame) {
      if (frame.type == FrameType.cancel &&
          pendingApprovalCompleter != null &&
          !pendingApprovalCompleter!.isCompleted) {
        final json =
            jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>;
        if (json['transferId'] == pendingApprovalTxId) {
          pendingApprovalCompleter!.complete(false);
        }
      }
      frameQueue = frameQueue.then((_) => handleFrame(frame));
    });
  }

  Future<void> dispose() async {
    await _progressController.close();
    await _incomingRequestController.close();
  }
}
