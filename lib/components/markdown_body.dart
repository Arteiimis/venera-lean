part of "components.dart";

/// Renders GitHub-flavored markdown with the app theme.
///
/// Release notes are the only markdown the app ships, so the renderer covers
/// the subset GitHub renders for them (headings, lists, emphasis, inline code,
/// links, quotes, fences) instead of pulling a full markdown UI package.
///
/// Parsing is cached per [data]; only the widget tree is rebuilt, so a parent
/// setState (such as a busy dialog button) stays cheap.
class MarkdownBody extends StatefulWidget {
  const MarkdownBody(this.data, {super.key});

  final String data;

  @override
  State<MarkdownBody> createState() => _MarkdownBodyState();
}

class _MarkdownBodyState extends State<MarkdownBody> {
  late dom.DocumentFragment _document = _parse(widget.data);

  final _recognizers = <TapGestureRecognizer>[];

  static dom.DocumentFragment _parse(String source) => html.parseFragment(
    md.markdownToHtml(source, extensionSet: md.ExtensionSet.gitHubFlavored),
  );

  @override
  void didUpdateWidget(covariant MarkdownBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _document = _parse(widget.data);
    }
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The spans built below replace the previous frame's spans, so their
    // recognizers can be disposed once that frame is gone; disposing them here
    // would cancel a tap that is still being dispatched.
    final stale = List.of(_recognizers);
    _recognizers.clear();
    if (stale.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final recognizer in stale) {
          recognizer.dispose();
        }
      });
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _MarkdownRenderer(
        context,
        _recognizers,
      ).blocks(_document.nodes),
    );
  }
}

class _MarkdownRenderer {
  _MarkdownRenderer(this.context, this.recognizers);

  final BuildContext context;

  final List<TapGestureRecognizer> recognizers;

  static const _monoFont = 'monospace';

  ColorScheme get colors => context.colorScheme;

  TextStyle get _base =>
      DefaultTextStyle.of(context).style.copyWith(height: 1.5);

  TextStyle get _muted => _base.copyWith(color: colors.textSecondary);

  TextStyle _heading(TextStyle style) =>
      style.copyWith(fontWeight: FontWeight.w600, height: 1.3);

  List<Widget> blocks(Iterable<dom.Node> nodes) {
    final widgets = <Widget>[];

    void add(Widget widget, [double gap = 10]) {
      if (widgets.isNotEmpty) {
        widgets.add(SizedBox(height: gap));
      }
      widgets.add(widget);
    }

    for (final node in nodes) {
      if (node is dom.Text) {
        final text = node.text.trim();
        if (text.isNotEmpty) add(Text(text, style: _base));
        continue;
      }
      if (node is! dom.Element) continue;
      switch (node.localName) {
        case 'h1':
          add(
            _text(_inline(node.nodes, _heading(_base.copyWith(fontSize: 20)))),
            14,
          );
        case 'h2':
          add(
            _text(_inline(node.nodes, _heading(_base.copyWith(fontSize: 17)))),
            14,
          );
        case 'h3':
          add(
            _text(_inline(node.nodes, _heading(_base.copyWith(fontSize: 15)))),
          );
        case 'h4' || 'h5' || 'h6' || 'summary':
          add(_text(_inline(node.nodes, _heading(_base))));
        case 'p':
          final spans = _trim(_inline(node.nodes, _base));
          if (spans.isNotEmpty) add(_text(spans));
        case 'ul':
          final items = _list(node, ordered: false, depth: 0);
          if (items.isNotEmpty) add(_column(items));
        case 'ol':
          final items = _list(node, ordered: true, depth: 0);
          if (items.isNotEmpty) add(_column(items));
        case 'pre':
          add(_fence(node));
        case 'blockquote':
          final children = blocks(node.nodes);
          if (children.isNotEmpty) add(_quote(children));
        case 'hr':
          add(Divider(height: 1, color: colors.outlineVariant), 14);
        case 'table':
          add(_table(node));
        case 'details' || 'div' || 'section' || 'article':
          final children = blocks(node.nodes);
          if (children.isNotEmpty) add(_column(children));
        default:
          final spans = _trim(_inline([node], _base));
          if (spans.isNotEmpty) add(_text(spans));
      }
    }
    return widgets;
  }

  Widget _text(List<InlineSpan> spans) =>
      Text.rich(TextSpan(children: spans, style: _base));

  Widget _column(List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  );

