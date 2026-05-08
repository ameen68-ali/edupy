import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsService extends ChangeNotifier {
  SettingsService._();

  static final SettingsService instance = SettingsService._();

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeName = prefs.getString(_kThemeMode);
    instance._themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == themeName,
      orElse: () => ThemeMode.system,
    );
    instance._cellTimeoutSeconds = prefs.getInt(_kCellTimeout)?.clamp(30, 600) ?? 125;
    instance._editorFontSize = prefs.getDouble(_kEditorFontSize)?.clamp(11, 22) ?? 14;
    instance._indentSize = prefs.getInt(_kIndentSize)?.clamp(2, 8) ?? 4;
    instance._defaultNewCellIsMarkdown =
        prefs.getBool(_kDefaultMarkdown) ?? false;
    instance._onboardingDone = prefs.getBool(_kOnboarding) ?? false;
    instance._favoriteIds
      ..clear()
      ..addAll(prefs.getStringList(_kFavorites) ?? <String>[]);
    instance._lastOpenedProjectId = prefs.getString(_kLastProject);
    instance._editorLineWrap = prefs.getBool(_kEditorLineWrap) ?? false;
    instance._markdownSplitPreview =
        prefs.getBool(_kMarkdownSplitPreview) ?? false;
    instance._debugKernelLogging = prefs.getBool(_kDebugKernelLog) ?? false;
    instance.notifyListeners();
  }

  static const _kThemeMode = 'theme_mode';
  static const _kCellTimeout = 'cell_timeout_sec';
  static const _kEditorFontSize = 'editor_font_size';
  static const _kIndentSize = 'indent_size';
  static const _kDefaultMarkdown = 'default_new_cell_markdown';
  static const _kOnboarding = 'onboarding_done';
  static const _kFavorites = 'favorite_project_ids';
  static const _kLastProject = 'last_opened_project_id';
  static const _kEditorLineWrap = 'editor_line_wrap';
  static const _kMarkdownSplitPreview = 'markdown_split_preview';
  static const _kDebugKernelLog = 'debug_kernel_log';

  ThemeMode _themeMode = ThemeMode.system;
  int _cellTimeoutSeconds = 125;
  double _editorFontSize = 14;
  int _indentSize = 4;
  bool _defaultNewCellIsMarkdown = false;
  bool _onboardingDone = false;
  final Set<String> _favoriteIds = <String>{};
  String? _lastOpenedProjectId;
  bool _editorLineWrap = false;
  bool _markdownSplitPreview = false;
  bool _debugKernelLogging = false;

  ThemeMode get themeMode => _themeMode;
  int get cellTimeoutSeconds => _cellTimeoutSeconds;
  double get editorFontSize => _editorFontSize;
  int get indentSize => _indentSize;
  bool get defaultNewCellIsMarkdown => _defaultNewCellIsMarkdown;
  bool get onboardingDone => _onboardingDone;
  Set<String> get favoriteIds => Set<String>.unmodifiable(_favoriteIds);
  String? get lastOpenedProjectId => _lastOpenedProjectId;
  bool get editorLineWrap => _editorLineWrap;
  bool get markdownSplitPreview => _markdownSplitPreview;
  bool get debugKernelLogging => _debugKernelLogging;

  Future<void> setThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kThemeMode, mode.name);
    _themeMode = mode;
    notifyListeners();
  }

  Future<void> setCellTimeoutSeconds(int seconds) async {
    final v = seconds.clamp(30, 600);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kCellTimeout, v);
    _cellTimeoutSeconds = v;
    notifyListeners();
  }

  Future<void> setEditorFontSize(double size) async {
    final v = size.clamp(11, 22).toDouble();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kEditorFontSize, v);
    _editorFontSize = v;
    notifyListeners();
  }

  Future<void> setIndentSize(int size) async {
    final v = size.clamp(2, 8);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kIndentSize, v);
    _indentSize = v;
    notifyListeners();
  }

  Future<void> setDefaultNewCellIsMarkdown(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDefaultMarkdown, value);
    _defaultNewCellIsMarkdown = value;
    notifyListeners();
  }

  Future<void> setOnboardingDone(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboarding, value);
    _onboardingDone = value;
    notifyListeners();
  }

  Future<void> setLastOpenedProjectId(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null || id.isEmpty) {
      await prefs.remove(_kLastProject);
      _lastOpenedProjectId = null;
    } else {
      await prefs.setString(_kLastProject, id);
      _lastOpenedProjectId = id;
    }
    notifyListeners();
  }

  bool isFavorite(String projectId) => _favoriteIds.contains(projectId);

  Future<void> setEditorLineWrap(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEditorLineWrap, value);
    _editorLineWrap = value;
    notifyListeners();
  }

  Future<void> setMarkdownSplitPreview(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kMarkdownSplitPreview, value);
    _markdownSplitPreview = value;
    notifyListeners();
  }

  Future<void> setDebugKernelLogging(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDebugKernelLog, value);
    _debugKernelLogging = value;
    notifyListeners();
  }

  Future<void> toggleFavorite(String projectId) async {
    final prefs = await SharedPreferences.getInstance();
    if (_favoriteIds.contains(projectId)) {
      _favoriteIds.remove(projectId);
    } else {
      _favoriteIds.add(projectId);
    }
    await prefs.setStringList(_kFavorites, _favoriteIds.toList());
    notifyListeners();
  }
}
