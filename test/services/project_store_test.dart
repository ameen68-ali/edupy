import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:edupy/models/notebook_models.dart';
import 'package:edupy/services/project_store.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('edupy_test_');
    ProjectStore.setBaseDirForTesting(tempDir);
  });

  tearDown(() async {
    ProjectStore.clearBaseDirOverride();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('create/list/rename/delete project flow', () async {
    final created = await ProjectStore.createProject('My Project');
    expect(created.name, 'My Project');

    final projects = await ProjectStore.listProjects();
    expect(projects.length, 1);

    await ProjectStore.renameProject(created.id, 'Renamed');
    final updated = await ProjectStore.getProjectInfo(created.id);
    expect(updated.name, 'Renamed');

    await ProjectStore.deleteProject(created.id);
    final afterDelete = await ProjectStore.listProjects();
    expect(afterDelete, isEmpty);
  });

  test('import/read/list files stays within project', () async {
    final created = await ProjectStore.createProject('Files');
    await ProjectStore.importFile(created.id, '../evil.txt', utf8.encode('x'));

    final dataPath = p.join(created.path, 'data', 'evil.txt');
    expect(File(dataPath).existsSync(), isTrue);

    final outside = File(p.join(tempDir.path, 'evil.txt'));
    expect(outside.existsSync(), isFalse);

    final entries = await ProjectStore.listFiles(created.id, 'data');
    expect(entries.any((e) => e.name == 'evil.txt'), isTrue);

    final bytes = await ProjectStore.readFile(created.id, 'data/evil.txt');
    expect(utf8.decode(bytes), 'x');
  });

  test('save notebook writes JSON', () async {
    final created = await ProjectStore.createProject('Notebook');
    final doc = NotebookDocument.empty(id: created.id, name: created.name);
    await ProjectStore.saveNotebook(created.id, jsonEncode(doc.toJson()));

    final info = await ProjectStore.getProjectInfo(created.id);
    expect(info.notebookJson.contains('"id":"${created.id}"'), isTrue);
  });
}
