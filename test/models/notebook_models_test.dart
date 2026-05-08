import 'package:flutter_test/flutter_test.dart';

import 'package:edupy/models/notebook_models.dart';

void main() {
  test('CellOutput.hasOutput detects content', () {
    final empty = CellOutput.empty();
    expect(empty.hasOutput, isFalse);

    final withStdout = CellOutput(
      stdout: 'hello',
      stderr: '',
      repr: '',
      images: <CellImage>[],
    );
    expect(withStdout.hasOutput, isTrue);
  });

  test('NotebookDocument round-trips JSON', () {
    final doc = NotebookDocument(
      id: 'abc',
      name: 'Test',
      createdAt: DateTime.utc(2024, 1, 1),
      updatedAt: DateTime.utc(2024, 1, 2),
      cells: [
        NotebookCell(
          id: 'cell-1',
          source: 'print(1)',
          outputs: CellOutput.empty(),
        ),
      ],
    );
    final json = doc.toJson();
    final decoded = NotebookDocument.fromJson(json);

    expect(decoded.id, 'abc');
    expect(decoded.name, 'Test');
    expect(decoded.cells.length, 1);
    expect(decoded.cells.first.source, 'print(1)');
  });
}
