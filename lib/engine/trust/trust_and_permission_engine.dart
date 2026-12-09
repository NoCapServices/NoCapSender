import 'dart:typed_data';

import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';

/// Decision returned by [TrustAndPermissionEngine] for incoming or outgoing operations.
enum TrustOutcome { autoAccept, requireUserConfirmation, reject }

class TrustEvaluation {
  const TrustEvaluation({
    required this.outcome,
    required this.isTrustedPeer,
    required this.reason,
    this.sasCode,
  });

  final TrustOutcome outcome;
  final bool isTrustedPeer;
  final String reason;
  final String? sasCode;
}

/// Enforces Ed25519 key pinning and user Sending/Receiving permission policies.
class TrustAndPermissionEngine {
  TrustAndPermissionEngine({required this._registry});

  final TrustedPeerRegistry _registry;

  ReceivePermissionPolicy receivePolicyForTrusted =
      ReceivePermissionPolicy.trustedDevices;
  ReceivePermissionPolicy receivePolicyForUnknown =
      ReceivePermissionPolicy.askEveryTransfer;
  SendPermissionPolicy sendPolicyForTrusted = SendPermissionPolicy.allowed;
  SendPermissionPolicy sendPolicyForUnknown = SendPermissionPolicy.askEveryTime;
  bool rememberPairedDevices = true;
  bool requireConfirmationForNewDevices = true;

  /// Evaluates whether an incoming connection/transfer from [remotePublicKey] may proceed.
  Future<TrustEvaluation> evaluateIncomingTransfer({
    required String peerId,
    required Uint8List remotePublicKey,
    required String sasCode,
  }) async {
    final bool isPinned;
    try {
      isPinned = await _registry.verifyPresentedKey(
        peerId: peerId,
        publicKeyBytes: remotePublicKey,
      );
    } on KeyPinningMismatchException catch (e) {
      return TrustEvaluation(
        outcome: TrustOutcome.reject,
        isTrustedPeer: false,
        reason:
            'Pinned Ed25519 key mismatch for ${e.peerId}. Possible impersonation blocked.',
        sasCode: sasCode,
      );
    }

    if (!isPinned) {
      if (receivePolicyForUnknown == ReceivePermissionPolicy.manualOnly) {
        return TrustEvaluation(
          outcome: TrustOutcome.reject,
          isTrustedPeer: false,
          reason:
              'Incoming transfers from unknown devices are set to Manual only.',
          sasCode: sasCode,
        );
      }
      return TrustEvaluation(
        outcome: TrustOutcome.requireUserConfirmation,
        isTrustedPeer: false,
        reason:
            'Unknown device requires explicit approval and SAS verification.',
        sasCode: sasCode,
      );
    }

    return switch (receivePolicyForTrusted) {
      ReceivePermissionPolicy.trustedDevices => TrustEvaluation(
        outcome: TrustOutcome.autoAccept,
        isTrustedPeer: true,
        reason: 'Verified pinned Ed25519 trusted peer.',
        sasCode: sasCode,
      ),
      ReceivePermissionPolicy.askEveryTransfer ||
      ReceivePermissionPolicy.alwaysAsk => TrustEvaluation(
        outcome: TrustOutcome.requireUserConfirmation,
        isTrustedPeer: true,
        reason: 'Policy requires confirmation for every transfer.',
        sasCode: sasCode,
      ),
      ReceivePermissionPolicy.manualOnly => TrustEvaluation(
        outcome: TrustOutcome.reject,
        isTrustedPeer: true,
        reason: 'Receiving policy is set to Manual only.',
        sasCode: sasCode,
      ),
    };
  }

  /// Evaluates outgoing send permission toward [remotePublicKey].
  Future<TrustEvaluation> evaluateOutgoingSend({
    required String peerId,
    required Uint8List remotePublicKey,
  }) async {
    final isPinned = await _registry.verifyPresentedKey(
      peerId: peerId,
      publicKeyBytes: remotePublicKey,
    );
    if (isPinned) {
      return TrustEvaluation(
        outcome: sendPolicyForTrusted == SendPermissionPolicy.allowed
            ? TrustOutcome.autoAccept
            : TrustOutcome.requireUserConfirmation,
        isTrustedPeer: true,
        reason: 'Trusted device policy: ${sendPolicyForTrusted.label}',
      );
    }

    return TrustEvaluation(
      outcome:
          sendPolicyForUnknown == SendPermissionPolicy.allowed &&
              !requireConfirmationForNewDevices
          ? TrustOutcome.autoAccept
          : TrustOutcome.requireUserConfirmation,
      isTrustedPeer: false,
      reason: 'Unknown device policy: ${sendPolicyForUnknown.label}',
    );
  }

  /// Pins a verified peer's Ed25519 public key when the user selects "Trust this device".
  Future<PinnedPeerIdentity?> recordTrustedPeerIfAllowed({
    required String peerId,
    required String displayName,
    required Uint8List publicKeyBytes,
    required bool userRequestedTrust,
  }) async {
    if (!userRequestedTrust || !rememberPairedDevices) return null;
    return _registry.pinPeer(
      peerId: peerId,
      displayName: displayName,
      publicKeyBytes: publicKeyBytes,
    );
  }
}
