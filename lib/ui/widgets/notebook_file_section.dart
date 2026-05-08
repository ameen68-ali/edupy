import 'package:flutter/material.dart';

import '../../models/notebook_models.dart';

enum NotebookDrawerFileSort {
  nameAsc,
  nameDesc,
  sizeDesc,
}

extension NotebookDrawerFileSortLabel on NotebookDrawerFileSort {
  String get shortLabel => switch (this) {
        NotebookDrawerFileSort.nameAsc => 'Name A–Z',
        NotebookDrawerFileSort.nameDesc => 'Name Z–A',
        NotebookDrawerFileSort.sizeDesc => 'Largest',
      };
}

class NotebookFileSection extends StatelessWidget {
  const NotebookFileSection({
    super.key,
    required this.title,
    required this.files,
    required this.onPreview,
    required this.onCopyPath,
    required this.onInsertPath,
    this.sort,
    this.onSortChanged,
    this.onUpload,
    this.onDownload,
    this.onRename,
    this.onDelete,
    this.allowRename = true,
    this.allowDelete = true,
    this.selectedPaths = const <String>{},
    this.selectionMode = false,
    this.onToggleSelect,
  });

  final String title;
  final List<ProjectFileEntry> files;
  final NotebookDrawerFileSort? sort;
  final ValueChanged<NotebookDrawerFileSort>? onSortChanged;
  final void Function(ProjectFileEntry) onPreview;
  final void Function(String) onCopyPath;
  final void Function(String) onInsertPath;
  final VoidCallback? onUpload;
  final void Function(ProjectFileEntry)? onDownload;
  final void Function(ProjectFileEntry)? onRename;
  final void Function(ProjectFileEntry)? onDelete;
  final bool allowRename;
  final bool allowDelete;
  final Set<String> selectedPaths;
  final bool selectionMode;
  final void Function(String relativePath, bool selected)? onToggleSelect;

  IconData _badge(String name) {
    final l = name.toLowerCase();
    if (l.endsWith('.csv')) {
      return Icons.grid_on;
    }
    if (l.endsWith('.json')) {
      return Icons.data_object;
    }
    if (l.endsWith('.png') ||
        l.endsWith('.jpg') ||
        l.endsWith('.jpeg') ||
        l.endsWith('.webp')) {
      return Icons.image_outlined;
    }
    if (l.endsWith('.pdf')) {
      return Icons.picture_as_pdf_outlined;
    }
    if (l.endsWith('.txt') || l.endsWith('.md')) {
      return Icons.description_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      title: Row(
        children: [
          Expanded(child: Text(title)),
          if (sort != null && onSortChanged != null)
            PopupMenuButton<NotebookDrawerFileSort>(
              tooltip: 'Sort',
              initialValue: sort,
              onSelected: onSortChanged,
              itemBuilder: (context) => [
                for (final mode in NotebookDrawerFileSort.values)
                  PopupMenuItem(
                    value: mode,
                    child: Text(mode.shortLabel),
                  ),
              ],
              child: Icon(
                Icons.sort_rounded,
                color: Theme.of(context).colorScheme.secondary,
              ),
            ),
          if (onUpload != null)
            IconButton(
              icon: const Icon(Icons.upload_file),
              tooltip: 'Upload file',
              onPressed: onUpload,
            ),
        ],
      ),
      children: [
        if (files.isEmpty)
          const ListTile(dense: true, title: Text('Empty'))
        else
          ...files.map((file) {
            final selected =
                !file.isDir && selectedPaths.contains(file.relativePath);
            return ListTile(
              dense: true,
              selected: selected,
              leading: selectionMode && !file.isDir && onToggleSelect != null
                  ? Checkbox(
                      value: selected,
                      onChanged: (v) =>
                          onToggleSelect!(file.relativePath, v ?? false),
                    )
                  : Icon(
                      file.isDir ? Icons.folder : _badge(file.name),
                    ),
              title: Text(file.name),
              subtitle: Text(
                '${file.relativePath}${file.isDir ? '' : ' · ${_formatBytes(file.size)}'}',
              ),
              onTap: () => onPreview(file),
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  switch (value) {
                    case 'copy':
                      onCopyPath(file.relativePath);
                      break;
                    case 'insert':
                      onInsertPath(file.relativePath);
                      break;
                    case 'download':
                      onDownload?.call(file);
                      break;
                    case 'rename':
                      onRename?.call(file);
                      break;
                    case 'delete':
                      onDelete?.call(file);
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'copy', child: Text('Copy path')),
                  const PopupMenuItem(
                    value: 'insert',
                    child: Text('Insert path'),
                  ),
                  if (!file.isDir && onDownload != null)
                    const PopupMenuItem(
                      value: 'download',
                      child: Text('Download/Share'),
                    ),
                  if (!file.isDir && allowRename && onRename != null)
                    const PopupMenuItem(
                      value: 'rename',
                      child: Text('Rename'),
                    ),
                  if (!file.isDir && allowDelete && onDelete != null)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete'),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
