import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:highlight/languages/markdown.dart';
import 'package:highlight/languages/python.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../models/notebook_models.dart';
import '../services/kernel_debug_log.dart';
import '../services/notebook_service.dart';
import '../services/platform_channel.dart';
import '../services/recovery_service.dart';
import '../services/settings_service.dart';
import '../ui/widgets/code_cell_editor.dart';
import '../ui/widgets/notebook_file_section.dart';
import '../ui/widgets/notebook_output_panel.dart';
import '../utils/debouncer.dart';

class NotebookScreen extends StatefulWidget {
  const NotebookScreen({
    super.key,
    required this.projectId,
    required this.projectName,
  });

  final String projectId;
  final String projectName;

  @override
  State<NotebookScreen> createState() => _NotebookScreenState();
}

class _NotebookScreenState extends State<NotebookScreen> {
  final _uuid = const Uuid();
  final _saveDebouncer = Debouncer(const Duration(milliseconds: 600));
  final _service = NotebookService();

  String? _activeRunCellId;

  bool _loading = true;
  bool _busy = false;
  String? _busyLabel;
  bool _runningAll = false;
  NotebookDocument? _document;
  ProjectInfo? _projectInfo;
  final List<_CellViewModel> _cells = [];
  String? _focusedCellId;
  List<ProjectFileEntry> _dataFiles = <ProjectFileEntry>[];
  List<ProjectFileEntry> _outputFiles = <ProjectFileEntry>[];

  bool _dirtySinceLastSave = false;
  bool _saveInFlight = false;
  bool _showRecoveryBanner = false;
  final Set<String> _runAllPendingIds = <String>{};
  bool _drawerMultiSelect = false;
  final Set<String> _selectedDrawerPaths = <String>{};
  NotebookDrawerFileSort _dataSort = NotebookDrawerFileSort.nameAsc;
  NotebookDrawerFileSort _outputSort = NotebookDrawerFileSort.nameDesc;
  bool _cellSelectMode = false;
  final Set<String> _selectedCellIds = <String>{};
  String? _lastKernelHealthText;

  @override
  void initState() {
    super.initState();
    SettingsService.instance.addListener(_onSettingsChanged);
    _loadNotebook();
  }

