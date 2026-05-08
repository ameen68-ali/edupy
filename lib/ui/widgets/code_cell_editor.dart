import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_editor/flutter_code_editor.dart';
import 'package:flutter_highlight/themes/github.dart';

class CodeCellEditor extends StatefulWidget {
  const CodeCellEditor({
    super.key,
    required this.controller,
    required this.focusNode,
    this.readOnly = false,
    this.indentSize = 4,
    this.fontSize = 14,
    this.lineNumberFontSize = 12,
    this.wrap = false,
  });

  final CodeController controller;
  final FocusNode focusNode;
  final bool readOnly;
  final int indentSize;
  final double fontSize;
  final double lineNumberFontSize;
  final bool wrap;

  @override
  State<CodeCellEditor> createState() => _CodeCellEditorState();
}

class _CodeCellEditorState extends State<CodeCellEditor> {
  String get _indentUnit => List.filled(widget.indentSize, ' ').join();

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      onKeyEvent: _handleKeyEvent,
      child: CodeTheme(
        data: CodeThemeData(styles: githubTheme),
        child: CodeField(
          controller: widget.controller,
          readOnly: widget.readOnly,
          wrap: widget.wrap,
          textStyle: TextStyle(
            fontFamily: 'monospace',
            fontSize: widget.fontSize,
            height: 1.35,
          ),
          gutterStyle: GutterStyle(
            textStyle: TextStyle(
              fontFamily: 'monospace',
              fontSize: widget.lineNumberFontSize,
              color: Colors.grey,
            ),
            width: 52,
            margin: 10,
            showErrors: false,
            showFoldingHandles: false,
          ),
        ),
      ),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || widget.readOnly) {
      return KeyEventResult.ignored;
    }

    final keyboard = HardwareKeyboard.instance;
    final isCtrlOrMeta = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      if (keyboard.isShiftPressed) {
        _outdentSelection();
      } else {
        _indentSelection();
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.slash && isCtrlOrMeta) {
      _toggleComment();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.enter &&
        !keyboard.isShiftPressed &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed &&
        !keyboard.isAltPressed) {
      _insertAutoIndent();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _indentSelection() {
    final controller = widget.controller;
    final value = controller.value;
    if (value.selection.isCollapsed) {
      _replaceSelection(_indentUnit, value.selection.start + _indentUnit.length);
      return;
    }
    final updated = _applyLineTransform(value, (line) => _indentUnit + line, adjust: _indentUnit.length);
    controller.value = updated;
  }

  void _outdentSelection() {
    final controller = widget.controller;
    final value = controller.value;
    if (value.selection.isCollapsed) {
      final lineStart = _lineStartOffset(value.text, value.selection.start);
      final leading = _leadingWhitespace(value.text.substring(lineStart));
      final removeCount = _outdentCount(leading);
      if (removeCount == 0) {
        return;
      }
      final start = lineStart;
      final end = lineStart + removeCount;
      final newText = value.text.replaceRange(start, end, '');
      final newOffset = (value.selection.start - removeCount).clamp(lineStart, value.selection.start);
      controller.value = value.copyWith(
        text: newText,
        selection: TextSelection.collapsed(offset: newOffset),
      );
      return;
    }

    final updated = _applyLineTransform(value, (line) {
      final leading = _leadingWhitespace(line);
      final removeCount = _outdentCount(leading);
      return line.substring(removeCount);
    }, adjust: -1);
    controller.value = updated;
  }

  void _toggleComment() {
    final controller = widget.controller;
    final value = controller.value;
    if (value.selection.isCollapsed) {
      final lineStart = _lineStartOffset(value.text, value.selection.start);
      final lineEnd = _lineEndOffset(value.text, value.selection.start);
      final line = value.text.substring(lineStart, lineEnd);
      final updatedLine = _toggleLineComment(line);
      final newText = value.text.replaceRange(lineStart, lineEnd, updatedLine);
      controller.value = value.copyWith(
        text: newText,
        selection: TextSelection.collapsed(
          offset: (value.selection.start + (updatedLine.length - line.length)).clamp(0, newText.length),
        ),
      );
      return;
    }

    final updated = _applyLineTransform(value, _toggleLineComment, adjust: 0, commentToggle: true);
    controller.value = updated;
  }

  void _insertAutoIndent() {
    final controller = widget.controller;
    final value = controller.value;
    final start = value.selection.start;
    final end = value.selection.end;
    final lineStart = _lineStartOffset(value.text, start);
    final linePrefix = value.text.substring(lineStart, start);
    final indent = _leadingWhitespace(linePrefix);
    final trimmed = linePrefix.trimRight();
    final extraIndent = trimmed.endsWith(':') ? _indentUnit : '';
    final insertText = '\n$indent$extraIndent';
    final newText = value.text.replaceRange(start, end, insertText);
    final newOffset = start + insertText.length;
    controller.value = value.copyWith(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }

  TextEditingValue _applyLineTransform(
    TextEditingValue value,
    String Function(String line) transform, {
    required int adjust,
    bool commentToggle = false,
  }) {
    final text = value.text;
    final selection = value.selection;
    final lineRanges = _selectedLineRanges(text, selection);
    final lines = text.split('\n');
    final updatedLines = <String>[];
    var lineIndex = 0;
    var startDelta = 0;
    var endDelta = 0;

    for (final line in lines) {
      final inRange = lineRanges.contains(lineIndex);
      if (inRange) {
        final newLine = transform(line);
        if (commentToggle) {
          final diff = newLine.length - line.length;
          if (lineIndex == lineRanges.first) {
            startDelta += diff;
          }
          endDelta += diff;
        } else if (adjust != 0) {
          final diff = newLine.length - line.length;
          if (lineIndex == lineRanges.first) {
            startDelta += diff;
          }
          endDelta += diff;
        }
        updatedLines.add(newLine);
      } else {
        updatedLines.add(line);
      }
      lineIndex += 1;
    }

    final newText = updatedLines.join('\n');
    final newSelection = TextSelection(
      baseOffset: (selection.baseOffset + startDelta).clamp(0, newText.length),
      extentOffset: (selection.extentOffset + endDelta).clamp(0, newText.length),
    );
    return value.copyWith(text: newText, selection: newSelection);
  }

  List<int> _selectedLineRanges(String text, TextSelection selection) {
    final lineStarts = _lineStartOffsets(text);
    final endPos = _effectiveSelectionEnd(text, selection);
    final startLine = _lineIndexForPosition(lineStarts, selection.start);
    final endLine = _lineIndexForPosition(lineStarts, endPos);
    return List<int>.generate(endLine - startLine + 1, (i) => startLine + i);
  }

  int _effectiveSelectionEnd(String text, TextSelection selection) {
    var endPos = selection.end;
    if (endPos > selection.start && endPos > 0 && text[endPos - 1] == '\n') {
      endPos -= 1;
    }
    return endPos;
  }

  List<int> _lineStartOffsets(String text) {
    final starts = <int>[0];
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 10) {
        starts.add(i + 1);
      }
    }
    return starts;
  }

  int _lineIndexForPosition(List<int> lineStarts, int position) {
    for (var i = 0; i < lineStarts.length; i++) {
      final end = i + 1 < lineStarts.length ? lineStarts[i + 1] - 1 : null;
      if (end == null || position <= end) {
        return i;
      }
    }
    return lineStarts.length - 1;
  }

  int _lineStartOffset(String text, int position) {
    final index = text.lastIndexOf('\n', position - 1);
    return index == -1 ? 0 : index + 1;
  }

  int _lineEndOffset(String text, int position) {
    final index = text.indexOf('\n', position);
    return index == -1 ? text.length : index;
  }

  String _leadingWhitespace(String text) {
    final match = RegExp(r'^[ \t]+').firstMatch(text);
    return match?.group(0) ?? '';
  }

  int _outdentCount(String leading) {
    if (leading.startsWith('\t')) {
      return 1;
    }
    if (leading.isEmpty) {
      return 0;
    }
    final count = leading.length.clamp(0, _indentUnit.length);
    return count;
  }

  String _toggleLineComment(String line) {
    final leading = _leadingWhitespace(line);
    final rest = line.substring(leading.length);
    if (rest.trim().isEmpty) {
      return line;
    }
    if (rest.startsWith('#')) {
      final updated = rest.startsWith('# ') ? rest.substring(2) : rest.substring(1);
      return '$leading$updated';
    }
    return '$leading# $rest';
  }

  void _replaceSelection(String insert, int newOffset) {
    final controller = widget.controller;
    final value = controller.value;
    final newText = value.text.replaceRange(value.selection.start, value.selection.end, insert);
    controller.value = value.copyWith(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset.clamp(0, newText.length)),
    );
  }
}
