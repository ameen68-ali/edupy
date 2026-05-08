import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/notebook_models.dart';
import '../utils/name_sanitizer.dart';
import 'ipynb_converter.dart';

class ProjectStore {
  static const String _projectsDirName = 'notebooks';
  static const String _legacyProjectsDirName = 'projects';
  static const String _notebookFileName = 'notebook.json';
  static Directory? _baseDirOverride;

  @visibleForTesting
  static void setBaseDirForTesting(Directory dir) {
    _baseDirOverride = dir;
  }

  @visibleForTesting
  static void clearBaseDirOverride() {
    _baseDirOverride = null;
  }

  static Future<Directory> _projectsDir() async {
    final base = _baseDirOverride ?? await getApplicationDocumentsDirectory();
    final legacy = Directory(p.join(base.path, _legacyProjectsDirName));
    final notebooks = Directory(p.join(base.path, _projectsDirName));
    if (!notebooks.existsSync() && legacy.existsSync()) {
      legacy.renameSync(notebooks.path);
    }
    if (!notebooks.existsSync()) {
      notebooks.createSync(recursive: true);
    }
    return notebooks;
  }

  static Future<File> exportProjectZip(ProjectInfo project) async {
    final projectDir = Directory(project.path);
    final archive = Archive();
    if (!projectDir.existsSync()) {
      throw StateError('Project directory not found');
    }
    final entities = projectDir.listSync(recursive: true, followLinks: false);
    for (final entity in entities) {
      if (entity is File) {
        final relative = p.relative(entity.path, from: projectDir.path);
        final normalized = p.posix.normalize(relative.replaceAll('\\', '/'));
        final bytes = entity.readAsBytesSync();
        archive.addFile(ArchiveFile(normalized, bytes.length, bytes));
      }
    }

    final zipped = ZipEncoder().encode(archive);
    if (zipped == null) {
      throw StateError('Failed to create zip');
    }
    final tmpDir = await getTemporaryDirectory();
    final safeName = sanitizeProjectName(project.name);
    final zipFile = File(
      p.join(tmpDir.path, '${safeName.isEmpty ? 'project' : safeName}.zip'),
    );
    await zipFile.writeAsBytes(zipped, flush: true);
    return zipFile;
  }

  static Future<List<ProjectInfo>> listProjects() async {
    final projectsDir = await _projectsDir();
    final dirs = projectsDir.listSync().whereType<Directory>().toList();
    final projects = <ProjectInfo>[];
    for (final dir in dirs) {
      final notebookJson = _readOrCreateNotebook(dir, dir.basename);
      final info = _infoFromNotebook(dir, notebookJson);
      projects.add(info);
    }
    return projects;
  }

  static Future<ProjectInfo> createProject(String name) async {
    final projectsDir = await _projectsDir();
    final sanitized = sanitizeProjectName(name);
    final projectId = _resolveUniqueName(projectsDir, sanitized);
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    _ensureProjectStructure(projectDir);
    final notebookJson = _defaultNotebookJson(
      projectId,
      name.trim().isEmpty ? projectId : name.trim(),
    );
    _writeNotebook(projectDir, notebookJson);
    return _infoFromNotebook(projectDir, notebookJson);
  }

