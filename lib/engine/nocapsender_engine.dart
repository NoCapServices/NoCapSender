import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/engine/connection/connection_manager.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/crypto/session_handshake.dart';
import 'package:nocapsender/engine/discovery/discovery_engine.dart';
import 'package:nocapsender/engine/pairing/qr_pairing_service.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';
import 'package:nocapsender/engine/text/text_bridge_engine.dart';
import 'package:nocapsender/engine/transfer/transfer_engine.dart';
import 'package:nocapsender/engine/trust/trust_and_permission_engine.dart';

/// Top-level facade wiring Phase 2 zero-trust cryptography, discovery, QR pairing,
/// link negotiation, chunked file transfer, and live keystroke injection.
class NoCapSenderEngine {
  NoCapSenderEngine._({
    required this.identityStore,
    required this.trustedPeers,
    required this.platformBridge,
    required this.trustEngine,
    required this.discovery,
    required this.qrPairing,
    required this.connectionManager,
    required this.transferEngine,
    required this.textBridge,
  });

  factory NoCapSenderEngine.create({
    KeyStorageBackend? keyStorage,
    PlatformBridge? platformBridge,
    String deviceId = 'nocap-local',
    String deviceName = 'NoCapSender',
    DevicePlatform localPlatform = DevicePlatform.windows,
    bool enableLanDiscoverySocket = true,
    int defaultListenPort = 48290,
  }) {
    final identityStore = IdentityKeyStore(storage: keyStorage);
    final trustedPeers = TrustedPeerRegistry();
    final bridge = platformBridge ?? MethodChannelPlatformBridge();
    final rateLimiter = HandshakeRateLimiter();
    final trustEngine = TrustAndPermissionEngine(registry: trustedPeers);
    final discovery = DiscoveryEngine(
      identityStore: identityStore,
      platformBridge: bridge,
      deviceId: deviceId,
      deviceName: deviceName,
      localPlatform: localPlatform,
      enableLanSocket: enableLanDiscoverySocket,
    );
    final qrPairing = QrPairingService(
      identityStore: identityStore,
      platformBridge: bridge,
    );
    final connectionManager = ConnectionManager(
      identityStore: identityStore,
      platformBridge: bridge,
      qrPairingService: qrPairing,
      rateLimiter: rateLimiter,
      defaultPort: defaultListenPort,
    );
    final transferEngine = TransferEngine(trustEngine: trustEngine);
    final textBridge = TextBridgeEngine(platformBridge: bridge);

    return NoCapSenderEngine._(
      identityStore: identityStore,
      trustedPeers: trustedPeers,
      platformBridge: bridge,
      trustEngine: trustEngine,
      discovery: discovery,
      qrPairing: qrPairing,
      connectionManager: connectionManager,
      transferEngine: transferEngine,
      textBridge: textBridge,
    );
  }

  final IdentityKeyStore identityStore;
  final TrustedPeerRegistry trustedPeers;
  final PlatformBridge platformBridge;
  final TrustAndPermissionEngine trustEngine;
  final DiscoveryEngine discovery;
  final QrPairingService qrPairing;
  final ConnectionManager connectionManager;
  final TransferEngine transferEngine;
  final TextBridgeEngine textBridge;

  Future<void> initialize() => identityStore.loadOrCreateIdentity();

  Future<void> dispose() async {
    await discovery.dispose();
    await connectionManager.dispose();
    await transferEngine.dispose();
    await textBridge.dispose();
  }
}
