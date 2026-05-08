import 'package:flutter_test/flutter_test.dart';

import 'package:edupy/utils/name_sanitizer.dart';

void main() {
  group('sanitizeProjectName', () {
    test('replaces invalid characters and trims', () {
      const raw = '  My:Project?  ';
      final result = sanitizeProjectName(raw);
      expect(result, 'My_Project_');
    });

    test('uses default when blank', () {
      final result = sanitizeProjectName('   ');
      expect(result, 'Project');
    });
  });

  group('sanitizeFileName', () {
    test('replaces invalid characters', () {
      const raw = 'data|file?.txt';
      final result = sanitizeFileName(raw);
      expect(result, 'data_file_.txt');
    });

    test('uses fallback for blank', () {
      final result = sanitizeFileName('   ', fallback: 'note');
      expect(result, 'note');
    });
  });
}
