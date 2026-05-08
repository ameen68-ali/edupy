import 'package:flutter_test/flutter_test.dart';

import 'package:edupy/data/notebook_templates.dart';

void main() {
  test('items lists all templates and each builds a non-empty notebook', () {
    final items = NotebookTemplates.items();
    expect(items.length, 11);
    for (final item in items) {
      final doc = NotebookTemplates.build(
        templateId: item.id,
        projectId: 'p',
        projectName: 'N',
      );
      expect(doc.cells, isNotEmpty);
    }
  });
}