  static Future<void> deleteProject(String projectId) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    if (projectDir.existsSync()) {
      projectDir.deleteSync(recursive: true);
    }
  }

  static Future<void> renameProject(String projectId, String newName) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    if (!projectDir.existsSync()) {
      return;
    }
    final notebookJson = _readOrCreateNotebook(projectDir, projectId);
    final map = _safeJsonDecode(notebookJson) ?? <String, dynamic>{};
    map['name'] = newName;
    map['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    _writeNotebook(projectDir, jsonEncode(map));
  }

  static Future<ProjectInfo> getProjectInfo(String projectId) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    _ensureProjectStructure(projectDir);
    final notebookJson = _readOrCreateNotebook(projectDir, projectId);
    return _infoFromNotebook(projectDir, notebookJson);
  }

  static Future<List<ProjectFileEntry>> listFiles(
    String projectId,
    String relativeDir,
  ) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    final safeDir = _resolveProjectPath(projectDir, relativeDir);
    if (safeDir == null) {
      return <ProjectFileEntry>[];
    }
    final targetDir = Directory(safeDir.path);
    if (!targetDir.existsSync()) {
      return <ProjectFileEntry>[];
    }
    final files = targetDir.listSync().toList();
    return files.map((file) {
      final name = p.basename(file.path);
      final base = _trimTrailingSlash(relativeDir);
      final rel = p.posix.normalize('${base.isEmpty ? '' : '$base/'}$name');
      return ProjectFileEntry(
        name: name,
        relativePath: rel,
        size: file is File ? file.lengthSync() : 0,
        isDir: file is Directory,
      );
    }).toList();
  }

  static Future<void> deleteProjectFile(
    String projectId,
    String relativePath,
  ) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    final target = _resolveProjectPath(projectDir, relativePath);
    if (target == null || !target.existsSync()) {
      return;
    }
    try {
      target.deleteSync();
    } catch (_) {
      rethrow;
    }
  }

  static Future<void> renameProjectFile(
    String projectId,
    String relativePath,
    String newName,
  ) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    final target = _resolveProjectPath(projectDir, relativePath);
    if (target == null || !target.existsSync()) {
      return;
    }
    final safeName = _sanitizeFileName(newName);
    if (safeName.isEmpty) {
      return;
    }
    final parent = target.parent;
    final newPath = File(p.join(parent.path, safeName));
    final projectPath = p.normalize(projectDir.path);
    final newNorm = p.normalize(newPath.path);
    if (!p.isWithin(projectPath, newNorm) && !p.equals(projectPath, newNorm)) {
      return;
    }
    if (newPath.existsSync()) {
      throw StateError('A file with that name already exists.');
    }
    target.renameSync(newPath.path);
  }

  static Future<void> importFile(
    String projectId,
    String filename,
    List<int> bytes, {
    String targetSubdir = 'data',
  }) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    final safeName = _sanitizeFileName(filename);
    final base = _trimTrailingSlash(targetSubdir);
    final relative = p.posix.normalize(
      '${base.isEmpty ? '' : '$base/'}$safeName',
    );
    final target = _resolveProjectPath(projectDir, relative);
    if (target == null) {
      return;
    }
    target.parent.createSync(recursive: true);
    File(target.path).writeAsBytesSync(bytes, flush: true);
  }

  static Future<Uint8List> readFile(
    String projectId,
    String relativePath,
  ) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    final target = _resolveProjectPath(projectDir, relativePath);
    if (target == null || !target.existsSync()) {
      return Uint8List(0);
    }
    return target.readAsBytesSync();
  }

  static Future<void> clearOutputFiles(String projectId) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    final outputsPath = _resolveProjectPath(projectDir, 'outputs');
    if (outputsPath == null || !outputsPath.existsSync()) {
      return;
    }
    final outputsDir = Directory(outputsPath.path);
    if (!outputsDir.existsSync()) {
      return;
    }
    for (final entity in outputsDir.listSync(recursive: true, followLinks: false)) {
      try {
        if (entity is File) {
          entity.deleteSync();
        } else if (entity is Directory && entity.path != outputsDir.path) {
          entity.deleteSync(recursive: true);
        }
      } catch (_) {
        // Ignore individual deletion failures.
      }
    }
  }

  static Future<void> saveNotebook(
    String projectId,
    String notebookJson,
  ) async {
    final projectsDir = await _projectsDir();
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    _ensureProjectStructure(projectDir);
    _writeNotebook(projectDir, notebookJson);
  }

  static Future<String> importProjectZip(XFile zipFile) async {
    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final projectName =
        _extractProjectName(archive) ??
        p.basenameWithoutExtension(zipFile.name);
    final sanitized = sanitizeProjectName(projectName);
    final projectsDir = await _projectsDir();
    final projectId = _resolveUniqueName(projectsDir, sanitized);
    final targetDir = Directory(p.join(projectsDir.path, projectId));
    targetDir.createSync(recursive: true);

    final rootPrefix = _detectRootPrefix(archive);
    for (final entry in archive) {
      if (entry.name.isEmpty) {
        continue;
      }
      var entryName = entry.name;
      if (rootPrefix != null && entryName.startsWith(rootPrefix)) {
        entryName = entryName.substring(rootPrefix.length);
      }
      if (entryName.isEmpty) {
        continue;
      }
      final safeName = _sanitizeArchivePath(entryName);
      if (safeName == null) {
        continue;
      }
      final outPath = p.normalize(p.join(targetDir.path, safeName));
      if (!p.isWithin(targetDir.path, outPath) &&
          !p.equals(targetDir.path, outPath)) {
        continue;
      }
      if (!entry.isFile) {
        Directory(outPath).createSync(recursive: true);
      } else {
        File(outPath)
          ..createSync(recursive: true)
          ..writeAsBytesSync(entry.content as List<int>, flush: true);
      }
    }
    _ensureProjectStructure(targetDir);
    _syncNotebookMetadata(targetDir, projectId, sanitized);
    return projectId;
  }

  static Future<String> importIpynb(XFile ipynbFile) async {
    final bytes = await ipynbFile.readAsBytes();
    final jsonMap = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final projectsDir = await _projectsDir();
    final baseName = sanitizeProjectName(
      p.basenameWithoutExtension(ipynbFile.name),
    );
    final projectId = _resolveUniqueName(projectsDir, baseName);
    final projectDir = Directory(p.join(projectsDir.path, projectId));
    projectDir.createSync(recursive: true);
    _ensureProjectStructure(projectDir);

    final doc = IpynbConverter.fromIpynb(
      jsonMap,
      projectId: projectId,
      name: projectId,
      projectDir: projectDir,
    );
    final notebookFile = File(p.join(projectDir.path, _notebookFileName));
    notebookFile.writeAsStringSync(jsonEncode(doc.toJson()));
    return projectId;
  }

  static String _resolveUniqueName(Directory root, String baseName) {
    var candidate = baseName.isEmpty ? 'Project' : baseName;
    var counter = 1;
    while (Directory(p.join(root.path, candidate)).existsSync()) {
      candidate = '${baseName}_$counter';
      counter += 1;
    }
    return candidate;
  }

  static String? _extractProjectName(Archive archive) {
    for (final entry in archive) {
      if (entry.isFile && entry.name.endsWith('notebook.json')) {
        final contents = utf8.decode(entry.content as List<int>);
        final jsonMap = jsonDecode(contents) as Map<String, dynamic>;
        return jsonMap['name'] as String?;
      }
    }
    return null;
  }

  static String? _detectRootPrefix(Archive archive) {
    final names = archive.files
        .map((file) => file.name)
        .where((name) => name.isNotEmpty)
        .toList();
    if (names.isEmpty) {
      return null;
    }
    final firstSegment = names.first.split('/').first;
    if (names.every((name) => name.startsWith('$firstSegment/'))) {
      return '$firstSegment/';
    }
    return null;
  }

  static String? _sanitizeArchivePath(String entryName) {
    final normalized = p.posix.normalize(entryName);
    if (normalized.startsWith('../') ||
        normalized == '..' ||
        p.posix.isAbsolute(normalized)) {
      return null;
    }
    return normalized;
  }

  static void _ensureProjectStructure(Directory projectDir) {
    Directory(p.join(projectDir.path, 'data')).createSync(recursive: true);
    Directory(p.join(projectDir.path, 'outputs')).createSync(recursive: true);
    Directory(p.join(projectDir.path, '.cache')).createSync(recursive: true);
  }

  static void _syncNotebookMetadata(
    Directory projectDir,
    String projectId,
    String name,
  ) {
    final file = File(p.join(projectDir.path, _notebookFileName));
    if (!file.existsSync()) {
      final doc = NotebookDocument.empty(id: projectId, name: name);
      file.writeAsStringSync(jsonEncode(doc.toJson()));
      return;
    }
    final jsonMap = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    jsonMap['id'] = projectId;
    jsonMap['name'] = name;
    jsonMap['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    file.writeAsStringSync(jsonEncode(jsonMap));
  }

  static ProjectInfo _infoFromNotebook(
    Directory projectDir,
    String notebookJson,
  ) {
    final map = _safeJsonDecode(notebookJson) ?? <String, dynamic>{};
    final id = map['id'] as String? ?? p.basename(projectDir.path);
    final name = map['name'] as String? ?? id;
    return ProjectInfo(
      id: id,
      name: name,
      path: projectDir.path,
      dataPath: p.join(projectDir.path, 'data'),
      outputsPath: p.join(projectDir.path, 'outputs'),
      notebookJson: notebookJson,
    );
  }

  static String _readOrCreateNotebook(
    Directory projectDir,
    String fallbackName,
  ) {
    final file = File(p.join(projectDir.path, _notebookFileName));
    if (!file.existsSync()) {
      final notebookJson = _defaultNotebookJson(
        projectDir.basename,
        fallbackName,
      );
      _writeNotebook(projectDir, notebookJson);
      return notebookJson;
    }
    try {
      return file.readAsStringSync();
    } catch (_) {
      final notebookJson = _defaultNotebookJson(
        projectDir.basename,
        fallbackName,
      );
      _writeNotebook(projectDir, notebookJson);
      return notebookJson;
    }
  }

  static void _writeNotebook(Directory projectDir, String notebookJson) {
    final file = File(p.join(projectDir.path, _notebookFileName));
    file.writeAsStringSync(notebookJson, flush: true);
  }

  static Map<String, dynamic>? _safeJsonDecode(String source) {
    try {
      final decoded = jsonDecode(source);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static String _defaultNotebookJson(String id, String name) {
    final doc = NotebookDocument.empty(id: id, name: name);
    return jsonEncode(doc.toJson());
  }

  static String _sanitizeFileName(String name) {
    return sanitizeFileName(p.basename(name));
  }

  static File? _resolveProjectPath(Directory projectDir, String relativePath) {
    final normalized = p.posix.normalize(relativePath.replaceAll('\\', '/'));
    if (normalized.startsWith('../') ||
        normalized == '..' ||
        p.posix.isAbsolute(normalized)) {
      return null;
    }
    final target = File(p.join(projectDir.path, normalized));
    final projectPath = p.normalize(projectDir.path);
    final targetPath = p.normalize(target.path);
    if (!p.isWithin(projectPath, targetPath) &&
        !p.equals(projectPath, targetPath)) {
      return null;
    }
    return target;
  }

  static String _trimTrailingSlash(String value) {
    var trimmed = value.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}

extension on Directory {
  String get basename => p.basename(path);
}
