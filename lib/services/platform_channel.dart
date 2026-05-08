import 'package:flutter/services.dart';

import '../models/notebook_models.dart';

class PlatformChannel {
  static const MethodChannel _channel = MethodChannel('edupy/kernel');

  static Future<void> setBaseDir(String path) async {
    await _channel.invokeMethod('setBaseDir', {'path': path});
  }

  static Future<ProjectInfo> projectCreate(String name) async {
    final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'projectCreate',
      {'name': name},
    );
    return ProjectInfo.fromMap(map ?? <dynamic, dynamic>{});
  }

  static Future<List<ProjectInfo>> projectList() async {
    final list = await _channel.invokeMethod<List<dynamic>>('projectList');
    return (list ?? <dynamic>[])
        .map((item) => ProjectInfo.fromMap(item as Map<dynamic, dynamic>))
        .toList();
  }

  static Future<void> projectDelete(String projectId) async {
    await _channel.invokeMethod('projectDelete', {'projectId': projectId});
  }

  static Future<void> projectRename(String projectId, String newName) async {
    await _channel.invokeMethod('projectRename', {
      'projectId': projectId,
      'newName': newName,
    });
  }

  static Future<ProjectInfo> projectGetInfo(String projectId) async {
    final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'projectGetInfo',
      {'projectId': projectId},
    );
    return ProjectInfo.fromMap(map ?? <dynamic, dynamic>{});
  }

  static Future<List<ProjectFileEntry>> projectListFiles(
    String projectId,
    String relativeDir,
  ) async {
    final list = await _channel.invokeMethod<List<dynamic>>(
      'projectListFiles',
      {'projectId': projectId, 'relativeDir': relativeDir},
    );
    return (list ?? <dynamic>[])
        .map((item) => ProjectFileEntry.fromMap(item as Map<dynamic, dynamic>))
        .toList();
  }

  static Future<void> projectImportFile(
    String projectId,
    String filename,
    Uint8List bytes, {
    String targetSubdir = 'data',
  }) async {
    await _channel.invokeMethod('projectImportFile', {
      'projectId': projectId,
      'filename': filename,
      'bytes': bytes,
      'targetSubdir': targetSubdir,
    });
  }

  static Future<Uint8List> projectReadFile(
    String projectId,
    String relativePath,
  ) async {
    final bytes = await _channel.invokeMethod<Uint8List>('projectReadFile', {
      'projectId': projectId,
      'relativePath': relativePath,
    });
    return bytes ?? Uint8List(0);
  }

  static Future<void> projectSaveNotebook(
    String projectId,
    String notebookJson,
  ) async {
    await _channel.invokeMethod('projectSaveNotebook', {
      'projectId': projectId,
      'notebookJson': notebookJson,
    });
  }

  static Future<String> kernelCreate(
    String projectId,
    String projectPath,
  ) async {
    final kernelId = await _channel.invokeMethod<String>('kernelCreate', {
      'projectId': projectId,
      'projectPath': projectPath,
    });
    return kernelId ?? projectId;
  }

  static Future<Map<dynamic, dynamic>> kernelRun(
    String projectId,
    String projectPath,
    String code,
    String cellId, {
    int timeoutSeconds = 125,
  }) async {
    final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'kernelRun',
      {
        'projectId': projectId,
        'projectPath': projectPath,
        'code': code,
        'cellId': cellId,
        'timeoutSeconds': timeoutSeconds,
      },
    );
    return result ?? <dynamic, dynamic>{};
  }

  static Future<void> kernelInterrupt(
    String projectId,
    String projectPath,
  ) async {
    await _channel.invokeMethod('kernelInterrupt', {
      'projectId': projectId,
      'projectPath': projectPath,
    });
  }

  static Future<void> kernelRestart(
    String projectId,
    String projectPath,
  ) async {
    await _channel.invokeMethod('kernelRestart', {
      'projectId': projectId,
      'projectPath': projectPath,
    });
  }

  static Future<void> kernelDispose(String projectId) async {
    await _channel.invokeMethod('kernelDispose', {'projectId': projectId});
  }
}
