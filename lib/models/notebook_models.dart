import 'dart:convert';

class ProjectInfo {
  ProjectInfo({
    required this.id,
    required this.name,
    required this.path,
    required this.dataPath,
    required this.outputsPath,
    required this.notebookJson,
  });

  final String id;
  final String name;
  final String path;
  final String dataPath;
  final String outputsPath;
  final String notebookJson;

  factory ProjectInfo.fromMap(Map<dynamic, dynamic> map) {
    return ProjectInfo(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Untitled',
      path: map['path'] as String,
      dataPath: map['dataPath'] as String? ?? '',
      outputsPath: map['outputsPath'] as String? ?? '',
      notebookJson: map['notebookJson'] as String? ?? '{}',
    );
  }
}

class ProjectFileEntry {
  ProjectFileEntry({
    required this.name,
    required this.relativePath,
    required this.size,
    required this.isDir,
  });

  final String name;
  final String relativePath;
  final int size;
  final bool isDir;

  factory ProjectFileEntry.fromMap(Map<dynamic, dynamic> map) {
    return ProjectFileEntry(
      name: map['name'] as String,
      relativePath: map['relativePath'] as String,
      size: (map['size'] as num?)?.toInt() ?? 0,
      isDir: map['isDir'] as bool? ?? false,
    );
  }
}

class NotebookDocument {
  NotebookDocument({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    required this.cells,
  });

  final String id;
  String name;
  DateTime createdAt;
  DateTime updatedAt;
  final List<NotebookCell> cells;

  factory NotebookDocument.empty({required String id, required String name}) {
    final now = DateTime.now().toUtc();
    return NotebookDocument(
      id: id,
      name: name,
      createdAt: now,
      updatedAt: now,
      cells: <NotebookCell>[],
    );
  }

  factory NotebookDocument.fromJsonString(String source) {
    final jsonMap = json.decode(source) as Map<String, dynamic>;
    return NotebookDocument.fromJson(jsonMap);
  }

  factory NotebookDocument.fromJson(Map<String, dynamic> json) {
    final cellsJson = json['cells'] as List<dynamic>? ?? <dynamic>[];
    return NotebookDocument(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '')?.toUtc() ?? DateTime.now().toUtc(),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '')?.toUtc() ?? DateTime.now().toUtc(),
      cells: cellsJson.map((cell) => NotebookCell.fromJson(cell as Map<String, dynamic>)).toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'cells': cells.map((cell) => cell.toJson()).toList(),
    };
  }
}

class NotebookCell {
  static const String typeCode = 'code';
  static const String typeMarkdown = 'markdown';

  NotebookCell({
    required this.id,
    required this.source,
    required this.outputs,
    this.type = typeCode,
    this.lastRunAt,
    this.elapsedMs,
  });

  final String id;
  String source;
  String type;
  CellOutput outputs;
  DateTime? lastRunAt;
  int? elapsedMs;

  factory NotebookCell.fromJson(Map<String, dynamic> json) {
    return NotebookCell(
      id: json['id'] as String? ?? '',
      source: json['source'] as String? ?? '',
      type: json['type'] as String? ?? typeCode,
      outputs: CellOutput.fromJson(json['outputs'] as Map<String, dynamic>? ?? <String, dynamic>{}),
      lastRunAt: DateTime.tryParse(json['lastRunAt'] as String? ?? ''),
      elapsedMs: (json['elapsedMs'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type,
      'source': source,
      'outputs': outputs.toJson(),
      'lastRunAt': lastRunAt?.toIso8601String(),
      'elapsedMs': elapsedMs,
    };
  }

  bool get isMarkdown => type == typeMarkdown;
  bool get isCode => type == typeCode;
}

class CellOutput {
  CellOutput({
    required this.stdout,
    required this.stderr,
    required this.repr,
    required this.images,
    this.error,
  });

  final String stdout;
  final String stderr;
  final String repr;
  final List<CellImage> images;
  final CellError? error;

  factory CellOutput.empty() {
    return CellOutput(stdout: '', stderr: '', repr: '', images: <CellImage>[]);
  }

  factory CellOutput.fromKernel(Map<dynamic, dynamic> map) {
    final imagesRaw = map['images'] as List<dynamic>? ?? <dynamic>[];
    final errorRaw = map['error'];
    return CellOutput(
      stdout: _asText(map['stdout']),
      stderr: _asText(map['stderr']),
      repr: _asText(map['repr']),
      error: errorRaw is Map ? CellError.fromJson(errorRaw) : null,
      images: imagesRaw.map((image) => CellImage.fromJson(image as Map<dynamic, dynamic>)).toList(),
    );
  }

  factory CellOutput.fromJson(Map<String, dynamic> json) {
    final imagesJson = json['images'] as List<dynamic>? ?? <dynamic>[];
    return CellOutput(
      stdout: json['stdout'] as String? ?? '',
      stderr: json['stderr'] as String? ?? '',
      repr: json['repr'] as String? ?? '',
      error: json['error'] == null ? null : CellError.fromJson(json['error'] as Map<dynamic, dynamic>),
      images: imagesJson.map((image) => CellImage.fromJson(image as Map<dynamic, dynamic>)).toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'stdout': stdout,
      'stderr': stderr,
      'repr': repr,
      'error': error?.toJson(),
      'images': images.map((image) => image.toJson()).toList(),
    };
  }

  bool get hasOutput {
    return stdout.isNotEmpty ||
        stderr.isNotEmpty ||
        repr.isNotEmpty ||
        error != null ||
        images.isNotEmpty;
  }

  static String _asText(dynamic value) {
    if (value == null) {
      return '';
    }
    if (value is String) {
      return value;
    }
    return value.toString();
  }
}

class CellImage {
  CellImage({
    required this.mime,
    required this.base64,
    required this.savedPath,
  });

  final String mime;
  final String base64;
  final String savedPath;

  factory CellImage.fromJson(Map<dynamic, dynamic> json) {
    return CellImage(
      mime: json['mime'] as String? ?? 'image/png',
      base64: json['base64'] as String? ?? '',
      savedPath: json['savedPath'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'mime': mime,
      'base64': base64,
      'savedPath': savedPath,
    };
  }
}

class CellError {
  CellError({
    required this.type,
    required this.message,
    required this.traceback,
  });

  final String type;
  final String message;
  final String traceback;

  factory CellError.fromJson(Map<dynamic, dynamic> json) {
    return CellError(
      type: json['type'] as String? ?? 'Exception',
      message: json['message'] as String? ?? '',
      traceback: json['traceback'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'message': message,
      'traceback': traceback,
    };
  }
}
