import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted Transfer History controller populated exclusively from real transfers.
class HistoryController extends ChangeNotifier {
  HistoryController({this._prefs});

  static const String _prefKey = 'nocapsender.transfer_history';

  SharedPreferences? _prefs;
  final List<TransferHistoryEntry> _entries = <TransferHistoryEntry>[];

  List<TransferHistoryEntry> get entries =>
      List<TransferHistoryEntry>.unmodifiable(_entries);

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getStringList(_prefKey);
    if (raw == null) return;
    _entries.clear();
    for (final item in raw) {
      try {
        final m = jsonDecode(item) as Map<String, dynamic>;
        _entries.add(
          TransferHistoryEntry(
            id: m['id'] as String,
            direction: m['direction'] == 'outgoing'
                ? TransferDirection.outgoing
                : TransferDirection.incoming,
            summary: m['summary'] as String,
            fileCount: m['fileCount'] as int,
            totalBytes: m['totalBytes'] as int,
            peerName: m['peerName'] as String,
            timestampLabel: m['timestampLabel'] as String,
            status: TransferStatus.values.firstWhere(
              (s) => s.name == m['status'],
              orElse: () => TransferStatus.completed,
            ),
          ),
        );
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> addEntry(TransferHistoryEntry entry) async {
    _entries.insert(0, entry);
    notifyListeners();
    await _persist();
  }

  Future<void> clearHistory() async {
    _entries.clear();
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.remove(_prefKey);
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    final serialized = _entries
        .map(
          (e) => jsonEncode(<String, dynamic>{
            'id': e.id,
            'direction': e.direction.name,
            'summary': e.summary,
            'fileCount': e.fileCount,
            'totalBytes': e.totalBytes,
            'peerName': e.peerName,
            'timestampLabel': e.timestampLabel,
            'status': e.status.name,
          }),
        )
        .toList(growable: false);
    await _prefs!.setStringList(_prefKey, serialized);
  }

  static String formatTimestamp(DateTime dt) {
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.month}/${dt.day} $hour12:$min $period';
  }
}
