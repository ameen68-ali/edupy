import 'dart:convert';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/notebook_models.dart';
import '../utils/name_sanitizer.dart';
import 'ipynb_converter.dart';
import 'platform_channel.dart';
import 'project_store.dart';
import 'settings_service.dart';

class NotebookService {
  final Map<String, List<ProjectFileEntry>> _fileCache =
      <String, List<ProjectFileEntry>>{};

  Future<ProjectInfo> loadProjectInfo(String projectId) {
    return ProjectStore.getProjectInfo(projectId);
  }

  Future<void> saveNotebook(String projectId, NotebookDocument doc) {
    final jsonMap = doc.toJson();
    _stripImageBase64(jsonMap);
    return ProjectStore.saveNotebook(projectId, jsonEncode(jsonMap));
  }

  Future<void> createKernel(ProjectInfo info) {
    return PlatformChannel.kernelCreate(info.id, info.path);
  }

  Future<void> restartKernel(ProjectInfo info) {
    return PlatformChannel.kernelRestart(info.id, info.path);
  }

  Future<Map<dynamic, dynamic>> runCell(
    ProjectInfo info,
    String code,
    String cellId, {
    int? timeoutSeconds,
  }) {
    final sec = (timeoutSeconds ?? SettingsService.instance.cellTimeoutSeconds)
        .clamp(30, 600);
    final margin = (sec + 15).clamp(45, 620);
    return PlatformChannel
        .kernelRun(
          info.id,
          info.path,
          code,
          cellId,
          timeoutSeconds: sec,
        )
        .timeout(
          Duration(seconds: margin),
          onTimeout: () => <dynamic, dynamic>{
            'stdout': '',
            'stderr': '',
            'repr': '',
            'images': <dynamic>[],
            'cellId': cellId,
            'error': <String, dynamic>{
              'type': 'TimeoutError',
              'message':
                  'Cell execution did not return from native kernel in time.',
              'traceback':
                  'The platform channel call timed out after $sec seconds (native cap).',
            },
          },
        );
  }

  Future<void> interruptKernel(ProjectInfo info) {
    return PlatformChannel.kernelInterrupt(info.id, info.path);
  }

  Future<void> deleteProjectFile(String projectId, String relativePath) {
    invalidateFilesCache(projectId);
    return ProjectStore.deleteProjectFile(projectId, relativePath);
  }

  Future<void> renameProjectFile(
    String projectId,
    String relativePath,
    String newName,
  ) {
    invalidateFilesCache(projectId);
    return ProjectStore.renameProjectFile(projectId, relativePath, newName);
  }

  Future<List<ProjectFileEntry>> listFiles(
    String projectId,
    String relativeDir,
  ) {
    return ProjectStore.listFiles(projectId, relativeDir);
  }

  Future<List<ProjectFileEntry>> listFilesCached(
    String projectId,
    String relativeDir, {
    bool forceRefresh = false,
  }) async {
    final key = _cacheKey(projectId, relativeDir);
    if (!forceRefresh && _fileCache.containsKey(key)) {
      return List<ProjectFileEntry>.from(_fileCache[key]!);
    }
    final files = await ProjectStore.listFiles(projectId, relativeDir);
    _fileCache[key] = files;
    return List<ProjectFileEntry>.from(files);
  }

  void invalidateFilesCache(String projectId, {String? relativeDir}) {
    if (relativeDir == null) {
      _fileCache.removeWhere((key, _) => key.startsWith('$projectId|'));
      return;
    }
    _fileCache.remove(_cacheKey(projectId, relativeDir));
  }

  Future<void> importFile(String projectId, String name, List<int> bytes) {
    invalidateFilesCache(projectId, relativeDir: 'data');
    return ProjectStore.importFile(projectId, name, bytes);
  }

  Future<List<int>> readFile(String projectId, String relativePath) async {
    final bytes = await ProjectStore.readFile(projectId, relativePath);
    return bytes;
  }

  Future<void> clearOutputFiles(String projectId) {
    invalidateFilesCache(projectId, relativeDir: 'outputs');
    return ProjectStore.clearOutputFiles(projectId);
  }

  Future<File> exportProjectZip(ProjectInfo info) {
    return ProjectStore.exportProjectZip(info);
  }

