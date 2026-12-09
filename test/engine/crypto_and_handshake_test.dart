import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nocapsender/engine/crypto/encrypted_frame_codec.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/crypto/session_handshake.dart';

void main() {
  group('IdentityKeyStore & TOFU Pinning', () {
    test('persists Ed25519 identity and detects pinned key mismatch', () async {
      final storage = InMemoryKeyStorageBackend();
      final store1 = IdentityKeyStore(storage: storage);
      await store1.loadOrCreateIdentity();

      final store1Reloaded = IdentityKeyStore(storage: storage);
      await store1Reloaded.loadOrCreateIdentity();
      expect(store1Reloaded.fingerprint, store1.fingerprint);

      final store2 = IdentityKeyStore(storage: InMemoryKeyStorageBackend());
      await store2.loadOrCreateIdentity();

      final registry = TrustedPeerRegistry();
      await registry.pinPeer(
        peerId: 'peer-pixel',
        displayName: 'Pixel 9 Pro',
        publicKeyBytes: store1.publicKey.bytes,
      );

      expect(
        await registry.verifyPresentedKey(
          peerId: 'peer-pixel',
          publicKeyBytes: store1.publicKey.bytes,
        ),
        isTrue,
      );

      expect(
        () => registry.verifyPresentedKey(
          peerId: 'peer-pixel',
          publicKeyBytes: store2.publicKey.bytes,
        ),
        throwsA(isA<KeyPinningMismatchException>()),
      );
    });
  });

  group('X25519 + Ed25519 Handshake & ChaCha20-Poly1305 Codec', () {
    test('derives matching session keys & 6-digit SAS, rejects tampering & replay, and zeroizes', () async {
      final aliceStore = IdentityKeyStore(storage: InMemoryKeyStorageBackend());
      final bobStore = IdentityKeyStore(storage: InMemoryKeyStorageBackend());
      await aliceStore.loadOrCreateIdentity();
      await bobStore.loadOrCreateIdentity();

      final aliceHandshake = SessionHandshake(identityStore: aliceStore);
      final bobHandshake = SessionHandshake(identityStore: bobStore);

      final init = await aliceHandshake.createInitiatorHello();
      final resp = await bobHandshake.respondToInitiator(
        initiatorHello: init.hello,
        peerAddressKey: '192.168.1.50',
      );
      final aliceKeys = await aliceHandshake.completeInitiator(
        initiatorHello: init.hello,
        initiatorEphemeralKeyPair: init.ephemeralKeyPair,
        responderHello: resp.responderHello,
        peerAddressKey: '192.168.1.51',
      );
      final bobKeys = resp.keys;

      // Matching SAS & transcript hash
      expect(aliceKeys.sasCode, bobKeys.sasCode);
      expect(aliceKeys.sasCode, matches(RegExp(r'^\d{3} \d{3}$')));
      expect(aliceKeys.transcriptHash, bobKeys.transcriptHash);

      // Bidirectional ChaCha20-Poly1305 authenticated framing
      final aliceCodec = EncryptedFrameCodec(aliceKeys);
      final bobCodec = EncryptedFrameCodec(bobKeys);

      final packet0 = await aliceCodec.encodeFrame(
        FrameType.controlJson,
        utf8.encode('{"msg":"hello"}'),
      );
      final packet1 = await aliceCodec.encodeFrame(
        FrameType.liveText,
        utf8.encode('typed text'),
      );

      final decoded0 = await bobCodec.decodeFullPacket(packet0);
      expect(decoded0.type, FrameType.controlJson);
      expect(utf8.decode(decoded0.payload), '{"msg":"hello"}');

      // Replay of packet0 at counter=1 must fail authentication!
      await expectLater(
        () => bobCodec.decodeFullPacket(packet0),
        throwsA(isA<FrameAuthenticationException>()),
      );

      // Tampering with ciphertext byte of packet1 must fail authentication!
      final tampered = Uint8List.fromList(packet1);
      tampered[6] ^= 0xFF;
      await expectLater(
        () => bobCodec.decodeFullPacket(tampered),
        throwsA(isA<FrameAuthenticationException>()),
      );

      // Valid packet1 still succeeds at counter=1
      final decoded1 = await bobCodec.decodeFullPacket(packet1);
      expect(utf8.decode(decoded1.payload), 'typed text');

      // Zeroization clears keys in RAM
      aliceKeys.zeroize();
      bobKeys.zeroize();
      expect(aliceKeys.isZeroized, isTrue);
      expect(() => aliceKeys.sendSecretKey, throwsStateError);
    });

    test('rate-limits peer after 3 failed cryptographic handshakes', () async {
      final aliceStore = IdentityKeyStore(storage: InMemoryKeyStorageBackend());
      final bobStore = IdentityKeyStore(storage: InMemoryKeyStorageBackend());
      await aliceStore.loadOrCreateIdentity();
      await bobStore.loadOrCreateIdentity();

      final limiter = HandshakeRateLimiter(maxFailures: 3);
      final bobHandshake = SessionHandshake(
        identityStore: bobStore,
        rateLimiter: limiter,
      );
      final aliceHandshake = SessionHandshake(identityStore: aliceStore);

      final validInit = await aliceHandshake.createInitiatorHello();
      // Corrupt signature
      final badSig = Uint8List.fromList(validInit.hello.signature);
      badSig[0] ^= 0xFF;
      final badHello = HandshakeHelloMessage(
        role: validInit.hello.role,
        ephemeralPublicKey: validInit.hello.ephemeralPublicKey,
        identityPublicKey: validInit.hello.identityPublicKey,
        nonce: validInit.hello.nonce,
        timestampMs: validInit.hello.timestampMs,
        signature: badSig,
      );

      for (var i = 0; i < 3; i++) {
        await expectLater(
          () => bobHandshake.respondToInitiator(
            initiatorHello: badHello,
            peerAddressKey: '192.168.1.99',
          ),
          throwsA(isA<HandshakeException>()),
        );
      }

      // 4th attempt is blocked by rate limiter before even checking signature
      await expectLater(
        () => bobHandshake.respondToInitiator(
          initiatorHello: validInit.hello,
          peerAddressKey: '192.168.1.99',
        ),
        throwsA(isA<HandshakeRateLimitException>()),
      );
    });
  });
}
