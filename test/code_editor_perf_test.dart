import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrap(String text) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 600,
          child: CodeEditor(initialValue: text),
        ),
      ),
    );
  }

  String source(int lines) {
    return List.generate(lines, (i) => 'const line$i = $i;').join('\n');
  }

  testWidgets('1000-line editor highlights only visible chunks and lazily '
      'lays out line numbers', (tester) async {
    final text = source(1000);
    CodeEditor.debugHighlightRuns = 0;
    CodeEditor.debugHighlightedLines = 0;
    CodeEditor.debugLineNumberLayouts = 0;
    CodeEditor.debugSpanBuilds = 0;

    await tester.pumpWidget(wrap(text));
    await tester.pumpAndSettle();

    expect(CodeEditor.debugHighlightRuns, greaterThan(0));
    expect(CodeEditor.debugHighlightRuns, lessThan(10));
    expect(CodeEditor.debugHighlightedLines, lessThan(400));
    expect(CodeEditor.debugLineNumberLayouts, greaterThan(0));
    expect(CodeEditor.debugLineNumberLayouts, lessThan(80));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == '999',
      ),
      findsNothing,
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    final controller = field.controller!;
    final context = tester.element(find.byType(TextField));
    final spanBuilds = CodeEditor.debugSpanBuilds;
    final first = controller.buildTextSpan(
      context: context,
      style: const TextStyle(),
      withComposing: false,
    );
    final second = controller.buildTextSpan(
      context: context,
      style: const TextStyle(),
      withComposing: false,
    );
    expect(identical(first, second), isTrue);
    expect(CodeEditor.debugSpanBuilds, spanBuilds);
    expect(first.toPlainText(), text);
    final colors = <Color>{};
    first.visitChildren((child) {
      if (child is TextSpan && child.style?.color != null) {
        colors.add(child.style!.color!);
      }
      return true;
    });
    expect(colors.length, greaterThan(1));

    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    final highlightRuns = CodeEditor.debugHighlightRuns;
    final highlightedLines = CodeEditor.debugHighlightedLines;
    final lineNumberLayouts = CodeEditor.debugLineNumberLayouts;

    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: 'x$text',
        selection: const TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pump();
    expect(CodeEditor.debugHighlightRuns - highlightRuns, 1);
    expect(
      CodeEditor.debugHighlightedLines - highlightedLines,
      lessThanOrEqualTo(40),
    );
    expect(
      CodeEditor.debugLineNumberLayouts - lineNumberLayouts,
      lessThanOrEqualTo(10),
    );

    final runsAfterFirstKey = CodeEditor.debugHighlightRuns;
    final linesAfterFirstKey = CodeEditor.debugHighlightedLines;
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: 'xy$text',
        selection: const TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    expect(CodeEditor.debugHighlightRuns - runsAfterFirstKey, 1);
    expect(
      CodeEditor.debugHighlightedLines - linesAfterFirstKey,
      lessThanOrEqualTo(40),
    );

    final runsBeforeNewline = CodeEditor.debugHighlightRuns;
    final linesBeforeNewline = CodeEditor.debugHighlightedLines;
    final layoutsBeforeNewline = CodeEditor.debugLineNumberLayouts;
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: 'xy${text.replaceFirst('\n', '\n\n')}',
        selection: const TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    expect(
      CodeEditor.debugHighlightRuns - runsBeforeNewline,
      lessThanOrEqualTo(4),
    );
    expect(
      CodeEditor.debugHighlightedLines - linesBeforeNewline,
      lessThanOrEqualTo(160),
    );
    expect(
      CodeEditor.debugLineNumberLayouts - layoutsBeforeNewline,
      lessThanOrEqualTo(80),
    );
  });
}
