import 'package:shared_preferences/shared_preferences.dart';

/// Persists hints so we can warn after an abrupt exit with unsaved edits.
class RecoveryService {
  RecoveryService._();

  static const _kDirtyPrefix = 'edupy_notebook_dirty_';
  static const _kPendingPrefix = 'edupy_recovery_pending_';

  static Future<void> markDirty(String projectId) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('$_kDirtyPrefix$projectId', true);
  }

  static Future<void> clearDirty(String projectId) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('$_kDirtyPrefix$projectId', false);
    await p.remove('$_kPendingPrefix$projectId');
  }

  static Future<bool> hasPendingReminder(String projectId) async {
    final p = await SharedPreferences.getInstance();
    return p.getBool('$_kPendingPrefix$projectId') ?? false;
  }

  static Future<void> dismissReminder(String projectId) async {
    final p = await SharedPreferences.getInstance();
    await p.remove('$_kPendingPrefix$projectId');
  }

  /// Called from [NotebookScreen.dispose] when there were edits not flushed to disk.
  static Future<void> flagSuddenExitIfDirty(String projectId, bool dirty) async {
    if (!dirty) {
      return;
    }
    final p = await SharedPreferences.getInstance();
    await p.setBool('$_kPendingPrefix$projectId', true);
  }
}