  void _onSettingsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    RecoveryService.flagSuddenExitIfDirty(
      widget.projectId,
      _dirtySinceLastSave,
    );
    SettingsService.instance.removeListener(_onSettingsChanged);
    for (final cell in _cells) {
      cell.controller.dispose();
      cell.focusNode.dispose();
    }
    _saveDebouncer.dispose();
    PlatformChannel.kernelDispose(widget.projectId);
    super.dispose();
  }

  Future<void> _loadNotebook() async {
    setState(() {
      _loading = true;
    });
    var recoveryPending = false;
    try {
      final info = await _service.loadProjectInfo(widget.projectId);
      _projectInfo = info;
      NotebookDocument doc;
      try {
        doc = NotebookDocument.fromJsonString(info.notebookJson);
      } catch (_) {
        doc = NotebookDocument.empty(
          id: widget.projectId,
          name: widget.projectName,
        );
      }
      if (doc.cells.isEmpty) {
        doc.cells.add(
          NotebookCell(id: _uuid.v4(), source: '', outputs: CellOutput.empty()),
        );
      }
      _document = doc;
      _cells
        ..clear()
        ..addAll(doc.cells.map(_createCellView));
      _dirtySinceLastSave = false;
      recoveryPending =
          await RecoveryService.hasPendingReminder(widget.projectId);

      await _service.createKernel(info);
      await _refreshFiles(force: true);
    } catch (_) {
      if (mounted) {
        _showError('Failed to load project.');
      }
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _showRecoveryBanner = recoveryPending;
      });
    }
  }

  _CellViewModel _createCellView(NotebookCell cell) {
    final controller = CodeController(
      text: cell.source,
      language: cell.isMarkdown ? markdown : python,
    );
    controller.addListener(() {
      cell.source = controller.text;
      _dirtySinceLastSave = true;
      _scheduleSave();
    });
    final focusNode = FocusNode();
    focusNode.addListener(() {
      if (focusNode.hasFocus) {
        _focusedCellId = cell.id;
      }
    });
    return _CellViewModel(
      cell: cell,
      controller: controller,
      focusNode: focusNode,
      isMarkdownEditing: cell.isMarkdown,
    );
  }

  void _scheduleSave() {
    _saveDebouncer(() {
      _saveNotebook();
    });
  }

  Future<void> _saveNotebook({bool showToast = false}) async {
    final doc = _document;
    if (doc == null) {
      return;
    }
    doc.updatedAt = DateTime.now().toUtc();
    doc.cells
      ..clear()
      ..addAll(
        _cells.map((cell) {
          cell.cell.source = cell.controller.text;
          return cell.cell;
        }),
      );
    if (mounted) {
      setState(() {
        _saveInFlight = true;
      });
    }
    try {
      await _service.saveNotebook(widget.projectId, doc);
      _dirtySinceLastSave = false;
      await RecoveryService.clearDirty(widget.projectId);
      if (mounted && _showRecoveryBanner) {
        setState(() {
          _showRecoveryBanner = false;
        });
      }
    } catch (_) {
      if (mounted) {
        _showError('Failed to save notebook.');
      }
      if (mounted) {
        setState(() {
          _saveInFlight = false;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _saveInFlight = false;
      });
    }
    if (!mounted || !showToast) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Notebook saved')));
  }

  Future<void> _refreshFiles({bool force = false}) async {
    List<ProjectFileEntry> data;
    List<ProjectFileEntry> outputs;
    try {
      data = await _service.listFilesCached(
        widget.projectId,
        'data',
        forceRefresh: force,
      );
      outputs = await _service.listFilesCached(
        widget.projectId,
        'outputs',
        forceRefresh: force,
      );
    } catch (_) {
      if (mounted) {
        _showError('Failed to refresh files.');
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _dataFiles = data;
      _outputFiles = outputs;
    });
  }

  Future<void> _runCell(_CellViewModel view, {bool advance = false}) async {
    if (view.isRunning) {
      return;
    }
    if (view.cell.isMarkdown) {
      setState(() {
        view.isMarkdownEditing = false;
      });
      return;
    }
    final projectInfo = _projectInfo;
    if (projectInfo == null) {
      view.cell.outputs = CellOutput(
        stdout: '',
        stderr: '',
        repr: '',
        images: <CellImage>[],
        error: CellError(
          type: 'ProjectError',
          message: 'Project info not loaded.',
          traceback: '',
        ),
      );
      if (mounted) {
        setState(() {});
      }
      return;
    }
    setState(() {
      view.isRunning = true;
    });
    _activeRunCellId = view.cell.id;
    final start = DateTime.now();
    try {
      final result = await _service.runCell(
        projectInfo,
        view.controller.text,
        view.cell.id,
      );
      if (!mounted || _activeRunCellId != view.cell.id) {
        return;
      }
      view.cell.outputs = CellOutput.fromKernel(result);
      KernelDebugLog.append(
        'cell=${view.cell.id} err=${view.cell.outputs.error?.type} '
        'stdout=${view.cell.outputs.stdout.length} repr=${view.cell.outputs.repr.length}',
      );
    } on PlatformException catch (e) {
      if (!mounted || _activeRunCellId != view.cell.id) {
        return;
      }
      view.cell.outputs = CellOutput(
        stdout: '',
        stderr: '',
        repr: '',
        images: <CellImage>[],
        error: CellError(
          type: 'PlatformException',
          message: e.message ?? '',
          traceback: e.toString(),
        ),
      );
      KernelDebugLog.append(
        'cell=${view.cell.id} platform_err=${e.message}',
      );
    } finally {
      if (_activeRunCellId == view.cell.id) {
        _activeRunCellId = null;
      }
      view.cell.lastRunAt = DateTime.now().toUtc();
      view.cell.elapsedMs = DateTime.now().difference(start).inMilliseconds;
      if (mounted) {
        setState(() {
          view.isRunning = false;
        });
      }
    }
    await _saveNotebook();
    if (view.cell.outputs.images.isNotEmpty) {
      _service.invalidateFilesCache(widget.projectId, relativeDir: 'outputs');
      await _refreshFiles(force: true);
    }
    if (advance) {
      _focusNext(view.cell.id);
    }
  }

  Future<void> _runFocusedCell({bool advance = false}) async {
    if (_cells.isEmpty) {
      return;
    }
    final cell = _cells.firstWhere(
      (item) => item.cell.id == _focusedCellId,
      orElse: () => _cells.first,
    );
    await _runCell(cell, advance: advance);
  }

  Future<void> _runAll() async {
    if (_runningAll) {
      return;
    }
    final total = _cells.where((cell) => cell.cell.isCode).length;
    setState(() {
      _runningAll = true;
      _busy = true;
      _busyLabel = total == 0
          ? 'No code cells to run'
          : 'Running cell 0 of $total';
      _runAllPendingIds
        ..clear()
        ..addAll(_cells.where((c) => c.cell.isCode).map((c) => c.cell.id));
    });
    var index = 0;
    try {
      for (final cell in _cells) {
        if (!cell.cell.isCode) {
          continue;
        }
        index += 1;
        if (mounted) {
          setState(() {
            _busyLabel = 'Running cell $index of $total';
            _runAllPendingIds.remove(cell.cell.id);
          });
        }
        await _runCell(cell, advance: false);
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _runningAll = false;
        _busy = false;
        _busyLabel = null;
        _runAllPendingIds.clear();
      });
    }
  }

  Future<void> _restartKernel() async {
    final projectInfo = _projectInfo;
    if (projectInfo == null) {
      _showError('Project info not loaded.');
      return;
    }
    await _service.restartKernel(projectInfo);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Kernel restarted')));
  }

  Future<void> _interruptKernelExecution() async {
    final info = _projectInfo;
    if (info == null || _activeRunCellId == null) {
      return;
    }
    try {
      await _service.interruptKernel(info);
    } catch (_) {
      // Best-effort stop.
    }
    try {
      await _service.createKernel(info);
    } catch (_) {
      _showError('Kernel may need Restart from menu.');
    }
    _activeRunCellId = null;
    if (!mounted) {
      return;
    }
    setState(() {
      for (final c in _cells) {
        c.isRunning = false;
      }
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Execution interrupted')));
  }

  bool get _anyCellRunning =>
      _cells.any((cell) => cell.isRunning) || _activeRunCellId != null;

  void _collapseAllOutputs() {
    setState(() {
      for (final c in _cells) {
        c.outputsExpanded = false;
      }
    });
    for (final c in _cells) {
      _evictOutputImages(c);
    }
  }

  void _expandAllOutputs() {
    setState(() {
      for (final c in _cells) {
        c.outputsExpanded = true;
      }
    });
  }

  void _clearCellOutputs(_CellViewModel view) {
    setState(() {
      view.cell.outputs = CellOutput.empty();
      _evictOutputImages(view);
    });
    _scheduleSave();
  }

  void _duplicateCell(int index) {
    final vm = _cells[index];
    final clone = NotebookCell(
      id: _uuid.v4(),
      source: vm.controller.text,
      type: vm.cell.type,
      outputs: CellOutput.empty(),
    );
    final newView = _createCellView(clone);
    setState(() {
      _cells.insert(index + 1, newView);
    });
    _scheduleSave();
    newView.focusNode.requestFocus();
  }

  void _addCell({int? index}) {
    final useMd = SettingsService.instance.defaultNewCellIsMarkdown;
    final cell = NotebookCell(
      id: _uuid.v4(),
      source: '',
      outputs: CellOutput.empty(),
      type: useMd ? NotebookCell.typeMarkdown : NotebookCell.typeCode,
    );
    final view = _createCellView(cell);
    setState(() {
      if (index == null || index >= _cells.length) {
        _cells.add(view);
      } else {
        _cells.insert(index, view);
      }
    });
    _scheduleSave();
  }

  void _deleteCell(int index) {
    if (_cells.length <= 1) {
      return;
    }
    final removed = _cells.removeAt(index);
    removed.controller.dispose();
    removed.focusNode.dispose();
    setState(() {});
    _scheduleSave();
  }

  void _moveCell(int index, int offset) {
    final newIndex = index + offset;
    if (newIndex < 0 || newIndex >= _cells.length) {
      return;
    }
    final cell = _cells.removeAt(index);
    _cells.insert(newIndex, cell);
    setState(() {});
    _scheduleSave();
  }

  void _focusNext(String cellId) {
    if (_cells.isEmpty) {
      return;
    }
    final index = _cells.indexWhere((item) => item.cell.id == cellId);
    if (index == -1) {
      return;
    }
    final nextIndex = (index + 1).clamp(0, _cells.length - 1);
    _cells[nextIndex].focusNode.requestFocus();
  }

  Future<void> _importFile() async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    if (picked == null || picked.files.isEmpty) {
      return;
    }
    final file = picked.files.first;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    try {
      await _service.importFile(widget.projectId, file.name, bytes);
      await _refreshFiles(force: true);
    } catch (_) {
      _showError('Failed to import file.');
    }
  }

  Future<void> _downloadFile(ProjectFileEntry entry) async {
    if (entry.isDir) {
      return;
    }
    try {
      final bytes = await _service.readFile(widget.projectId, entry.relativePath);
      final tmpDir = await Directory.systemTemp.createTemp('edupy_download_');
      final file = File(p.join(tmpDir.path, entry.name));
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(file.path)], subject: entry.name);
    } catch (_) {
      _showError('Failed to download/share file.');
    }
  }

  Future<void> _clearOutputs() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Clear outputs?'),
          content: const Text(
            'This will remove outputs from all cells and clear files in outputs/.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Clear'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) {
      return;
    }
    for (final cell in _cells) {
      if (cell.cell.isCode) {
        cell.cell.outputs = CellOutput.empty();
      }
    }
    try {
      await _service.clearOutputFiles(widget.projectId);
      await _saveNotebook();
      await _refreshFiles(force: true);
      if (!mounted) {
        return;
      }
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Outputs cleared')));
    } catch (_) {
      _showError('Failed to clear outputs.');
    }
  }

  Future<void> _shareOutputPlot(String savedRelativePath) async {
    final dir = _projectInfo?.path;
    if (dir == null || dir.isEmpty || savedRelativePath.isEmpty) {
      return;
    }
    final file = File(p.join(dir, savedRelativePath));
    if (!file.existsSync()) {
      _showError('Plot file missing on disk.');
      return;
    }
    try {
      await Share.shareXFiles([XFile(file.path)]);
    } catch (_) {
      _showError('Failed to share plot.');
    }
  }

  Future<void> _renameListedFile(ProjectFileEntry entry) async {
    if (entry.isDir) {
      return;
    }
    final controller = TextEditingController(text: entry.name);
    try {
      final next = await showDialog<String>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('Rename file'),
            content: TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'New file name'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, controller.text),
                child: const Text('Rename'),
              ),
            ],
          );
        },
      );
      final trimmed = next?.trim() ?? '';
      if (trimmed.isEmpty || trimmed == entry.name) {
        return;
      }
      await _service.renameProjectFile(
        widget.projectId,
        entry.relativePath,
        trimmed,
      );
      await _refreshFiles(force: true);
    } on StateError catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError('Failed to rename file.');
    } finally {
      controller.dispose();
    }
  }

  Future<void> _deleteListedFile(ProjectFileEntry entry) async {
    if (entry.isDir) {
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete file'),
        content: Text('Remove "${entry.name}" from this project?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    try {
      await _service.deleteProjectFile(widget.projectId, entry.relativePath);
      await _refreshFiles(force: true);
    } catch (_) {
      _showError('Failed to delete file.');
    }
  }

  Future<void> _exportNotebookHtml() async {
    final doc = _document;
    if (doc == null || _projectInfo == null) {
      return;
    }
    await _saveNotebook();
    setState(() {
      _busy = true;
      _busyLabel = 'Exporting HTML';
    });
    try {
      final htmlFile = await _service.exportNotebookHtml(doc);
      await Share.shareXFiles([
        XFile(htmlFile.path, mimeType: 'text/html'),
      ], subject: doc.name);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  Future<void> _kernelHealthCheck() async {
    final info = _projectInfo;
    if (info == null) {
      return;
    }
    setState(() {
      _busy = true;
      _busyLabel = 'Kernel health check';
    });
    try {
      final probeId = _uuid.v4();
      final result = await _service.runCell(
        info,
        'import sys\nprint(sys.version)\n40 + 2',
        probeId,
      );
      if (!mounted) {
        return;
      }
      final out = CellOutput.fromKernel(result);
      final preview = [
        out.stdout.trim(),
        out.repr.trim(),
        if (out.error != null) out.error!.message else '',
      ].where((line) => line.isNotEmpty).join('\n\n');
      setState(() {
        _lastKernelHealthText =
            preview.isEmpty ? 'Completed with no textual output.' : preview;
      });
      await showDialog<void>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('Kernel health'),
            content: SingleChildScrollView(
              child: SelectableText(
                preview.isEmpty ? 'Completed with no textual output.' : preview,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
    } catch (_) {
      _showError('Kernel health check failed.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  List<ProjectFileEntry> _sortedDrawerFiles(
    List<ProjectFileEntry> raw,
    NotebookDrawerFileSort sort,
  ) {
    final list = List<ProjectFileEntry>.from(raw);
    switch (sort) {
      case NotebookDrawerFileSort.nameAsc:
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        break;
      case NotebookDrawerFileSort.nameDesc:
        list.sort(
          (a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()),
        );
        break;
      case NotebookDrawerFileSort.sizeDesc:
        list.sort((a, b) => b.size.compareTo(a.size));
        break;
    }
    return list;
  }

  String? _kernelErrorHint(CellOutput output) {
    final e = output.error;
    if (e == null) {
      return null;
    }
    final blob = '${e.traceback}\n${e.message}';
    final hits = <String>{};
    for (final f in _dataFiles) {
      if (f.isDir) {
        continue;
      }
      if (blob.contains(f.name)) {
        hits.add(f.relativePath);
      }
    }
    if (hits.isEmpty) {
      return null;
    }
    return 'Trace mentions data/ filenames — check:\n${hits.join(', ')}';
  }

  Future<void> _exportNotebookPdf() async {
    final doc = _document;
    if (doc == null) {
      return;
    }
    await _saveNotebook();
    setState(() {
      _busy = true;
      _busyLabel = 'Exporting PDF';
    });
    try {
      final pdfFile = await _service.exportNotebookPdf(doc);
      await Share.shareXFiles([
        XFile(pdfFile.path, mimeType: 'application/pdf'),
      ], subject: doc.name);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  Future<void> _showKernelDebugLog() async {
    final text =
        KernelDebugLog.dump().trim().isEmpty ? '(empty log)' : KernelDebugLog.dump();
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Kernel debug log'),
          content: SizedBox(
            width: double.maxFinite,
            height: 320,
            child: SingleChildScrollView(
              child: SelectableText(
                text,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                KernelDebugLog.clear();
                Navigator.pop(context);
              },
              child: const Text('Clear'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  void _showKernelInfoSheet() {
    final txt = (_lastKernelHealthText ?? '').trim().isEmpty
        ? 'Run “Kernel health” from the menu to capture diagnostics here.'
        : _lastKernelHealthText!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final h = MediaQuery.of(ctx).size.height * 0.38;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Last kernel probe',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: h.clamp(120.0, 440.0),
                  width: double.infinity,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      txt,
                      style:
                          const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _onReorderCells(int oldIndex, int newIndex) {
    setState(() {
      var ni = newIndex;
      if (ni > oldIndex) {
        ni -= 1;
      }
      final item = _cells.removeAt(oldIndex);
      _cells.insert(ni, item);
    });
    _scheduleSave();
  }

  void _splitCellAtCursor(int index) {
    if (index < 0 || index >= _cells.length) {
      return;
    }
    final vm = _cells[index];
    if (vm.cell.isMarkdown) {
      return;
    }
    final value = vm.controller.value;
    final splitAt = value.selection.start.clamp(0, value.text.length);
    final a = value.text.substring(0, splitAt);
    final b = value.text.substring(splitAt);
    vm.controller.value = vm.controller.value.copyWith(
      text: a,
      selection: TextSelection.collapsed(offset: a.length.clamp(0, a.length)),
    );
    final newVm = _createCellView(
      NotebookCell(
        id: _uuid.v4(),
        source: b.trimLeft(),
        outputs: CellOutput.empty(),
        type: NotebookCell.typeCode,
      ),
    );
    setState(() {
      _cells.insert(index + 1, newVm);
    });
    _scheduleSave();
    newVm.focusNode.requestFocus();
  }

  void _mergeWithCellBelow(int index) {
    if (index >= _cells.length - 1) {
      return;
    }
    final top = _cells[index];
    final bottom = _cells[index + 1];
    if (top.cell.type != bottom.cell.type) {
      _showError('Cells must match type (both code or both Markdown).');
      return;
    }
    final joiner =
        top.controller.text.isEmpty || bottom.controller.text.isEmpty ? '' : '\n';
    top.controller.text = '${top.controller.text}$joiner${bottom.controller.text}';
    _deleteCell(index + 1);
    _scheduleSave();
    top.focusNode.requestFocus();
  }

  Future<void> _shareSelectedDrawerFiles() async {
    if (_selectedDrawerPaths.isEmpty || _projectInfo == null) {
      return;
    }
    final tmpDir = await Directory.systemTemp.createTemp('edupy_share_multi_');
    try {
      final xf = <XFile>[];
      var i = 0;
      for (final rel in _selectedDrawerPaths) {
        final bytes = await _service.readFile(widget.projectId, rel);
        final name = '${i}_${p.basename(rel)}';
        final f = File(p.join(tmpDir.path, name));
        await f.writeAsBytes(bytes, flush: true);
        xf.add(XFile(f.path));
        i++;
      }
      if (xf.isEmpty) {
        _showError('Nothing to share.');
        return;
      }
      await Share.shareXFiles(xf);
    } catch (_) {
      _showError('Failed to share files.');
    }
  }

  Future<void> _deleteSelectedCells() async {
    if (_selectedCellIds.isEmpty || _cells.length <= 1) {
      return;
    }
    final remove = _cells
        .where((c) => _selectedCellIds.contains(c.cell.id))
        .toList();
    if (remove.length >= _cells.length) {
      _showError('Keep at least one cell.');
      return;
    }
    setState(() {
      for (final vm in remove) {
        _cells.remove(vm);
        vm.controller.dispose();
        vm.focusNode.dispose();
      }
      _selectedCellIds.clear();
      _cellSelectMode = false;
    });
    _scheduleSave();
  }

  Future<void> _runSelectedCells() async {
    final ids = _selectedCellIds.toList();
    for (final vm in _cells) {
      if (!ids.contains(vm.cell.id)) {
        continue;
      }
      if (vm.cell.isCode) {
        await _runCell(vm);
      }
    }
  }

  void _exitCellSelectMode() {
    setState(() {
      _cellSelectMode = false;
      _selectedCellIds.clear();
    });
  }

  Future<void> _dismissRecoveryBanner() async {
    await RecoveryService.dismissReminder(widget.projectId);
    if (!mounted) {
      return;
    }
    setState(() {
      _showRecoveryBanner = false;
    });
  }

  void _markdownWrap(_CellViewModel cell, String left, String right) {
    final c = cell.controller;
    final value = c.value;
    final start = value.selection.start.clamp(0, value.text.length);
    final end = value.selection.end.clamp(0, value.text.length);
    final selected = value.text.substring(start, end);
    final insertion = '$left$selected$right';
    final nextText = value.text.replaceRange(start, end, insertion);
    final newOffset = start + insertion.length;
    c.value = value.copyWith(
      text: nextText,
      selection: TextSelection.collapsed(offset: newOffset.clamp(0, nextText.length)),
    );
  }

  void _markdownInsertSnippet(_CellViewModel cell, String snippet) {
    final c = cell.controller;
    final value = c.value;
    final offset = value.selection.baseOffset.clamp(0, value.text.length);
    final nextText = value.text.replaceRange(offset, offset, snippet);
    final newOffset = (offset + snippet.length).clamp(0, nextText.length);
    c.value = value.copyWith(
      text: nextText,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }

  void _insertPathIntoFocusedCell(String relativePath) {
    if (_cells.isEmpty) {
      return;
    }
    final cell = _cells.firstWhere(
      (item) => item.cell.id == _focusedCellId,
      orElse: () => _cells.first,
    );
    final selection = cell.controller.selection;
    final text = cell.controller.text;
    final start = selection.start >= 0
        ? selection.start.clamp(0, text.length)
        : text.length;
    final end = selection.end >= 0
        ? selection.end.clamp(0, text.length)
        : text.length;
    final newText = text.replaceRange(start, end, relativePath);
    cell.controller.text = newText;
    cell.controller.selection = TextSelection.collapsed(
      offset: start + relativePath.length,
    );
  }

  Future<void> _previewFile(ProjectFileEntry entry) async {
    if (entry.isDir) {
      return;
    }
    final bytes = await _service.readFile(widget.projectId, entry.relativePath);
    if (!mounted) {
      return;
    }
    final lower = entry.name.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg')) {
      await showDialog<void>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: Text(entry.relativePath),
            content: Image.memory(Uint8List.fromList(bytes)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
      return;
    }
    if (lower.endsWith('.csv') || lower.endsWith('.txt')) {
      final text = utf8.decode(bytes, allowMalformed: true);
      final allLines = text.split('\n');
      final lineCount = allLines.where((l) => l.isNotEmpty).length;
      var headerNote = '';
      if (lower.endsWith('.csv') && allLines.isNotEmpty) {
        final delim =
            allLines.first.contains('\t') && !allLines.first.contains(',')
                ? '\t'
                : ',';
        final colCount =
            delim == '\t'
                ? allLines.first.split('\t').length
                : allLines.first.split(',').length;
        headerNote =
            'Non‑empty lines: $lineCount (total raw lines ${allLines.length})\n'
            'Heuristic column count from first line: ~$colCount\n\n';
      } else {
        headerNote = 'Lines: ${allLines.length}\n\n';
      }
      final preview = allLines.take(22).join('\n');
      await showDialog<void>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: Text(entry.relativePath),
            content: SingleChildScrollView(
              child: SelectableText(
                '$headerNote$preview',
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(entry.relativePath),
          content: Text('File size: ${bytes.length} bytes'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _copyPath(String relativePath) async {
    await Clipboard.setData(ClipboardData(text: relativePath));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Copied $relativePath')));
  }

  Future<void> _exportProjectZip() async {
    final info = _projectInfo;
    if (info == null) {
      return;
    }
    await _saveNotebook();
    setState(() {
      _busy = true;
      _busyLabel = 'Exporting project';
    });
    try {
      final zipFile = await _service.exportProjectZip(info);
      await Share.shareXFiles([XFile(zipFile.path)], subject: info.name);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  Future<void> _exportIpynb() async {
    final doc = _document;
    if (doc == null) {
      return;
    }
    await _saveNotebook();
    setState(() {
      _busy = true;
      _busyLabel = 'Exporting .ipynb';
    });
    try {
      final file = await _service.exportIpynb(doc);
      await Share.shareXFiles([
        _service.asXFile(file, mimeType: 'application/x-ipynb+json'),
      ], subject: doc.name);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  void _toggleMarkdownEdit(_CellViewModel view) {
    setState(() {
      view.isMarkdownEditing = !view.isMarkdownEditing;
    });
  }

  void _setCellType(_CellViewModel view, String type) {
    if (view.cell.type == type) {
      return;
    }
    setState(() {
      view.cell.type = type;
      view.cell.outputs = CellOutput.empty();
      view.isMarkdownEditing = view.cell.isMarkdown;
      final previous = view.controller;
      final controller = CodeController(
        text: previous.text,
        language: view.cell.isMarkdown ? markdown : python,
      );
      controller.selection = previous.selection;
      controller.addListener(() {
        view.cell.source = controller.text;
        _dirtySinceLastSave = true;
        _scheduleSave();
      });
      view.controller = controller;
      previous.dispose();
    });
    _scheduleSave();
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showAbout() async {
    final info = await PackageInfo.fromPlatform();
    if (!mounted) {
      return;
    }
    showAboutDialog(
      context: context,
      applicationName: 'EduPy',
      applicationVersion: '${info.version} (${info.buildNumber})',
      children: const [
        SizedBox(height: 8),
        Text('Offline notebook app for Android.'),
        SizedBox(height: 8),
        Text('Developed by Ameen Ali'),
      ],
    );
  }

  void _toggleOutputs(_CellViewModel cell) {
    final next = !cell.outputsExpanded;
    if (!next) {
      _evictOutputImages(cell);
    }
    setState(() {
      cell.outputsExpanded = next;
    });
  }

  void _evictOutputImages(_CellViewModel cell) {
    final projectDir = _projectInfo?.path;
    if (projectDir == null || projectDir.isEmpty) {
      return;
    }
    for (final image in cell.cell.outputs.images) {
      if (image.savedPath.isEmpty) {
        continue;
      }
      final file = File(p.join(projectDir, image.savedPath));
      FileImage(file).evict();
    }
  }

  Widget _markdownPreviewBody(String markdown) {
    return MarkdownBody(
      data: markdown,
      selectable: true,
      styleSheet: MarkdownStyleSheet(
        p: const TextStyle(fontSize: 14, height: 1.4),
        code: TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
          backgroundColor: Colors.grey.shade200,
        ),
        codeblockDecoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }

  Widget _buildMarkdownView(_CellViewModel cell) {
    if (cell.isMarkdownEditing) {
      final sz = SettingsService.instance.editorFontSize;
      final ind = SettingsService.instance.indentSize;
      final wrap = SettingsService.instance.editorLineWrap;
      final toolbar = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Wrap(
          spacing: 4,
          children: [
            IconButton(
              tooltip: 'Bold',
              onPressed: () => _markdownWrap(cell, '**', '**'),
              icon: const Icon(Icons.format_bold, size: 20),
            ),
            IconButton(
              tooltip: 'Italic',
              onPressed: () => _markdownWrap(cell, '*', '*'),
              icon: const Icon(Icons.format_italic, size: 20),
            ),
            IconButton(
              tooltip: 'Insert heading',
              onPressed: () => _markdownInsertSnippet(cell, '\n## Heading\n'),
              icon: const Icon(Icons.title, size: 20),
            ),
            IconButton(
              tooltip: 'Insert link markdown',
              onPressed: () => _markdownInsertSnippet(cell, '[text](url)'),
              icon: const Icon(Icons.link, size: 20),
            ),
          ],
        ),
      );
      final editor = CodeCellEditor(
        controller: cell.controller,
        focusNode: cell.focusNode,
        indentSize: ind,
        fontSize: sz,
        lineNumberFontSize: (sz - 2).clamp(10, 20),
        wrap: wrap,
      );
      final column = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          toolbar,
          editor,
        ],
      );
      if (!SettingsService.instance.markdownSplitPreview) {
        return column;
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 520) {
            return column;
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: column),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, top: 4),
                  child: SingleChildScrollView(
                    child: ListenableBuilder(
                      listenable: cell.controller,
                      builder: (_, __) =>
                          _markdownPreviewBody(cell.controller.text),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: _markdownPreviewBody(cell.controller.text),
    );
  }

  Widget _buildCellCard(int index, _CellViewModel cell) {
    final elapsed = cell.cell.elapsedMs == null
        ? ''
        : '${cell.cell.elapsedMs} ms';
    return Card(
      key: ValueKey(cell.cell.id),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_cellSelectMode)
                  Checkbox(
                    value: _selectedCellIds.contains(cell.cell.id),
                    onChanged: (v) {
                      setState(() {
                        final on = v ?? false;
                        if (on) {
                          _selectedCellIds.add(cell.cell.id);
                        } else {
                          _selectedCellIds.remove(cell.cell.id);
                        }
                      });
                    },
                  ),
                ReorderableDragStartListener(
                  index: index,
                  child: const Padding(
                    padding: EdgeInsets.only(right: 2),
                    child: Tooltip(
                      message: 'Drag to reorder cells',
                      child: Icon(Icons.drag_handle, color: Colors.black45),
                    ),
                  ),
                ),
                Text(
                  'Cell ${index + 1}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: cell.cell.type,
                    items: const [
                      DropdownMenuItem(
                        value: NotebookCell.typeCode,
                        child: Text('Code'),
                      ),
                      DropdownMenuItem(
                        value: NotebookCell.typeMarkdown,
                        child: Text('Markdown'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        _setCellType(cell, value);
                      }
                    },
                  ),
                ),
                if (cell.cell.isCode)
                  IconButton(
                    icon: const Icon(Icons.play_arrow),
                    tooltip: 'Run cell',
                    onPressed: cell.isRunning
                        ? null
                        : () => _runCell(cell),
                  )
                else
                  IconButton(
                    icon: Icon(
                      cell.isMarkdownEditing ? Icons.visibility : Icons.edit,
                    ),
                    tooltip: cell.isMarkdownEditing ? 'Preview' : 'Edit',
                    onPressed: () => _toggleMarkdownEdit(cell),
                  ),
                if (cell.isRunning)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                if (elapsed.isNotEmpty)
                  Text(elapsed, style: const TextStyle(fontSize: 12)),
                if (_runAllPendingIds.contains(cell.cell.id))
                  Chip(
                    avatar: Icon(
                      Icons.hourglass_bottom,
                      size: 16,
                      color: Colors.grey.shade700,
                    ),
                    label: const Text('Queued'),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                if (cell.cell.isCode &&
                    cell.cell.lastRunAt != null &&
                    !cell.isRunning)
                  () {
                    final err = cell.cell.outputs.error;
                    if (err != null && err.type == 'TimeoutError') {
                      return Chip(
                        avatar: Icon(Icons.schedule, size: 16, color: Colors.deepOrange.shade800),
                        label: const Text('Timed out'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      );
                    }
                    if (err != null) {
                      return Chip(
                        avatar: Icon(Icons.error_outline, size: 16, color: Colors.red.shade800),
                        label: Text(err.type.replaceAll(RegExp('_'), ' '), style: TextStyle(fontSize: 13, color: Colors.red.shade900)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      );
                    }
                    if (cell.cell.outputs.hasOutput ||
                        elapsed.isNotEmpty) {
                      return Chip(
                        avatar: Icon(Icons.check_circle_outline, size: 16, color: Colors.teal.shade800),
                        label: Text('Finished', style: TextStyle(fontSize: 13, color: Colors.teal.shade900)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      );
                    }
                    return const SizedBox.shrink();
                  }(),
                if (cell.cell.isCode)
                  IconButton(
                    icon: const Icon(Icons.cleaning_services_outlined),
                    tooltip: 'Clear output',
                    onPressed: cell.cell.outputs.hasOutput
                        ? () => _clearCellOutputs(cell)
                        : null,
                  ),
                if (cell.cell.isCode && !_cellSelectMode)
                  IconButton(
                    icon: const Icon(Icons.content_cut_outlined),
                    tooltip: 'Split cell at cursor',
                    onPressed: () => _splitCellAtCursor(index),
                  ),
                if (index < _cells.length - 1 && !_cellSelectMode)
                  IconButton(
                    icon: const Icon(Icons.merge_type_outlined),
                    tooltip: 'Merge with cell below',
                    onPressed: () => _mergeWithCellBelow(index),
                  ),
                IconButton(
                  icon: const Icon(Icons.copy_all_outlined),
                  tooltip: 'Duplicate cell',
                  onPressed: () => _duplicateCell(index),
                ),
                IconButton(
                  icon: const Icon(Icons.vertical_align_top),
                  tooltip: 'Add cell above',
                  onPressed: () => _addCell(index: index),
                ),
                IconButton(
                  icon: const Icon(Icons.vertical_align_bottom),
                  tooltip: 'Add cell below',
                  onPressed: () => _addCell(index: index + 1),
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: 'Move up',
                  onPressed: () => _moveCell(index, -1),
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_downward),
                  tooltip: 'Move down',
                  onPressed: () => _moveCell(index, 1),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete cell',
                  onPressed: () => _deleteCell(index),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (cell.cell.isMarkdown)
              _buildMarkdownView(cell)
            else
              CodeCellEditor(
                controller: cell.controller,
                focusNode: cell.focusNode,
                indentSize: SettingsService.instance.indentSize,
                fontSize: SettingsService.instance.editorFontSize,
                lineNumberFontSize:
                    (SettingsService.instance.editorFontSize - 2).clamp(10, 20),
                wrap: SettingsService.instance.editorLineWrap,
              ),
            if (cell.cell.isCode)
              NotebookOutputPanel(
                output: cell.cell.outputs,
                projectDir: _projectInfo?.path ?? '',
                expanded: cell.outputsExpanded,
                onToggle: () => _toggleOutputs(cell),
                onCollapseAllOthers: _collapseAllOutputs,
                onShareSavedImage: _shareOutputPlot,
                kernelErrorHint: _kernelErrorHint(cell.cell.outputs),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Shortcuts(
      shortcuts: {
        LogicalKeySet(LogicalKeyboardKey.shift, LogicalKeyboardKey.enter):
            _RunCellAndAdvanceIntent(),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.enter):
            _RunCellIntent(),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyS):
            _SaveNotebookIntent(),
      },
      child: Actions(
        actions: {
          _RunCellIntent: CallbackAction<_RunCellIntent>(
            onInvoke: (_) => _runFocusedCell(),
          ),
          _RunCellAndAdvanceIntent: CallbackAction<_RunCellAndAdvanceIntent>(
            onInvoke: (_) => _runFocusedCell(advance: true),
          ),
          _SaveNotebookIntent: CallbackAction<_SaveNotebookIntent>(
            onInvoke: (_) => _saveNotebook(showToast: true),
          ),
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Scaffold(
                appBar: AppBar(
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(widget.projectName),
                      if (_saveInFlight)
                        Text(
                          'Saving…',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        )
                      else if (_dirtySinceLastSave)
                        Text(
                          'Unsaved changes',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color:
                                    Theme.of(context).colorScheme.tertiary,
                              ),
                        ),
                    ],
                  ),
                  actions: [
                    if (_cellSelectMode) ...[
                      IconButton(
                        tooltip: 'Run selected code cells',
                        icon: const Icon(Icons.play_circle_outline),
                        onPressed:
                            _selectedCellIds.isEmpty ? null : _runSelectedCells,
                      ),
                      IconButton(
                        tooltip: 'Delete selected',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _selectedCellIds.isEmpty
                            ? null
                            : () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text('Delete cells'),
                                    content: Text(
                                      'Remove ${_selectedCellIds.length} '
                                      'selected cell(s)?',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: const Text('Delete'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await _deleteSelectedCells();
                                }
                              },
                      ),
                      IconButton(
                        tooltip: 'Leave selection mode',
                        icon: const Icon(Icons.close),
                        onPressed: _exitCellSelectMode,
                      ),
                    ],
                    IconButton(
                      tooltip: _anyCellRunning
                          ? 'Stop running cell'
                          : 'Nothing running',
                      onPressed: !_anyCellRunning
                          ? null
                          : () {
                              _interruptKernelExecution();
                            },
                      icon: Icon(
                        Icons.stop_circle_outlined,
                        color: _anyCellRunning ? Colors.redAccent : null,
                      ),
                    ),
                    PopupMenuButton<String>(
                      onSelected: (value) {
                        switch (value) {
                          case 'save':
                            _saveNotebook(showToast: true);
                            break;
                          case 'run_all':
                            _runAll();
                            break;
                          case 'restart':
                            _restartKernel();
                            break;
                          case 'export_zip':
                            _exportProjectZip();
                            break;
                          case 'export_ipynb':
                            _exportIpynb();
                            break;
                          case 'import_file':
                            _importFile();
                            break;
                          case 'refresh_files':
                            _refreshFiles(force: true);
                            break;
                          case 'clear_outputs':
                            _clearOutputs();
                            break;
                          case 'about':
                            _showAbout();
                            break;
                          case 'expand_outputs':
                            _expandAllOutputs();
                            break;
                          case 'collapse_outputs':
                            _collapseAllOutputs();
                            break;
                          case 'export_html':
                            _exportNotebookHtml();
                            break;
                          case 'export_pdf':
                            _exportNotebookPdf();
                            break;
                          case 'kernel_health':
                            _kernelHealthCheck();
                            break;
                          case 'kernel_sheet':
                            _showKernelInfoSheet();
                            break;
                          case 'kernel_log':
                            _showKernelDebugLog();
                            break;
                          case 'cell_select':
                            setState(() {
                              _cellSelectMode = !_cellSelectMode;
                              if (!_cellSelectMode) {
                                _selectedCellIds.clear();
                              }
                            });
                            break;
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'save',
                          child: Text('Save'),
                        ),
                        const PopupMenuItem(
                          value: 'run_all',
                          child: Text('Run all'),
                        ),
                        const PopupMenuItem(
                          value: 'restart',
                          child: Text('Restart kernel'),
                        ),
                        const PopupMenuItem(
                          value: 'kernel_health',
                          child: Text('Kernel health'),
                        ),
                        const PopupMenuItem(
                          value: 'kernel_sheet',
                          child: Text('Last kernel probe'),
                        ),
                        const PopupMenuItem(
                          value: 'kernel_log',
                          child: Text('Kernel debug log'),
                        ),
                        const PopupMenuItem(
                          value: 'collapse_outputs',
                          child: Text('Collapse all outputs'),
                        ),
                        const PopupMenuItem(
                          value: 'expand_outputs',
                          child: Text('Expand all outputs'),
                        ),
                        const PopupMenuItem(
                          value: 'cell_select',
                          child: Text('Select cells'),
                        ),
                        const PopupMenuItem(
                          value: 'export_zip',
                          child: Text('Export Project ZIP'),
                        ),
                        const PopupMenuItem(
                          value: 'export_ipynb',
                          child: Text('Export as .ipynb'),
                        ),
                        const PopupMenuItem(
                          value: 'export_html',
                          child: Text('Export as HTML'),
                        ),
                        const PopupMenuItem(
                          value: 'export_pdf',
                          child: Text('Export as PDF'),
                        ),
                        const PopupMenuItem(
                          value: 'import_file',
                          child: Text('Import into data/'),
                        ),
                        const PopupMenuItem(
                          value: 'refresh_files',
                          child: Text('Refresh files'),
                        ),
                        const PopupMenuItem(
                          value: 'clear_outputs',
                          child: Text('Clear outputs'),
                        ),
                        const PopupMenuItem(
                          value: 'about',
                          child: Text('About'),
                        ),
                      ],
                    ),
                  ],
                ),
                drawer: Drawer(
                  child: SafeArea(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        ListTile(
                          title: const Text('Project files'),
                          subtitle: Text(
                            _drawerMultiSelect &&
                                    _selectedDrawerPaths.isNotEmpty
                                ? '${_selectedDrawerPaths.length} selected'
                                : 'Browse data and outputs.',
                          ),
                          trailing: SizedBox(
                            width: (_drawerMultiSelect &&
                                        _selectedDrawerPaths.isNotEmpty
                                    ? 88
                                    : 48)
                                .toDouble(),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (_drawerMultiSelect &&
                                    _selectedDrawerPaths.isNotEmpty)
                                  IconButton(
                                    tooltip: 'Share selected',
                                    icon: const Icon(Icons.share),
                                    onPressed: () => _shareSelectedDrawerFiles(),
                                  ),
                                IconButton(
                                  tooltip: _drawerMultiSelect
                                      ? 'Clear selection mode'
                                      : 'Select multiple files',
                                  icon: Icon(
                                    _drawerMultiSelect ? Icons.done : Icons.checklist,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _drawerMultiSelect = !_drawerMultiSelect;
                                      if (!_drawerMultiSelect) {
                                        _selectedDrawerPaths.clear();
                                      }
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        NotebookFileSection(
                          title: 'data/',
                          sort: _dataSort,
                          onSortChanged: (mode) =>
                              setState(() => _dataSort = mode),
                          selectionMode: _drawerMultiSelect,
                          selectedPaths: _selectedDrawerPaths,
                          onToggleSelect: (path, selected) {
                            setState(() {
                              if (selected) {
                                _selectedDrawerPaths.add(path);
                              } else {
                                _selectedDrawerPaths.remove(path);
                              }
                            });
                          },
                          files: _sortedDrawerFiles(_dataFiles, _dataSort),
                          onPreview: _previewFile,
                          onCopyPath: _copyPath,
                          onInsertPath: _insertPathIntoFocusedCell,
                          onUpload: _importFile,
                          onRename: _renameListedFile,
                          onDelete: _deleteListedFile,
                        ),
                        NotebookFileSection(
                          title: 'outputs/',
                          sort: _outputSort,
                          onSortChanged: (mode) =>
                              setState(() => _outputSort = mode),
                          selectionMode: _drawerMultiSelect,
                          selectedPaths: _selectedDrawerPaths,
                          onToggleSelect: (path, selected) {
                            setState(() {
                              if (selected) {
                                _selectedDrawerPaths.add(path);
                              } else {
                                _selectedDrawerPaths.remove(path);
                              }
                            });
                          },
                          files: _sortedDrawerFiles(_outputFiles, _outputSort),
                          onPreview: _previewFile,
                          onCopyPath: _copyPath,
                          onInsertPath: _insertPathIntoFocusedCell,
                          onDownload: _downloadFile,
                          onRename: _renameListedFile,
                          onDelete: _deleteListedFile,
                        ),
                      ],
                    ),
                  ),
                ),
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_showRecoveryBanner)
                      Material(
                        elevation: 1,
                        child: ListTile(
                          leading: Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.orange.shade800,
                          ),
                          title: const Text(
                            'Unsaved edits may have been interrupted last exit.',
                          ),
                          subtitle: const Text(
                            'Save soon. Dismiss once you\'re satisfied nothing was lost.',
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: _dismissRecoveryBanner,
                          ),
                        ),
                      ),
                    Expanded(
                      child: ReorderableListView.builder(
                        padding: const EdgeInsets.only(bottom: 92),
                        buildDefaultDragHandles: false,
                        itemCount: _cells.length,
                        onReorder: _onReorderCells,
                        itemBuilder: (context, index) =>
                            _buildCellCard(index, _cells[index]),
                      ),
                    ),
                  ],
                ),
                floatingActionButton: FloatingActionButton.extended(
                  onPressed: () => _addCell(index: _cells.length),
                  icon: const Icon(Icons.add),
                  label: const Text('Add cell'),
                ),
              ),
              if (_busy)
                Positioned.fill(
                  child: Container(
                    color: Colors.black45,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const CircularProgressIndicator(),
                        if (_busyLabel != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _busyLabel!,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CellViewModel {
  _CellViewModel({
    required this.cell,
    required this.controller,
    required this.focusNode,
    required this.isMarkdownEditing,
  });

  final NotebookCell cell;
  CodeController controller;
  final FocusNode focusNode;
  bool isRunning = false;
  bool isMarkdownEditing;
  bool outputsExpanded = true;
}

class _RunCellIntent extends Intent {
  const _RunCellIntent();
}

class _RunCellAndAdvanceIntent extends Intent {
  const _RunCellAndAdvanceIntent();
}

class _SaveNotebookIntent extends Intent {
  const _SaveNotebookIntent();
}
