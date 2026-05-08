import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../models/notebook_models.dart';

/// Parses common tabular representations (tabs or merged spaces) into rows.
abstract class NotebookReprTablePreview {
  const NotebookReprTablePreview._();

  /// Returns trimmed rows × columns if repr looks like a table; otherwise null.
  static List<List<String>>? tryParse(String repr) {
    final lines = repr
        .split('\n')
        .map((s) => s.trimRight())
        .where((l) => l.trim().isNotEmpty)
        .where((l) => !l.trim().startsWith('#'))
        .toList();
    if (lines.length < 3 || repr.length < 12) {
      return null;
    }

    List<List<String>>? splitAll(bool useTab) {
      final rows = <List<String>>[];
      int? cols;
      for (final line in lines) {
        final parts = useTab
            ? line
                .split('\t')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList()
            : line
                .split(RegExp(r' {2,}'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
        if (parts.length < 2 || parts.any((p) => p.length > 160)) {
          return null;
        }
        cols ??= parts.length;
        if (parts.length != cols) {
          return null;
        }
        rows.add(parts);
      }
      if (rows.length < 3) {
        return null;
      }
      final colCount = cols ?? 0;
      if (colCount > 26 || rows.length > 220) {
        return null;
      }
      return rows.take(41).toList();
    }

    return splitAll(true) ?? splitAll(false);
  }
}

class NotebookOutputPanel extends StatelessWidget {
  const NotebookOutputPanel({
    super.key,
    required this.output,
    required this.projectDir,
    required this.expanded,
    required this.onToggle,
    this.onCollapseAllOthers,
    this.onShareSavedImage,
    this.kernelErrorHint,
  });

  final CellOutput output;
  final String projectDir;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback? onCollapseAllOthers;
  final void Function(String relativeSavedPath)? onShareSavedImage;
  final String? kernelErrorHint;

  @override
  Widget build(BuildContext context) {
    if (!output.hasOutput) {
      return const SizedBox.shrink();
    }
    final combinedText = _buildCombinedText(output);
    final showWideScroll = output.repr.length > 240;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Outputs',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              IconButton(
                icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
                tooltip: expanded ? 'Collapse outputs' : 'Expand outputs',
                onPressed: onToggle,
              ),
              IconButton(
                icon: const Icon(Icons.unfold_less, size: 20),
                tooltip: 'Collapse all cell outputs',
                onPressed: onCollapseAllOthers,
              ),
              IconButton(
                icon: const Icon(Icons.copy, size: 18),
                tooltip: 'Copy all output',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: combinedText));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Output copied')),
                  );
                },
              ),
            ],
          ),
          if (expanded) ...[
            if (output.stdout.isNotEmpty)
              _buildOutputBlock(context, 'stdout', output.stdout, Colors.black87),
            if (output.stderr.isNotEmpty)
              _buildOutputBlock(
                context,
                'stderr',
                output.stderr,
                Colors.deepOrange,
              ),
            if (output.repr.isNotEmpty)
              _buildReprBlock(
                context,
                output.repr,
                showWideScroll: showWideScroll,
              ),
            if (output.error != null)
              _buildOutputBlock(
                context,
                'error',
                _errorText(output.error!),
                Colors.redAccent,
              ),
            if (expanded &&
                kernelErrorHint != null &&
                kernelErrorHint!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  kernelErrorHint!,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.blueGrey.shade700,
                  ),
                ),
              ),
            if (output.images.isNotEmpty)
              ...output.images.map(
                (image) => Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _buildImage(context, image),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String _errorText(CellError e) {
    final tb = e.traceback.trim();
    if (tb.isEmpty) {
      return '${e.type}: ${e.message}';
    }
    return '${e.type}: ${e.message}\n$tb';
  }

  String _buildCombinedText(CellOutput output) {
    final combinedText = StringBuffer();
    if (output.stdout.isNotEmpty) {
      combinedText.writeln(output.stdout.trimRight());
    }
    if (output.stderr.isNotEmpty) {
      combinedText.writeln(output.stderr.trimRight());
    }
    if (output.repr.isNotEmpty) {
      combinedText.writeln(output.repr.trimRight());
    }
    if (output.error != null) {
      combinedText.writeln(_errorText(output.error!).trimRight());
    }
    return combinedText.toString();
  }

  Widget _buildReprBlock(
    BuildContext context,
    String repr, {
    required bool showWideScroll,
  }) {
    final table = NotebookReprTablePreview.tryParse(repr);
    final widgets = <Widget>[
      _buildOutputBlock(
        context,
        'result',
        repr,
        Colors.black87,
        wrapInWideScroll: showWideScroll,
      ),
    ];
    if (table != null && table.length >= 2 && table.first.length <= 24) {
      final header = table.first;
      final body = table.skip(1).take(34).toList();
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Table preview (${body.length + 1} × ${header.length})',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade800),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Copy table as CSV',
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.table_rows, size: 18),
                    onPressed: () {
                      final buf = StringBuffer();
                      buf.writeln(header.join(','));
                      for (final row in body) {
                        buf.writeln(row.join(','));
                      }
                      Clipboard.setData(ClipboardData(text: buf.toString()));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Table copied')),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 40,
                  dataRowMinHeight: 34,
                  dataRowMaxHeight: 48,
                  columnSpacing: 12,
                  columns: header
                      .map(
                        (h) => DataColumn(
                          label: Text(
                            h,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      )
                      .toList(),
                  rows: body
                      .map(
                        (row) => DataRow(
                          cells: row
                              .map(
                                (cell) => DataCell(
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 180),
                                    child: Text(
                                      cell,
                                      style:
                                          const TextStyle(fontFamily: 'monospace'),
                                      overflow: TextOverflow.fade,
                                      softWrap: false,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  Widget _buildOutputBlock(
    BuildContext context,
    String label,
    String text,
    Color color, {
    bool wrapInWideScroll = false,
  }) {
    Widget body = SelectableText(
      text,
      style: TextStyle(fontFamily: 'monospace', color: color, fontSize: 13),
    );
    if (wrapInWideScroll) {
      body = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: body,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: color)),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.copy, size: 16),
                tooltip: 'Copy $label',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Copied $label')),
                  );
                },
              ),
            ],
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(6),
            color: Colors.white,
            child: body,
          ),
        ],
      ),
    );
  }

  Widget _buildImage(BuildContext context, CellImage image) {
    Widget img;
    if (image.base64.isNotEmpty) {
      img = Image.memory(base64Decode(image.base64));
    } else if (projectDir.isNotEmpty && image.savedPath.isNotEmpty) {
      final file = File(p.join(projectDir, image.savedPath));
      if (!file.existsSync()) {
        return const SizedBox.shrink();
      }
      img = Image.file(file);
    } else {
      return const SizedBox.shrink();
    }
    final canShare = onShareSavedImage != null &&
        projectDir.isNotEmpty &&
        image.savedPath.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canShare)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => onShareSavedImage!.call(image.savedPath),
              icon: const Icon(Icons.share, size: 18),
              label: const Text('Share PNG'),
            ),
          ),
        img,
      ],
    );
  }
}
