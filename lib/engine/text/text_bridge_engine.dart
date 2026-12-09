import 'dart:async';
import 'dart:convert';

import 'package:nocapsender/engine/connection/connection_manager.dart';
import 'package:nocapsender/engine/crypto/encrypted_frame_codec.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';

/// Streams encrypted live keystrokes (FRAME_LIVE_TEXT) and full text blocks (FRAME_BLOCK_TEXT)
/// between any paired NoCapSender devices (Windows Win32 `SendInput` and cross-device text relay).
class TextBridgeEngine {
  TextBridgeEngine({required this._platformBridge});

  final PlatformBridge _platformBridge;
  final StreamController<String> _receivedTextController =
      StreamController<String>.broadcast();
  final StreamController<({String text, bool isFinalBlock})>
  _receivedEventsController =
      StreamController<({String text, bool isFinalBlock})>.broadcast();

  Stream<String> get receivedTextStream => _receivedTextController.stream;
  Stream<({String text, bool isFinalBlock})> get receivedEventsStream =>
      _receivedEventsController.stream;

  /// Sends incremental live keystrokes (or '\b' backspace / '\n' enter) over encrypted session.
  Future<void> sendLiveKeystroke(VerifiedSession session, String delta) async {
    if (delta.isEmpty) return;
    await session.sendFrame(FrameType.liveText, utf8.encode(delta));
  }

  /// Sends an entire text block to the connected peer device.
  Future<void> sendBlockText(VerifiedSession session, String block) async {
    if (block.isEmpty) return;
    await session.sendFrame(FrameType.blockText, utf8.encode(block));
  }

  /// Listens for encrypted liveText / blockText frames from any peer device.
  StreamSubscription<DecryptedFrame> attachReceiver(VerifiedSession session) {
    return session.incomingFrames.listen((frame) async {
      if (frame.type == FrameType.liveText) {
        final text = utf8.decode(frame.payload);
        _receivedTextController.add(text);
        _receivedEventsController.add((text: text, isFinalBlock: false));
        await _platformBridge.injectKeystrokes(text: text, isFinalBlock: false);
      } else if (frame.type == FrameType.blockText) {
        final text = utf8.decode(frame.payload);
        _receivedTextController.add(text);
        _receivedEventsController.add((text: text, isFinalBlock: true));
        await _platformBridge.injectKeystrokes(text: text, isFinalBlock: true);
      }
    });
  }

  /// Alias kept for backward compatibility with existing callers/tests.
  StreamSubscription<DecryptedFrame> attachWindowsReceiver(
    VerifiedSession session,
  ) => attachReceiver(session);

  Future<void> dispose() async {
    await _receivedTextController.close();
    await _receivedEventsController.close();
  }
}