  Future<File> exportNotebookPdf(NotebookDocument doc) async {
    final tmpDir = await getTemporaryDirectory();
    final safeName = sanitizeFileName(doc.name, fallback: 'notebook');
    final path = p.join(
      tmpDir.path,
      '${safeName.isEmpty ? 'notebook' : safeName}.pdf',
    );
    final pdfDoc = pw.Document();
    pdfDoc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) {
          final out = <pw.Widget>[
            pw.Text(
              doc.name,
              style: pw.TextStyle(
                fontSize: 18,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 12),
          ];
          for (var i = 0; i < doc.cells.length; i++) {
            final cell = doc.cells[i];
            out.add(
              pw.Text(
                'Cell ${i + 1} (${cell.isMarkdown ? 'Markdown' : 'Code'})',
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            );
            out.add(pw.Text(cell.source.trim().isEmpty ? ' ' : cell.source));
            if (!cell.isMarkdown && cell.outputs.hasOutput) {
              final o = cell.outputs;
              if (o.stdout.isNotEmpty) {
                out.add(pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 6),
                  child: pw.Text('stdout:\n${o.stdout}', style: pw.TextStyle(fontSize: 9)),
                ));
              }
              if (o.stderr.isNotEmpty) {
                out.add(pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 4),
                  child: pw.Text('stderr:\n${o.stderr}', style: pw.TextStyle(fontSize: 9)),
                ));
              }
              if (o.repr.isNotEmpty) {
                out.add(pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 4),
                  child: pw.Text('result:\n${o.repr}', style: pw.TextStyle(fontSize: 9)),
                ));
              }
              if (o.error != null) {
                final e = o.error!;
                out.add(pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 4),
                  child: pw.Text(
                    '${e.type}: ${e.message}\n${e.traceback}',
                    style: pw.TextStyle(fontSize: 9, color: PdfColors.red),
                  ),
                ));
              }
            }
            out.add(pw.SizedBox(height: 16));
          }
          return out;
        },
      ),
    );
    final file = File(path);
    await file.writeAsBytes(await pdfDoc.save(), flush: true);
    return file;
  }

  Future<File> exportNotebookHtml(NotebookDocument doc) async {
    final tmpDir = await getTemporaryDirectory();
    final safeName = sanitizeFileName(doc.name, fallback: 'notebook');
    final file = File(
      p.join(tmpDir.path, '${safeName.isEmpty ? 'notebook' : safeName}.html'),
    );
    final buf = StringBuffer()
      ..writeln('<!DOCTYPE html>')
      ..writeln('<html lang="en"><head>')
      ..writeln('<meta charset="utf-8"/>')
      ..writeln('<meta name="viewport" content="width=device-width,initial-scale=1"/>')
      ..writeln(
        '<title>${_htmlEscape(doc.name)}</title>',
      )
      ..writeln(
        '<style>body{font-family:system-ui,sans-serif;margin:16px;line-height:1.4;}pre{white-space:pre-wrap;background:#f4f4f4;padding:8px;border-radius:6px;}</style>',
      )
      ..writeln('</head><body>')
      ..writeln('<h1>${_htmlEscape(doc.name)}</h1>');
    for (var i = 0; i < doc.cells.length; i++) {
      final cell = doc.cells[i];
      buf.writeln('<h2>Cell ${i + 1} (${cell.isMarkdown ? 'markdown' : 'code'})</h2>');
      if (cell.isMarkdown) {
        buf.writeln('<pre>${_htmlEscape(cell.source)}</pre>');
      } else {
        buf.writeln('<h3>Source</h3><pre>${_htmlEscape(cell.source)}</pre>');
        if (cell.outputs.hasOutput) {
          final o = cell.outputs;
          if (o.stdout.isNotEmpty) {
            buf.writeln('<h3>stdout</h3><pre>${_htmlEscape(o.stdout)}</pre>');
          }
          if (o.stderr.isNotEmpty) {
            buf.writeln('<h3>stderr</h3><pre>${_htmlEscape(o.stderr)}</pre>');
          }
          if (o.repr.isNotEmpty) {
            buf.writeln('<h3>result</h3><pre>${_htmlEscape(o.repr)}</pre>');
          }
          if (o.error != null) {
            final e = o.error!;
            buf.writeln(
              '<h3>error</h3><pre>${_htmlEscape(e.type)}: ${_htmlEscape(e.message)}\n${_htmlEscape(e.traceback)}</pre>',
            );
          }
        }
      }
    }
    buf.writeln('</body></html>');
    await file.writeAsString(buf.toString(), flush: true);
    return file;
  }

  String _htmlEscape(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }

  Future<File> exportIpynb(NotebookDocument doc) async {
    final tmpDir = await getTemporaryDirectory();
    final safeName = sanitizeFileName(doc.name, fallback: 'notebook');
    final file = File(
      p.join(tmpDir.path, '${safeName.isEmpty ? 'notebook' : safeName}.ipynb'),
    );
    final ipynb = IpynbConverter.toIpynb(doc);
    await file.writeAsString(jsonEncode(ipynb), flush: true);
    return file;
  }

  XFile asXFile(File file, {String? mimeType}) {
    return XFile(file.path, mimeType: mimeType);
  }

  void _stripImageBase64(Map<String, dynamic> jsonMap) {
    final cells = jsonMap['cells'];
    if (cells is! List) {
      return;
    }
    for (final cell in cells) {
      if (cell is! Map<String, dynamic>) {
        continue;
      }
      final outputs = cell['outputs'];
      if (outputs is! Map<String, dynamic>) {
        continue;
      }
      final images = outputs['images'];
      if (images is! List) {
        continue;
      }
      for (final image in images) {
        if (image is! Map<String, dynamic>) {
          continue;
        }
        final savedPath = image['savedPath'] as String? ?? '';
        if (savedPath.isNotEmpty) {
          image['base64'] = '';
        }
      }
    }
  }

  String _cacheKey(String projectId, String relativeDir) {
    return '$projectId|$relativeDir';
  }
}
