part of 'components.dart';

class CodeEditor extends StatefulWidget {
  const CodeEditor({super.key, this.initialValue, this.onChanged});

  final String? initialValue;

  final void Function(String value)? onChanged;

  static int debugHighlightRuns = 0;
  static int debugHighlightedLines = 0;
  static int debugLineNumberLayouts = 0;
  static int debugSpanBuilds = 0;

  @override
  State<CodeEditor> createState() => _CodeEditorState();
}

const _codeLineHeight = 14 * 1.5;
const _codeVerticalPadding = 8.0;
const _codeTextStyle = TextStyle(
  height: 1.5,
  fontSize: 14,
  fontFamily: 'Consolas',
  fontFamilyFallback: ['Courier New', 'Roboto Mono', 'monospace'],
);

class _CodeEditorState extends State<CodeEditor> {
  late _CodeTextEditingController _controller;
  late FocusNode _focusNode;
  var horizontalScrollController = ScrollController();
  var verticalScrollController = ScrollController();
  int lineCount = 1;
  Brightness? _brightness;
  int? _lastVisibleStartChunk;
  int? _lastVisibleEndChunk;

  @override
  void initState() {
    super.initState();
    _controller = _CodeTextEditingController(
      text: widget.initialValue,
      visibleLineRange: _visibleLineRange,
    );
    _focusNode = FocusNode()
      ..onKeyEvent = (node, event) {
        if (event.logicalKey == LogicalKeyboardKey.tab) {
          if (event is KeyDownEvent) {
            handleTab();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      };
    lineCount = calculateLineCount(widget.initialValue ?? '');
    verticalScrollController.addListener(_refreshVisibleRange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshVisibleRange());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = context.brightness;
    if (_brightness == brightness) return;
    _brightness = brightness;
    future = _controller.init(brightness).then((_) {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _refreshVisibleRange(),
      );
    });
  }

  @override
  void dispose() {
    verticalScrollController.removeListener(_refreshVisibleRange);
    horizontalScrollController.dispose();
    verticalScrollController.dispose();
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void handleTab() {
    var text = _controller.text;
    var start = _controller.selection.start;
    var end = _controller.selection.end;
    _controller.text = '${text.substring(0, start)}    ${text.substring(end)}';
    _controller.selection = TextSelection.collapsed(offset: start + 4);
    final nextLineCount = calculateLineCount(_controller.text);
    if (lineCount != nextLineCount) {
      setState(() {
        lineCount = nextLineCount;
      });
    }
  }

  int calculateLineCount(String text) {
    return text.split('\n').length;
  }

  ({int start, int end}) _visibleLineRange(int lines) {
    final maxLine = math.max(1, lines);
    final position = verticalScrollController.hasClients
        ? verticalScrollController.position
        : null;
    if (position == null ||
        !position.hasViewportDimension ||
        !position.hasPixels) {
      final end = math.min(maxLine, _CodeHighlightCache.chunkLines * 3);
      return (start: 0, end: math.max(1, end));
    }
    final offset = position.pixels;
    final viewport = position.viewportDimension;
    var start = ((offset - _codeVerticalPadding) / _codeLineHeight).floor();
    if (start < 0) start = 0;
    if (start >= maxLine) start = maxLine - 1;
    var end = ((offset + viewport - _codeVerticalPadding) / _codeLineHeight)
        .ceil();
    if (end <= start) end = start + 1;
    if (end > maxLine) end = maxLine;
    return (start: start, end: end);
  }

  void _refreshVisibleRange() {
    if (!mounted || !verticalScrollController.hasClients) return;
    final range = _visibleLineRange(lineCount);
    final active = _controller.activeChunkRange(range.start, range.end);
    if (active == null) return;
    if (_lastVisibleStartChunk == active.first &&
        _lastVisibleEndChunk == active.last) {
      return;
    }
    _lastVisibleStartChunk = active.first;
    _lastVisibleEndChunk = active.last;
    _controller.refreshViewport();
  }

  Widget buildLineNumbers() {
    return SizedBox(
      width: 36,
      height: lineCount * _codeLineHeight + _codeVerticalPadding * 2,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _LineNumberPainter(
            lineCount: lineCount,
            controller: verticalScrollController,
            textStyle: TextStyle(
              color: context.colorScheme.outline,
              fontSize: 13,
              height: 1.0,
              fontFamily: 'Consolas',
              fontFamilyFallback: ['Courier New', 'monospace'],
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            lineHeight: _codeLineHeight,
            verticalPadding: _codeVerticalPadding,
            width: 36,
          ),
        ),
      ),
    );
  }

  late Future<void> future;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: future,
      builder: (context, value) {
        if (value.connectionState == ConnectionState.waiting) {
          return const SizedBox();
        }
        return GestureDetector(
          onTap: () {
            _controller.selection = TextSelection.collapsed(
              offset: _controller.text.length,
            );
            _focusNode.requestFocus();
          },
          child: Scrollbar(
            thumbVisibility: true,
            controller: verticalScrollController,
            notificationPredicate: (notif) =>
                notif.metrics.axis == Axis.vertical,
            child: Scrollbar(
              thumbVisibility: true,
              controller: horizontalScrollController,
              notificationPredicate: (notif) =>
                  notif.metrics.axis == Axis.horizontal,
              child: SizedBox.expand(
                child: ScrollConfiguration(
                  behavior: _CustomScrollBehavior(),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    controller: horizontalScrollController,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      controller: verticalScrollController,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          buildLineNumbers(),
                          IntrinsicWidth(
                            stepWidth: 100,
                            child: TextField(
                              contextMenuBuilder:
                                  appTextSelectionContextMenuBuilder,
                              controller: _controller,
                              focusNode: _focusNode,
                              maxLines: null,
                              cursorHeight: 1.5 * 14,
                              style: const TextStyle(height: 1.5, fontSize: 14),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.all(8),
                              ).borderless,
                              onChanged: (value) {
                                widget.onChanged?.call(value);
                                final nextLineCount = calculateLineCount(value);
                                if (lineCount != nextLineCount) {
                                  setState(() {
                                    lineCount = nextLineCount;
                                  });
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    _refreshVisibleRange();
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LineNumberPainter extends CustomPainter {
  _LineNumberPainter({
    required this.lineCount,
    required this.controller,
    required this.textStyle,
    required this.textDirection,
    required this.textScaler,
    required this.lineHeight,
    required this.verticalPadding,
    required this.width,
  }) : super(repaint: controller);

  final int lineCount;
  final ScrollController controller;
  final TextStyle textStyle;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final double lineHeight;
  final double verticalPadding;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    if (lineCount <= 0) return;
    double offset = 0;
    double viewport = size.height;
    if (controller.hasClients &&
        controller.position.hasViewportDimension &&
        controller.position.hasPixels) {
      offset = controller.position.pixels;
      viewport = controller.position.viewportDimension;
    }
    var first = ((offset - verticalPadding) / lineHeight).floor();
    if (first < 0) first = 0;
    if (first >= lineCount) first = lineCount - 1;
    var last = ((offset + viewport - verticalPadding) / lineHeight).ceil();
    if (last < first) last = first;
    if (last >= lineCount) last = lineCount - 1;
    for (var line = first; line <= last; line++) {
      final painter = TextPainter(
        text: TextSpan(text: '${line + 1}', style: textStyle),
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      CodeEditor.debugLineNumberLayouts++;
      final x = (width - painter.width) / 2;
      final y =
          verticalPadding +
          line * lineHeight +
          (lineHeight - painter.height) / 2;
      painter.paint(canvas, Offset(x, y));
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _LineNumberPainter oldDelegate) {
    return oldDelegate.lineCount != lineCount ||
        oldDelegate.controller != controller ||
        oldDelegate.textStyle != textStyle ||
        oldDelegate.textDirection != textDirection ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.lineHeight != lineHeight ||
        oldDelegate.verticalPadding != verticalPadding ||
        oldDelegate.width != width;
  }
}

class _CustomScrollBehavior extends MaterialScrollBehavior {
  const _CustomScrollBehavior();
  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

class _CodeChunk {
  _CodeChunk(this.startLine, this.endLine, this.text);

  final int startLine;
  final int endLine;
  final String text;
  TextSpan? span;
}

// syntax_highlight has no range or initial-state API, so a chunk may only
// start after a line where multi-line comments, strings and import/export
// spans are closed; otherwise later chunks lose those scopes.
class _CodeLexState {
  bool _blockComment = false;
  String? _quote;
  bool _importOpen = false;

  bool get clean => !_blockComment && _quote == null && !_importOpen;

  void scanLine(String line) {
    var i = 0;
    while (i < line.length) {
      final char = line[i];
      if (_blockComment) {
        if (char == '*' && i + 1 < line.length && line[i + 1] == '/') {
          _blockComment = false;
          i += 2;
        } else {
          i++;
        }
        continue;
      }
      if (_quote != null) {
        if (char == _quote) _quote = null;
        i++;
        continue;
      }
      if (char == '/' && i + 1 < line.length) {
        final next = line[i + 1];
        if (next == '/') return;
        if (next == '*') {
          _blockComment = true;
          i += 2;
          continue;
        }
      }
      if (char == '"' || char == "'" || char == '`') {
        _quote = char;
        i++;
        continue;
      }
      if (_importOpen) {
        if (char == ';') _importOpen = false;
        i++;
        continue;
      }
      if (_isIdentifierStart(char)) {
        final start = i;
        i++;
        while (i < line.length && _isIdentifierPart(line[i])) {
          i++;
        }
        final word = line.substring(start, i);
        if (word == 'import' || word == 'export') {
          _importOpen = true;
        }
        continue;
      }
      i++;
    }
  }

  static bool _isIdentifierStart(String char) {
    final unit = char.codeUnitAt(0);
    return (unit >= 65 && unit <= 90) ||
        (unit >= 97 && unit <= 122) ||
        unit == 95 ||
        unit == 36;
  }

  static bool _isIdentifierPart(String char) {
    final unit = char.codeUnitAt(0);
    return _isIdentifierStart(char) || (unit >= 48 && unit <= 57);
  }
}

class _CodeHighlightCache {
  static const chunkLines = 40;

  List<_CodeChunk> _chunks = const [];
  int _lineCount = 1;
  String? _text;
  Highlighter? _highlighter;
  TextStyle? _style;
  TextStyle? _wrapperStyle;
  TextSpan? _rootSpan;
  int _cachedStartChunk = -1;
  int _cachedEndChunk = -1;
  int _cachedRevision = -1;
  int _revision = 0;

  void _prepare(String text, Highlighter highlighter, TextStyle style) {
    final textChanged = _text != text;
    final formatChanged = _highlighter != highlighter || _style != style;
    if (!textChanged && !formatChanged) return;
    if (textChanged) {
      final previous = _chunks;
      final lines = text.split('\n');
      _lineCount = lines.length;
      final chunks = <_CodeChunk>[];
      var startLine = 0;
      while (startLine < lines.length) {
        final state = _CodeLexState();
        var endLine = startLine;
        while (endLine < lines.length) {
          state.scanLine(lines[endLine]);
          endLine++;
          if (endLine - startLine >= chunkLines && state.clean) break;
        }
        final chunkText =
            lines.sublist(startLine, endLine).join('\n') +
            (endLine < lines.length ? '\n' : '');
        final chunkIndex = chunks.length;
        final previousChunk = !formatChanged && chunkIndex < previous.length
            ? previous[chunkIndex]
            : null;
        if (previousChunk != null &&
            previousChunk.startLine == startLine &&
            previousChunk.text == chunkText) {
          chunks.add(previousChunk);
        } else {
          chunks.add(_CodeChunk(startLine, endLine, chunkText));
        }
        startLine = endLine;
      }
      _chunks = chunks;
      _text = text;
    }
    if (formatChanged) {
      for (final chunk in _chunks) {
        chunk.span = null;
      }
      _wrapperStyle = null;
    }
    _highlighter = highlighter;
    _style = style;
    _revision++;
  }

  int _chunkIndexForLine(int line) {
    var lo = 0;
    var hi = _chunks.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (line >= _chunks[mid].endLine) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  ({int first, int last})? activeChunkRange(int startLine, int endLine) {
    if (_chunks.isEmpty) return null;
    var first = _chunkIndexForLine(startLine) - 1;
    if (first < 0) first = 0;
    var last = _chunkIndexForLine(endLine - 1) + 1;
    if (last >= _chunks.length) last = _chunks.length - 1;
    if (first > last) first = last;
    return (first: first, last: last);
  }

  TextSpan buildSpan({
    required String text,
    required Highlighter highlighter,
    required TextStyle style,
    required ({int start, int end}) Function(int lineCount) visibleLineRange,
  }) {
    _prepare(text, highlighter, style);
    final range = visibleLineRange(_lineCount);
    final active =
        activeChunkRange(range.start, range.end) ?? (first: 0, last: 0);
    final first = active.first;
    final last = active.last;
    if (_rootSpan != null &&
        _cachedStartChunk == first &&
        _cachedEndChunk == last &&
        _cachedRevision == _revision) {
      return _rootSpan!;
    }
    final wrapperStyle = _wrapperStyle ??= highlighter.highlight('').style;
    final children = <InlineSpan>[];
    for (var i = 0; i < _chunks.length; i++) {
      final chunk = _chunks[i];
      if (i < first - 1 || i > last + 1) {
        chunk.span = null;
      }
      if (i >= first && i <= last) {
        chunk.span ??= _highlightChunk(chunk, highlighter, style);
      }
      children.add(chunk.span ?? TextSpan(text: chunk.text));
    }
    CodeEditor.debugSpanBuilds++;
    _cachedStartChunk = first;
    _cachedEndChunk = last;
    _cachedRevision = _revision;
    _rootSpan = TextSpan(style: style.merge(wrapperStyle), children: children);
    return _rootSpan!;
  }

  TextSpan _highlightChunk(
    _CodeChunk chunk,
    Highlighter highlighter,
    TextStyle style,
  ) {
    CodeEditor.debugHighlightRuns++;
    CodeEditor.debugHighlightedLines += chunk.endLine - chunk.startLine;
    return _mergeCodeTextStyle(highlighter.highlight(chunk.text), style);
  }
}

TextSpan _mergeCodeTextStyle(TextSpan span, TextStyle style) {
  return TextSpan(
    style: style.merge(span.style),
    children: span.children
        ?.whereType<TextSpan>()
        .map((e) => _mergeCodeTextStyle(e, style))
        .toList(),
    text: span.text,
  );
}

class _CodeTextEditingController extends TextEditingController {
  _CodeTextEditingController({super.text, required this.visibleLineRange});

  final ({int start, int end}) Function(int lineCount) visibleLineRange;

  Highlighter? _highlighter;
  Brightness? _brightness;
  final _highlightCache = _CodeHighlightCache();

  static final _themeFutures = <Brightness, Future<HighlighterTheme>>{};
  static final _themes = <Brightness, HighlighterTheme>{};
  static var _languageAdded = false;

  Future<void> init(Brightness brightness) async {
    if (!_languageAdded) {
      Highlighter.addLanguage('js', _jsGrammer);
      _languageAdded = true;
    }
    if (_brightness == brightness && _highlighter != null) return;
    final theme =
        _themes[brightness] ??
        await (_themeFutures[brightness] ??= HighlighterTheme.loadForBrightness(
          brightness,
        ));
    _themes[brightness] = theme;
    _highlighter = Highlighter(language: 'js', theme: theme);
    _brightness = brightness;
  }

  void refreshViewport() {
    notifyListeners();
  }

  ({int first, int last})? activeChunkRange(int startLine, int endLine) {
    return _highlightCache.activeChunkRange(startLine, endLine);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final highlighter = _highlighter;
    if (highlighter == null) {
      return TextSpan(style: style, text: text);
    }
    return _highlightCache.buildSpan(
      text: text,
      highlighter: highlighter,
      style: _codeTextStyle,
      visibleLineRange: visibleLineRange,
    );
  }
}

const _jsGrammer = r'''
{
  "name": "JavaScript",
  "version": "1.0.0",
  "fileTypes": ["js", "mjs", "cjs"],
  "scopeName": "source.js",

  "foldingStartMarker": "\\{\\s*$",
  "foldingStopMarker": "^\\s*\\}",

  "patterns": [
    {
      "name": "meta.preprocessor.script.js",
      "match": "^(#!.*)$"
    },
    {
      "name": "meta.import-export.js",
      "begin": "\\b(import|export)\\b",
      "beginCaptures": {
        "0": {
          "name": "keyword.control.import.js"
        }
      },
      "end": ";",
      "endCaptures": {
        "0": {
          "name": "punctuation.terminator.js"
        }
      },
      "patterns": [
        {
          "include": "#strings"
        },
        {
          "include": "#comments"
        },
        {
          "name": "keyword.control.import.js",
          "match": "\\b(as|from)\\b"
        }
      ]
    },
    {
      "include": "#comments"
    },
    {
      "include": "#keywords"
    },
    {
      "include": "#constants-and-special-vars"
    },
    {
      "include": "#operators"
    },
    {
      "include": "#strings"
    }
  ],

  "repository": {
    "comments": {
      "patterns": [
        {
          "name": "comment.block.js",
          "begin": "/\\*",
          "end": "\\*/"
        },
        {
          "name": "comment.line.double-slash.js",
          "match": "//.*$"
        }
      ]
    },
    "keywords": {
      "patterns": [
        {
          "name": "keyword.control.js",
          "match": "\\b(if|else|for|while|do|switch|case|default|break|continue|return|throw|try|catch|finally)\\b"
        },
        {
          "name": "keyword.operator.js",
          "match": "\\b(instanceof|typeof|new|delete|in|void)\\b"
        },
        {
          "name": "storage.type.js",
          "match": "\\b(var|let|const|function|class|extends)\\b"
        },
        {
          "name": "keyword.declaration.js",
          "match": "\\b(export|import|default)\\b"
        }
      ]
    },
    "constants-and-special-vars": {
      "patterns": [
        {
          "name": "constant.language.js",
          "match": "\\b(true|false|null|undefined|NaN|Infinity)\\b"
        },
        {
          "name": "constant.numeric.js",
          "match": "\\b(0x[0-9A-Fa-f]+|[0-9]+\\.?[0-9]*(e[+-]?[0-9]+)?)\\b"
        }
      ]
    },
    "operators": {
      "patterns": [
        {
          "name": "keyword.operator.assignment.js",
          "match": "(=|\\+=|-=|\\*=|/=|%=|\\|=|&=|\\^=|<<=|>>=|>>>=)"
        },
        {
          "name": "keyword.operator.comparison.js",
          "match": "(==|!=|===|!==|<|<=|>|>=)"
        },
        {
          "name": "keyword.operator.logical.js",
          "match": "(&&|\\|\\||!)"
        },
        {
          "name": "keyword.operator.arithmetic.js",
          "match": "(-|\\+|\\*|/|%)"
        },
        {
          "name": "keyword.operator.bitwise.js",
          "match": "(\\||&|\\^|~|<<|>>|>>>)"
        }
      ]
    },
    "strings": {
      "patterns": [
        {
          "name": "string.quoted.double.js",
          "begin": "\"",
          "end": "\"",
          "patterns": [
            {
              "include": "#string-interpolation"
            }
          ]
        },
        {
          "name": "string.quoted.single.js",
          "begin": "'",
          "end": "'",
          "patterns": [
            {
              "include": "#string-interpolation"
            }
          ]
        },
        {
          "name": "string.template.js",
          "begin": "`",
          "end": "`",
          "patterns": [
            {
              "include": "#string-interpolation"
            }
          ]
        }
      ]
    },
    "string-interpolation": {
      "patterns": [
        {
          "name": "variable.parameter.js",
          "begin": "\\$\\{",
          "end": "\\}"
        }
      ]
    }
  }
}
''';
