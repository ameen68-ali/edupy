import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:edupy/services/ipynb_converter.dart';
import 'package:edupy/models/notebook_models.dart';

void main() {
  test('ipynb import writes image outputs', () async {
    final tempDir = await Directory.systemTemp.createTemp('edupy_ipynb_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final imageBytes = base64Encode(List<int>.filled(10, 1));
    final ipynb = {
      'cells': [
        {
          'cell_type': 'code',
          'source': 'print("hi")',
          'outputs': [
            {
              'output_type': 'display_data',
              'data': {'image/png': imageBytes},
            },
          ],
        },
      ],
    };

    final doc = IpynbConverter.fromIpynb(
      ipynb,
      projectId: 'proj',
      name: 'Test',
      projectDir: tempDir,
    );

    expect(doc.cells.length, 1);
    final output = doc.cells.first.outputs;
    expect(output.images.length, 1);
    expect(output.images.first.savedPath, startsWith('outputs/'));

    final saved = File(tempDir.path + '/' + output.images.first.savedPath);
    expect(saved.existsSync(), isTrue);
  });

  test('ipynb export includes markdown cells', () {
    final doc = NotebookDocument(
      id: 'doc',
      name: 'Doc',
      createdAt: DateTime.utc(2024, 1, 1),
      updatedAt: DateTime.utc(2024, 1, 1),
      cells: [
        NotebookCell(
          id: 'm1',
          source: '# Title',
          type: NotebookCell.typeMarkdown,
          outputs: CellOutput.empty(),
        ),
      ],
    );

    final ipynb = IpynbConverter.toIpynb(doc);
    final cells = ipynb['cells'] as List<dynamic>;
    final cell = cells.first as Map<String, dynamic>;

    expect(cell['cell_type'], 'markdown');
    expect(cell['source'], '# Title');
  });
}
