import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../data/notebook_templates.dart';
import '../models/notebook_models.dart';
import '../sample/sample_project.dart';
import '../services/platform_channel.dart';
import '../services/project_store.dart';
import '../services/settings_service.dart';
import 'notebook_screen.dart';
import 'settings_screen.dart';

enum _ProjectSort {
  recent,
  nameAsc,
  nameDesc,
  favoritesFirst,
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _uuid = const Uuid();
  final _searchController = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  List<ProjectInfo> _projects = <ProjectInfo>[];
  String? _lastOpenedProjectId;
  _ProjectSort _sort = _ProjectSort.recent;

  @override
  void initState() {
    super.initState();
    _lastOpenedProjectId = SettingsService.instance.lastOpenedProjectId;
    SettingsService.instance.addListener(_onSettingsChanged);
    _searchController.addListener(() => setState(() {}));
    _loadProjects();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowOnboarding();
    });
  }

  void _onSettingsChanged() {
    if (mounted) {
      _lastOpenedProjectId = SettingsService.instance.lastOpenedProjectId;
      setState(() {});
    }
  }

  @override
  void dispose() {
    SettingsService.instance.removeListener(_onSettingsChanged);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _maybeShowOnboarding() async {
    final s = SettingsService.instance;
    if (s.onboardingDone || !mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Welcome to EduPy'),
          content: const SingleChildScrollView(
            child: Text(
              'Create a project, add code or Markdown cells, run Python locally, '
              'and keep files in data/ and outputs/.\n\n'
              'Tip: open the menu for import, export, kernel health, and settings.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () {
                s.setOnboardingDone(true);
                Navigator.pop(context);
              },
              child: const Text('Got it'),
            ),
          ],
        );
      },
    );
  }

  DateTime _updatedAt(ProjectInfo p) {
    try {
      final map = jsonDecode(p.notebookJson) as Map<String, dynamic>;
      return DateTime.tryParse(map['updatedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
    } catch (_) {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  List<ProjectInfo> get _visibleProjects {
    var list = List<ProjectInfo>.from(_projects);
    final q = _searchController.text.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where(
            (p) =>
                p.name.toLowerCase().contains(q) ||
                p.id.toLowerCase().contains(q),
          )
          .toList();
    }
    final fav = SettingsService.instance;
    switch (_sort) {
      case _ProjectSort.nameAsc:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case _ProjectSort.nameDesc:
        list.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
        break;
      case _ProjectSort.recent:
        list.sort((a, b) => _updatedAt(b).compareTo(_updatedAt(a)));
        break;
      case _ProjectSort.favoritesFirst:
        list.sort((a, b) {
          final fa = fav.isFavorite(a.id);
          final fb = fav.isFavorite(b.id);
          if (fa != fb) {
            return fa ? -1 : 1;
          }
          return _updatedAt(b).compareTo(_updatedAt(a));
        });
        break;
    }
    return list;
  }

  Future<void> _loadProjects() async {
    setState(() {
      _loading = true;
    });
    try {
      var projects = await ProjectStore.listProjects();
      if (projects.isEmpty) {
        final created = await ProjectStore.createProject('Sample Project');
        await _createSampleProject(created);
        projects = await ProjectStore.listProjects();
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _projects = projects;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        _showError('Failed to load projects.');
        setState(() {
          _loading = false;
        });
      }
    }
  }

  String _projectSubtitle(ProjectInfo project) {
    try {
      final map = jsonDecode(project.notebookJson) as Map<String, dynamic>;
      final cells = map['cells'] as List<dynamic>? ?? const [];
      final n = cells.length;
      return '${n == 1 ? '1 cell' : '$n cells'} · tap to open';
    } catch (_) {
      return project.id;
    }
  }

  Future<void> _createFromTemplate() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: ListView(
            children: [
              const ListTile(
                title: Text('Start from a template'),
                subtitle: Text('Pick a starter layout — you can edit everything later.'),
              ),
              ...NotebookTemplates.items().map(
                (item) {
                  return ListTile(
                    title: Text(item.title),
                    subtitle: Text(item.blurb),
                    onTap: () => Navigator.pop(ctx, item.id),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted || choice == null) {
      return;
    }
    final name = await _promptForName('New project', 'Notebook name');
    if (!mounted || name == null) {
      return;
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      _showError('Project name is required.');
      return;
    }
    try {
      final created = await ProjectStore.createProject(trimmed);
      final now = DateTime.now().toUtc();
      final tmpl = NotebookTemplates.build(
        templateId: choice,
        projectId: created.id,
        projectName: trimmed,
      );
      final doc = NotebookDocument(
        id: created.id,
        name: trimmed,
        createdAt: now,
        updatedAt: now,
        cells: tmpl.cells
            .map(
              (cell) => NotebookCell(
                id: _uuid.v4(),
                source: cell.source,
                outputs: CellOutput.empty(),
                type: cell.type,
              ),
            )
            .toList(),
      );
      await ProjectStore.saveNotebook(
        created.id,
        jsonEncode(doc.toJson()),
      );
      await _loadProjects();
    } catch (_) {
      _showError('Failed to create project from template.');
    }
  }

  Future<void> _reportIssue() async {
    final info = await PackageInfo.fromPlatform();
    final subject = Uri.encodeComponent('EduPy feedback');
    final body = Uri.encodeComponent(
      'Version ${info.version} (${info.buildNumber})\n\nDescribe the issue:\n',
    );
    final uri = Uri.parse('mailto:?subject=$subject&body=$body');
    try {
      final ok = await launchUrl(uri);
      if (!ok && mounted) {
        _showError('Unable to open an email app.');
      }
    } catch (_) {
      if (mounted) {
        _showError('Unable to open an email app.');
      }
    }
  }

  Future<void> _createSampleProject(ProjectInfo info) async {
    final csvBytes = Uint8List.fromList(utf8.encode(sampleCsv));
    await ProjectStore.importFile(info.id, 'sample.csv', csvBytes);
    await ProjectStore.importFile(
      info.id,
      'sample.jpg',
      decodeSampleImageBytes(),
    );
    final sampleNotebook = buildSampleNotebook(info.id, info.name);
    await ProjectStore.saveNotebook(
      info.id,
      jsonEncode(sampleNotebook.toJson()),
    );
  }

  Future<void> _createProject() async {
    final name = await _promptForName('New Project', 'Notebook name');
    if (name == null) {
      return;
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      if (mounted) {
        _showError('Project name is required.');
      }
      return;
    }
    try {
      final created = await ProjectStore.createProject(trimmed);
      final notebook = NotebookDocument(
        id: created.id,
        name: created.name,
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
        cells: [
          NotebookCell(id: _uuid.v4(), source: '', outputs: CellOutput.empty()),
        ],
      );
      await ProjectStore.saveNotebook(
        created.id,
        jsonEncode(notebook.toJson()),
      );
      await _loadProjects();
    } catch (_) {
      _showError('Failed to create project.');
    }
  }

  Future<void> _renameProject(ProjectInfo project) async {
    final name = await _promptForName(
      'Rename Project',
      'New name',
      initial: project.name,
    );
    if (name == null || name.trim().isEmpty) {
      return;
    }
    try {
      await ProjectStore.renameProject(project.id, name.trim());
      await _loadProjects();
    } catch (_) {
      _showError('Failed to rename project.');
    }
  }

  Future<void> _deleteProject(ProjectInfo project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete project'),
          content: Text('Delete "${project.name}" and all its files?'),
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
        );
      },
    );
    if (confirmed != true) {
      return;
    }
    try {
      await ProjectStore.deleteProject(project.id);
      await _loadProjects();
    } catch (_) {
      _showError('Failed to delete project.');
    }
  }

  Future<String?> _promptForName(
    String title,
    String hint, {
    String? initial,
  }) async {
    if (!mounted) {
      return null;
    }
    final controller = TextEditingController(text: initial ?? '');
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(title),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(hintText: hint),
              onSubmitted: (value) =>
                  Navigator.of(dialogContext).pop(value),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(controller.text),
                child: const Text('Save'),
              ),
            ],
          );
        },
      );
      return name;
    } finally {
      controller.dispose();
    }
  }

  Future<void> _openProject(ProjectInfo project) async {
    if (_lastOpenedProjectId != null && _lastOpenedProjectId != project.id) {
      try {
        await PlatformChannel.kernelRestart(project.id, project.path);
      } catch (_) {
        _showError('Failed to reset kernel.');
      }
    }
    await SettingsService.instance.setLastOpenedProjectId(project.id);
    _lastOpenedProjectId = project.id;
    if (!mounted) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            NotebookScreen(projectId: project.id, projectName: project.name),
      ),
    );
    await _loadProjects();
  }

  Future<void> _importProjectZip() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) {
      return;
    }
    final file = picked.files.first;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    final xfile = XFile.fromData(
      bytes,
      name: file.name,
      mimeType: 'application/zip',
    );
    setState(() {
      _busy = true;
    });
    try {
      await ProjectStore.importProjectZip(xfile);
      await _loadProjects();
    } catch (_) {
      _showError('Failed to import project zip.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _importIpynb() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['ipynb'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) {
      return;
    }
    final file = picked.files.first;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    final xfile = XFile.fromData(
      bytes,
      name: file.name,
      mimeType: 'application/x-ipynb+json',
    );
    setState(() {
      _busy = true;
    });
    try {
      await ProjectStore.importIpynb(xfile);
      await _loadProjects();
    } catch (_) {
      _showError('Failed to import .ipynb.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text('EduPy'),
            actions: [
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
              ),
              IconButton(
                onPressed: _loadProjects,
                icon: const Icon(Icons.refresh),
              ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  switch (value) {
                    case 'import_zip':
                      _importProjectZip();
                      break;
                    case 'import_ipynb':
                      _importIpynb();
                      break;
                    case 'about':
                      _showAbout();
                      break;
                    case 'report':
                      _reportIssue();
                      break;
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'import_zip',
                    child: Text('Import Project ZIP'),
                  ),
                  PopupMenuItem(
                    value: 'import_ipynb',
                    child: Text('Import .ipynb'),
                  ),
                  PopupMenuItem(
                    value: 'report',
                    child: Text('Report issue'),
                  ),
                  PopupMenuItem(value: 'about', child: Text('About')),
                ],
              ),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer.withValues(
                          alpha: 0.45,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Welcome to EduPy',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _projects.isEmpty
                                ? 'Create your first notebook project to start coding.'
                                : 'Manage your notebook projects and open one to continue.',
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: _createProject,
                                icon: const Icon(Icons.add),
                                label: const Text('New Project'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _importProjectZip,
                                icon: const Icon(Icons.archive_outlined),
                                label: const Text('Import ZIP'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _importIpynb,
                                icon: const Icon(Icons.file_open_outlined),
                                label: const Text('Import .ipynb'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _createFromTemplate,
                                icon: const Icon(Icons.article_outlined),
                                label: const Text('From template'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Projects',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Chip(
                                label: Text(
                                  _searchController.text.isEmpty
                                      ? '${_projects.length}'
                                      : '${_visibleProjects.length}'
                                          '/${_projects.length}',
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              const Spacer(),
                              DropdownButton<_ProjectSort>(
                                value: _sort,
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _sort = v);
                                  }
                                },
                                items: const [
                                  DropdownMenuItem(
                                    value: _ProjectSort.recent,
                                    child: Text('Recent'),
                                  ),
                                  DropdownMenuItem(
                                    value: _ProjectSort.favoritesFirst,
                                    child: Text('Favorites'),
                                  ),
                                  DropdownMenuItem(
                                    value: _ProjectSort.nameAsc,
                                    child: Text('Name A-Z'),
                                  ),
                                  DropdownMenuItem(
                                    value: _ProjectSort.nameDesc,
                                    child: Text('Name Z-A'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _searchController,
                            decoration: InputDecoration(
                              hintText: 'Search projects…',
                              prefixIcon: const Icon(Icons.search),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              isDense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 0),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _projects.isEmpty
                          ? const Center(child: Text('No projects yet.'))
                          : _visibleProjects.isEmpty
                              ? Center(
                                  child: Text(
                                    'No matches for '
                                    '${_searchController.text.isEmpty ? 'filter' : 'search'}.',
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _visibleProjects.length,
                                  itemBuilder: (context, index) {
                                    final project = _visibleProjects[index];
                                    final pinned = SettingsService.instance
                                        .isFavorite(project.id);
                                    final recent = SettingsService.instance
                                            .lastOpenedProjectId ==
                                        project.id;
                                    return Card(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      elevation:
                                          recent ? 2 : 1,
                                      child: ListTile(
                                        leading: CircleAvatar(
                                          backgroundColor:
                                              pinned ? Colors.amber.shade100 : null,
                                          child: Text(
                                            project.name.isEmpty
                                                ? 'P'
                                                : project.name[0]
                                                    .toUpperCase(),
                                          ),
                                        ),
                                        title: Row(
                                          children: [
                                            Expanded(child: Text(project.name)),
                                            if (recent)
                                              Padding(
                                                padding:
                                                    const EdgeInsets.only(right: 4),
                                                child: Text(
                                                  'Last opened',
                                                  style: theme.textTheme.labelSmall?.copyWith(
                                                    color:
                                                        theme.colorScheme.primary,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        subtitle: Text(_projectSubtitle(project)),
                                        onTap: () => _openProject(project),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: pinned
                                                  ? 'Unpin'
                                                  : 'Pin favorite',
                                              icon: Icon(
                                                pinned
                                                    ? Icons.star
                                                    : Icons.star_border_outlined,
                                                color: pinned
                                                    ? Colors.amber.shade800
                                                    : null,
                                              ),
                                              onPressed: () => SettingsService
                                                  .instance
                                                  .toggleFavorite(project.id),
                                            ),
                                            PopupMenuButton<String>(
                                              onSelected: (value) {
                                                switch (value) {
                                                  case 'rename':
                                                    _renameProject(project);
                                                    break;
                                                  case 'delete':
                                                    _deleteProject(project);
                                                    break;
                                                }
                                              },
                                              itemBuilder: (context) =>
                                                  const [
                                                PopupMenuItem(
                                                  value: 'rename',
                                                  child: Text('Rename'),
                                                ),
                                                PopupMenuItem(
                                                  value: 'delete',
                                                  child: Text('Delete'),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _createProject,
            icon: const Icon(Icons.add),
            label: const Text('New Project'),
          ),
        ),
        if (_busy)
          Positioned.fill(
            child: Container(
              color: Colors.black45,
              child: const Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }
}
