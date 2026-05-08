String sanitizeProjectName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) {
    return 'Project';
  }
  return trimmed.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}

String sanitizeFileName(String name, {String fallback = 'file'}) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) {
    return fallback;
  }
  return trimmed.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}
