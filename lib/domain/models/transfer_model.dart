/// Direction of a transfer session or history entry.
enum TransferDirection { outgoing, incoming }

/// Lifecycle state of an active transfer.
enum TransferStatus {
  idle,
  awaitingApproval,
  inProgress,
  completed,
  failed,
  cancelled,
}

/// Live transfer progress model for Send and Receive screens.
class ActiveTransfer {
  const ActiveTransfer({
    required this.id,
    required this.direction,
    required this.peerName,
    required this.fileCount,
    required this.totalBytes,
    required this.transferredBytes,
    required this.speedMBps,
    required this.etaSeconds,
    required this.status,
  });

  final String id;
  final TransferDirection direction;
  final String peerName;
  final int fileCount;
  final int totalBytes;
  final int transferredBytes;
  final double speedMBps;
  final int etaSeconds;
  final TransferStatus status;

  double get progress =>
      totalBytes <= 0 ? 0.0 : (transferredBytes / totalBytes).clamp(0.0, 1.0);

  String get etaFormatted {
    if (etaSeconds <= 0) return 'Done';
    if (etaSeconds < 60) return '${etaSeconds}s left';
    final mins = etaSeconds ~/ 60;
    final secs = etaSeconds % 60;
    return '${mins}m ${secs}s left';
  }

  ActiveTransfer copyWith({
    int? transferredBytes,
    double? speedMBps,
    int? etaSeconds,
    TransferStatus? status,
  }) {
    return ActiveTransfer(
      id: id,
      direction: direction,
      peerName: peerName,
      fileCount: fileCount,
      totalBytes: totalBytes,
      transferredBytes: transferredBytes ?? this.transferredBytes,
      speedMBps: speedMBps ?? this.speedMBps,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      status: status ?? this.status,
    );
  }
}

/// Completed, failed, or cancelled transfer record for History screen.
class TransferHistoryEntry {
  const TransferHistoryEntry({
    required this.id,
    required this.direction,
    required this.summary,
    required this.fileCount,
    required this.totalBytes,
    required this.peerName,
    required this.timestampLabel,
    required this.status,
  });

  final String id;
  final TransferDirection direction;
  final String summary;
  final int fileCount;
  final int totalBytes;
  final String peerName;
  final String timestampLabel;
  final TransferStatus status;
}
