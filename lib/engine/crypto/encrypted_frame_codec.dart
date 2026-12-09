import 'dart:async';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:nocapsender/engine/crypto/session_handshake.dart';

/// Binary protocol frame types transmitted over encrypted TCP sessions.
enum FrameType {
  controlJson(0x01),
  fileHeader(0x02),
  fileChunk(0x03),
  fileComplete(0x04),
  liveText(0x05),
  blockText(0x06),
  cancel(0x07),
  ack(0x08);

  const FrameType(this.code);
  final int code;

  static FrameType fromCode(int code) {
    for (final value in FrameType.values) {
      if (value.code == code) return value;
    }
    throw FormatException(
      'Unknown frame type code: 0x${code.toRadixString(16)}',
    );
  }
}

/// Decrypted binary frame delivered by [EncryptedFrameCodec].
class DecryptedFrame {
  const DecryptedFrame({
    required this.type,
    required this.counter,
    required this.payload,
  });

  final FrameType type;
  final int counter;
  final Uint8List payload;
}

/// Thrown when ChaCha20-Poly1305 authentication, counter ordering, or framing fails.
class FrameAuthenticationException implements Exception {
  FrameAuthenticationException(this.message);
  final String message;

  @override
  String toString() => 'FrameAuthenticationException: $message';
}

/// ChaCha20-Poly1305 authenticated transport codec with strictly incrementing 64-bit counter nonces.
///
/// Wire format: [4-byte big-endian length][1-byte frameType][ciphertext + 16-byte Poly1305 tag]
class EncryptedFrameCodec {
  EncryptedFrameCodec(this._sessionKeys);

  static const int maxFrameBodyBytes = 16 * 1024 * 1024; // 16 MB safety cap
  static const int poly1305TagLength = 16;

  static final Chacha20 _chacha20Poly1305 = Chacha20.poly1305Aead();

  final ZeroizableSessionKeys _sessionKeys;
  int _sendCounter = 0;
  int _receiveCounter = 0;

  int get sendCounter => _sendCounter;
  int get receiveCounter => _receiveCounter;

  /// Encrypts [plaintext] into `[4-byte length][1-byte frameType][ciphertext + 16-byte MAC]`.
  Future<Uint8List> encodeFrame(FrameType type, List<int> plaintext) async {
    final counter = _sendCounter;
    _sendCounter++;

    final nonce = _counterToNonce(counter);
    final aad = _buildAad(type, counter);

    final secretBox = await _chacha20Poly1305.encrypt(
      plaintext,
      secretKey: _sessionKeys.sendSecretKey,
      nonce: nonce,
      aad: aad,
    );

    final bodyLength = 1 + secretBox.cipherText.length + poly1305TagLength;
    final out = Uint8List(4 + bodyLength);
    final headerData = ByteData.sublistView(out, 0, 4);
    headerData.setUint32(0, bodyLength, Endian.big);

    out[4] = type.code;
    out.setRange(5, 5 + secretBox.cipherText.length, secretBox.cipherText);
    out.setRange(
      5 + secretBox.cipherText.length,
      out.length,
      secretBox.mac.bytes,
    );
    return out;
  }

  /// Decrypts a single frame body (`[1-byte frameType][ciphertext + 16-byte MAC]`).
  Future<DecryptedFrame> decodeFrameBody(Uint8List body) async {
    if (body.length < 1 + poly1305TagLength) {
      throw FrameAuthenticationException(
        'Frame body shorter than minimum MAC size.',
      );
    }

    final type = FrameType.fromCode(body[0]);
    final counter = _receiveCounter;
    final nonce = _counterToNonce(counter);
    final aad = _buildAad(type, counter);

    final cipherEnd = body.length - poly1305TagLength;
    final cipherText = body.sublist(1, cipherEnd);
    final macBytes = body.sublist(cipherEnd);

    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));

    try {
      final clear = await _chacha20Poly1305.decrypt(
        secretBox,
        secretKey: _sessionKeys.receiveSecretKey,
        aad: aad,
      );
      _receiveCounter++;
      return DecryptedFrame(
        type: type,
        counter: counter,
        payload: Uint8List.fromList(clear),
      );
    } on SecretBoxAuthenticationError {
      throw FrameAuthenticationException(
        'ChaCha20-Poly1305 authentication failed at counter=$counter (tamper or replay).',
      );
    }
  }

  /// Decodes a complete framed packet including the 4-byte length prefix.
  Future<DecryptedFrame> decodeFullPacket(Uint8List packet) async {
    if (packet.length < 4) {
      throw FrameAuthenticationException(
        'Packet shorter than 4-byte length prefix.',
      );
    }
    final declaredLength = ByteData.sublistView(
      packet,
      0,
      4,
    ).getUint32(0, Endian.big);
    if (declaredLength > maxFrameBodyBytes ||
        packet.length != 4 + declaredLength) {
      throw FrameAuthenticationException('Invalid packet length prefix.');
    }
    return decodeFrameBody(packet.sublist(4));
  }

  static Uint8List _counterToNonce(int counter) {
    final nonce = Uint8List(12);
    final view = ByteData.sublistView(nonce);
    // 4 zero bytes followed by 64-bit big-endian counter
    view.setUint32(0, 0, Endian.big);
    view.setUint64(4, counter, Endian.big);
    return nonce;
  }

  static Uint8List _buildAad(FrameType type, int counter) {
    final aad = Uint8List(9);
    aad[0] = type.code;
    ByteData.sublistView(aad, 1, 9).setUint64(0, counter, Endian.big);
    return aad;
  }
}

/// Incremental TCP stream reader that reassembles length-prefixed frames and decrypts them.
class EncryptedFrameStreamReader {
  EncryptedFrameStreamReader(this._codec);

  final EncryptedFrameCodec _codec;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  int? _expectedBodyLen;

  /// Feeds raw TCP bytes and yields 0..N decrypted frames in strict counter order.
  Future<List<DecryptedFrame>> addChunk(Uint8List chunk) async {
    _buffer.add(chunk);
    var available = _buffer.toBytes();
    var offset = 0;
    final frames = <DecryptedFrame>[];

    while (true) {
      if (_expectedBodyLen == null) {
        if (available.length - offset < 4) break;
        final len = ByteData.sublistView(
          available,
          offset,
          offset + 4,
        ).getUint32(0, Endian.big);
        if (len <= 0 || len > EncryptedFrameCodec.maxFrameBodyBytes) {
          throw FrameAuthenticationException(
            'Frame length out of bounds: $len',
          );
        }
        _expectedBodyLen = len;
        offset += 4;
      }

      final bodyLen = _expectedBodyLen!;
      if (available.length - offset < bodyLen) break;

      final body = available.sublist(offset, offset + bodyLen);
      offset += bodyLen;
      _expectedBodyLen = null;

      frames.add(await _codec.decodeFrameBody(body));
    }

    _buffer.clear();
    if (offset < available.length) {
      _buffer.add(available.sublist(offset));
    }
    return frames;
  }
}