  List<Widget> _list(
    dom.Element list, {
    required bool ordered,
    required int depth,
  }) {
    final items = <Widget>[];
    var index = 0;
    for (final item in list.children.where((e) => e.localName == 'li')) {
      index++;
      final spans = <InlineSpan>[];
      final nested = <Widget>[];
      for (final child in item.nodes) {
        if (child is dom.Element &&
            (child.localName == 'ul' || child.localName == 'ol')) {
          nested.addAll(
            _list(child, ordered: child.localName == 'ol', depth: depth + 1),
          );
          continue;
        }
        spans.addAll(
          child is dom.Element && child.localName == 'p'
              ? _inline(child.nodes, _base)
              : _inline([child], _base),
        );
      }
      final text = _trim(spans);
      items.add(
        Padding(
          padding: EdgeInsets.only(left: depth * 12, top: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Trailing-aligned so bullet and ordinal sit the same short gap
              // from their text; a two digit marker spills into that gap
              // instead of being clipped by the box.
              SizedBox(
                width: 18,
                child: Text(
                  ordered ? '$index.' : '•',
                  style: _muted,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(child: _text(text)),
            ],
          ),
        ),
      );
      items.addAll(nested);
    }
    return items;
  }

  Widget _fence(dom.Element pre) {
    final code = pre.querySelector('code') ?? pre;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Text(
          code.text.trimRight(),
          style: _base.copyWith(
            fontFamily: _monoFont,
            fontSize: 12,
            height: 1.35,
          ),
        ),
      ),
    );
  }

  Widget _quote(List<Widget> children) => Container(
    padding: const EdgeInsets.only(left: 10),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: colors.outlineVariant, width: 3)),
    ),
    child: _column(children),
  );

  Widget _table(dom.Element table) {
    final rows = <String>[];
    for (final row in table.querySelectorAll('tr')) {
      final cells = row.children
          .map((cell) => cell.text.trim())
          .where((text) => text.isNotEmpty);
      if (cells.isNotEmpty) rows.add(cells.join('   '));
    }
    return Text(rows.join('\n'), style: _muted);
  }

  List<InlineSpan> _inline(Iterable<dom.Node> nodes, TextStyle style) {
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      if (node is dom.Text) {
        if (node.text.isNotEmpty) {
          spans.add(TextSpan(text: node.text, style: style));
        }
        continue;
      }
      if (node is! dom.Element) continue;
      switch (node.localName) {
        case 'br':
          spans.add(const TextSpan(text: '\n'));
        case 'strong' || 'b':
          spans.addAll(
            _inline(node.nodes, style.copyWith(fontWeight: FontWeight.w600)),
          );
        case 'em' || 'i':
          spans.addAll(
            _inline(node.nodes, style.copyWith(fontStyle: FontStyle.italic)),
          );
        case 'del' || 's' || 'strike':
          spans.addAll(
            _inline(
              node.nodes,
              style.copyWith(
                decoration: TextDecoration.lineThrough,
                decorationColor: style.color,
              ),
            ),
          );
        case 'code':
          spans.add(
            TextSpan(
              text: node.text,
              style: style.copyWith(
                fontFamily: _monoFont,
                fontSize: (style.fontSize ?? 14) - 1,
                backgroundColor: colors.surfaceContainerHigh,
              ),
            ),
          );
        case 'a':
          final href = node.attributes['href'] ?? '';
          final linkStyle = style.copyWith(
            color: colors.primary,
            decoration: TextDecoration.underline,
            decorationColor: colors.primary,
          );
          final children = _inline(node.nodes, linkStyle);
          if (href.isEmpty) {
            spans.addAll(children);
          } else {
            final recognizer = TapGestureRecognizer()
              ..onTap = () => unawaited(_openLink(href));
            recognizers.add(recognizer);
            spans.add(TextSpan(children: children, recognizer: recognizer));
          }
        case 'img':
          // Release screenshots are not fetched inside dialog text; the alt
          // text still tells the reader an image was there.
          final alt = (node.attributes['alt'] ?? '').trim();
          if (alt.isNotEmpty) {
            spans.add(TextSpan(text: alt, style: _muted));
          }
        default:
          spans.addAll(_inline(node.nodes, style));
      }
    }
    return spans;
  }

  /// Strips the newlines the HTML renderer puts between block elements so list
  /// rows and paragraphs do not start or end with stray blank lines.
  List<InlineSpan> _trim(List<InlineSpan> spans) {
    final result = <InlineSpan>[];
    for (final span in spans) {
      if (span is! TextSpan) {
        result.add(span);
        continue;
      }
      final children = span.children;
      if (children != null) {
        final inner = _trim(children);
        if (inner.isEmpty) continue;
        result.add(
          TextSpan(
            text: span.text,
            style: span.style,
            recognizer: span.recognizer,
            children: inner,
          ),
        );
        continue;
      }
      if ((span.text ?? '').isEmpty) continue;
      result.add(span);
    }
    _trimStart(result);
    _trimEnd(result);
    return result;
  }

  void _trimStart(List<InlineSpan> spans) {
    while (spans.isNotEmpty) {
      final span = spans.first;
      if (span is! TextSpan || span.children != null) return;
      final text = span.text ?? '';
      if (text.trim().isEmpty) {
        spans.removeAt(0);
        continue;
      }
      final trimmed = text.replaceFirst(RegExp(r'^\s+'), '');
      if (trimmed != text) {
        spans[0] = TextSpan(text: trimmed, style: span.style);
      }
      return;
    }
  }

  void _trimEnd(List<InlineSpan> spans) {
    while (spans.isNotEmpty) {
      final span = spans.last;
      if (span is! TextSpan || span.children != null) return;
      final text = span.text ?? '';
      if (text.trim().isEmpty) {
        spans.removeLast();
        continue;
      }
      final trimmed = text.replaceFirst(RegExp(r'\s+$'), '');
      if (trimmed != text) {
        spans[spans.length - 1] = TextSpan(text: trimmed, style: span.style);
      }
      return;
    }
  }

  Future<void> _openLink(String href) async {
    final uri = Uri.tryParse(href);
    if (uri == null || !href.isURL) return;
    try {
      if (await handleAppLink(uri)) return;
    } catch (error, stack) {
      Log.error('Markdown link', error, stack);
    }
    await launchUrlString(href);
  }
}
