import 'settings_service.dart';

/// Lightweight ring-buffer log for diagnosing kernel/channel issues when enabled.
class KernelDebugLog {
  KernelDebugLog._();

  static final List<String> _lines = <String>[];
  static const int _maxLines = 200;

  static void append(String line) {
    if (!SettingsService.instance.debugKernelLogging) {
      return;
    }
    final ts = DateTime.now().toIso8601String();
    _lines.add('[$ts] $line');
    while (_lines.length > _maxLines) {
      _lines.removeAt(0);
    }
  }

  static String dump() => _lines.join('\n');

  static void clear() => _lines.clear();
}
