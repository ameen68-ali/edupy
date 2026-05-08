import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/notebook_models.dart';

class IpynbConverter {
  static Map<String, dynamic> toIpynb(NotebookDocument doc) {
    return {
      'nbformat': 4,
      'nbformat_minor': 5,
      'metadata': {
        'language_info': {
          'name': 'python',
          'pygments_lexer': 'python',
          'version': '3.10',
        },
      },
      'cells': doc.cells.map(_cellToIpynb).toList(),
    };
  }

  static NotebookDocument fromIpynb(
    Map<String, dynamic> jsonMap, {
    required String projectId,
    required String name,
    required Directory projectDir,
  }) {
    final cellsJson = jsonMap['cells'] as List<dynamic>? ?? <dynamic>[];
    var imageCounter = 1;
    final cells = cellsJson.map((cellJson) {
      final cellMap = cellJson as Map<String, dynamic>;
      final cellType = cellMap['cell_type'] as String? ?? 'code';
      final source = _readText(cellMap['source']);
      if (cellType == 'markdown') {
        return NotebookCell(
          id: _generateId(),
          source: source,
          type: 'markdown',
          outputs: CellOutput.empty(),
        );
      }
      final outputs = cellMap['outputs'] as List<dynamic>? ?? <dynamic>[];
      final output = _parseOutputs(outputs, projectDir, imageCounter);
      imageCounter = output.nextImageCounter;
      return NotebookCell(
        id: _generateId(),
        source: source,
        type: 'code',
        outputs: output.output,
      );
    }).toList();
    return NotebookDocument(
      id: projectId,
      name: name,
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
      cells: cells,
    );
  }

  static Map<String, dynamic> _cellToIpynb(NotebookCell cell) {
    final isMarkdown = cell.type == 'markdown';
    if (isMarkdown) {
      return {
        'cell_type': 'markdown',
        'metadata': <String, dynamic>{},
        'source': cell.source,
      };
    }
    return {
      'cell_type': 'code',
      'metadata': <String, dynamic>{},
      'execution_count': null,
      'source': cell.source,
      'outputs': _outputsToIpynb(cell.outputs),
    };
  }

  static List<Map<String, dynamic>> _outputsToIpynb(CellOutput output) {
    final outputs = <Map<String, dynamic>>[];
    if (output.stdout.isNotEmpty) {
      outputs.add({
        'output_type': 'stream',
        'name': 'stdout',
        'text': output.stdout,
      });
    }
    if (output.stderr.isNotEmpty) {
      outputs.add({
        'output_type': 'stream',
        'name': 'stderr',
        'text': output.stderr,
      });
    }
    if (output.repr.isNotEmpty) {
      outputs.add({
        'output_type': 'execute_result',
        'execution_count': null,
        'data': {
          'text/plain': output.repr,
        },
        'metadata': <String, dynamic>{},
      });
    }
    if (output.error != null) {
      outputs.add({
        'output_type': 'error',
        'ename': output.error!.type,
        'evalue': output.error!.message,
        'traceback': _splitLines(output.error!.traceback),
      });
    }
    for (final image in output.images) {
      outputs.add({
        'output_type': 'display_data',
        'data': {
          'image/png': image.base64,
        },
        'metadata': <String, dynamic>{},
      });
    }
    return outputs;
  }

  static _ParsedOutput _parseOutputs(
    List<dynamic> outputs,
    Directory projectDir,
    int imageCounter,
  ) {
    var stdout = '';
    var stderr = '';
    var repr = '';
    CellError? error;
    final images = <CellImage>[];

    for (final output in outputs) {
      final outputMap = output as Map<String, dynamic>;
      final type = outputMap['output_type'] as String? ?? '';
      switch (type) {
        case 'stream':
          final name = outputMap['name'] as String? ?? 'stdout';
          final text = _readText(outputMap['text']);
          if (name == 'stderr') {
            stderr = _appendText(stderr, text);
          } else {
            stdout = _appendText(stdout, text);
          }
          break;
        case 'error':
          error = CellError(
            type: outputMap['ename'] as String? ?? 'Error',
            message: outputMap['evalue'] as String? ?? '',
            traceback: _readText(outputMap['traceback']),
          );
          break;
        case 'execute_result':
          final data = outputMap['data'] as Map<String, dynamic>? ?? <String, dynamic>{};
          final textPlain = _readText(data['text/plain']);
          if (textPlain.isNotEmpty) {
            repr = _appendText(repr, textPlain);
          }
          final added = _extractImage(data, projectDir, images, imageCounter);
          imageCounter += added;
          break;
        case 'display_data':
          final data = outputMap['data'] as Map<String, dynamic>? ?? <String, dynamic>{};
          final added = _extractImage(data, projectDir, images, imageCounter);
          imageCounter += added;
          break;
      }
    }

    return _ParsedOutput(
      output: CellOutput(stdout: stdout, stderr: stderr, repr: repr, images: images, error: error),
      nextImageCounter: imageCounter,
    );
  }

  static int _extractImage(
    Map<String, dynamic> data,
    Directory projectDir,
    List<CellImage> images,
    int imageCounter,
  ) {
    final imageData = data['image/png'];
    if (imageData == null) {
      return 0;
    }
    final base64Data = _readText(imageData);
    if (base64Data.isEmpty) {
      return 0;
    }
    final filename = 'ipynb_${imageCounter.toString().padLeft(3, '0')}.png';
    final savedPath = p.posix.join('outputs', filename);
    final outputFile = File(p.join(projectDir.path, 'outputs', filename));
    outputFile.createSync(recursive: true);
    outputFile.writeAsBytesSync(base64Decode(base64Data), flush: true);
    images.add(CellImage(mime: 'image/png', base64: base64Data, savedPath: savedPath));
    return 1;
  }

  static String _readText(dynamic value) {
    if (value == null) {
      return '';
    }
    if (value is String) {
      return value;
    }
    if (value is List) {
      return value.map((item) => item.toString()).join();
    }
    return value.toString();
  }

  static List<String> _splitLines(String text) {
    return text.split('\n');
  }

  static String _appendText(String existing, String next) {
    if (existing.isEmpty) {
      return next;
    }
    if (existing.endsWith('\n') || next.startsWith('\n')) {
      return '$existing$next';
    }
    return '$existing\n$next';
  }

  static String _generateId() {
    return DateTime.now().microsecondsSinceEpoch.toString();
  }
}

class _ParsedOutput {
  _ParsedOutput({
    required this.output,
    required this.nextImageCounter,
  });

  final CellOutput output;
  final int nextImageCounter;
}
