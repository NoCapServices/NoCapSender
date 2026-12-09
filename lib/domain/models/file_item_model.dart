/// Categories represented in the 2x2 Send file category grid.
enum FileCategory {
  photos('Photos', 'Images & pictures'),
  videos('Videos', 'Video files'),
  documents('Documents', 'PDF, DOC & more'),
  other('Other files', 'Browse storage');

  const FileCategory(this.label, this.subtitle);

  final String label;
  final String subtitle;
}

/// Immutable selected file entry displayed in the Selected Files card.
class SelectedFileItem {
  const SelectedFileItem({
    required this.id,
    required this.name,
    required this.category,
    required this.sizeBytes,
    this.path,
    this.sha256,
  });

  final String id;
  final String name;
  final FileCategory category;
  final int sizeBytes;
  final String? path;
  final String? sha256;

  String get formattedSize => formatByteSize(sizeBytes);
}

/// Formats raw byte counts into human-readable units (B, KB, MB, GB).
String formatByteSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
