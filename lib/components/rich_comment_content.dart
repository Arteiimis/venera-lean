import 'dart:collection';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/utils/app_links.dart';
import 'package:venera/utils/ext.dart';

class _Tag {
  final String name;
  final Map<String, String> attributes;

  const _Tag(this.name, this.attributes);

  TextSpan merge(
    TextSpan s,
    BuildContext context, [
    List<TapGestureRecognizer>? recognizers,
  ]) {
    var style = s.style ?? ts;
    style = switch (name) {
      'b' => style.bold,
      'i' => style.italic,
      'u' => style.underline,
      's' => style.lineThrough,
      'a' => style.withColor(context.colorScheme.primary),
      'strong' => style.bold,
      'span' => () {
        if (attributes.containsKey('style')) {
          var s = attributes['style']!;
          var css = s.split(';');
          for (var c in css) {
            var kv = c.split(':');
            if (kv.length == 2) {
              var key = kv[0].trim();
              var value = kv[1].trim();
              switch (key) {
                case 'color':
                  break;
                case 'font-weight':
                  if (value == 'bold') {
                    style = style.bold;
                  } else if (value == 'lighter') {
                    style = style.light;
                  }
                  break;
                case 'font-style':
                  if (value == 'italic') {
                    style = style.italic;
                  }
                  break;
                case 'text-decoration':
                  if (value == 'underline') {
                    style = style.underline;
                  } else if (value == 'line-through') {
                    style = style.lineThrough;
                  }
                  break;
                case 'font-size':
                  break;
              }
            }
          }
        }
        return style;
      }(),
      _ => style,
    };
    if (style.color != null) {
      style = style.copyWith(decorationColor: style.color);
    }
    var recognizer = s.recognizer;
    if (name == 'a') {
      var link = attributes['href'];
      if (link != null && link.isURL) {
        recognizer = TapGestureRecognizer()
          ..onTap = () {
            handleLink(link);
          };
        recognizers?.add(recognizer as TapGestureRecognizer);
      }
    }
    return TextSpan(text: s.text, style: style, recognizer: recognizer);
  }

  static void handleLink(String link) async {
    if (!link.isURL) return;
    // handleAppLink pushes the target on the root navigator whenever a
    // reader or settings route is above the home navigator. Popping here used
    // to close the comment page that hosted the link; it now pops the page
    // handleAppLink just pushed, before its first frame, which looks like a
    // dead link.
    if (!await handleAppLink(Uri.parse(link))) {
      launchUrlString(link);
    }
  }
}

class _CommentImage {
  final String url;
  final String? link;

  const _CommentImage(this.url, this.link);
}

class _CommentSegment {
  final String text;
  final List<_Tag> tags;
  final bool autoLink;

  const _CommentSegment(this.text, this.tags, {this.autoLink = false});
}

class _ParsedComment {
  final List<_CommentSegment> segments;
  final List<_CommentImage> images;

  const _ParsedComment(this.segments, this.images);
}

class _CommentParseCache {
  // Bounds memory for scrolling lists whose comments keep changing.
  static const _maxEntries = 256;
  static final _entries = <String, _ParsedComment>{};

  static _ParsedComment get(String text) {
    final cached = _entries.remove(text);
    if (cached != null) {
      _entries[text] = cached;
      return cached;
    }
    RichCommentContent.debugParseCount++;
    final parsed = _parse(text);
    _entries[text] = parsed;
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return parsed;
  }

  static int get length => _entries.length;

  static void clear() => _entries.clear();
}

final _validUrlChar = RegExp(r'[a-zA-Z0-9%:/.@\-_?&=#*!+;]');

const _acceptedTags = {'img', 'a', 'b', 'i', 'u', 's', 'br', 'span', 'strong'};

_ParsedComment _parse(String source) {
  var s = Queue<_Tag>();
  final segments = <_CommentSegment>[];
  final images = <_CommentImage>[];

  int i = 0;
  var buffer = StringBuffer();
  var text = source.replaceAll('\r\n', '\n').replaceAll('&amp;', '&');

  void writeBuffer() {
    if (buffer.isEmpty) return;
    segments.add(_CommentSegment(buffer.toString(), List.of(s)));
    buffer.clear();
  }

  bool validUrlCharAt(int index) =>
      _validUrlChar.matchAsPrefix(text, index) != null;

  while (i < text.length) {
    if (text[i] == '<' && i != text.length - 1) {
      if (text[i + 1] != '/') {
        var j = text.indexOf('>', i);
        if (j != -1) {
          var tagContent = text.substring(i + 1, j);
          var splits = tagContent.split(' ');
          splits.removeWhere((element) => element.isEmpty);
          var tagName = splits[0];
          var attributes = <String, String>{};
          for (var k = 1; k < splits.length; k++) {
            var attr = splits[k];
            var attrSplits = attr.split('=');
            if (attrSplits.length == 2) {
              attributes[attrSplits[0]] = attrSplits[1].replaceAll('"', '');
            }
          }
          if (_acceptedTags.contains(tagName)) {
            writeBuffer();
            if (tagName == 'img') {
              var url = attributes['src'];
              String? link;
              for (var tag in s) {
                if (tag.name == 'a') {
                  link = tag.attributes['href'];
                  break;
                }
              }
              if (url != null) {
                images.add(_CommentImage(url, link));
              }
            } else if (tagName == 'br') {
              buffer.write('\n');
            } else {
              s.add(_Tag(tagName, attributes));
            }
            i = j + 1;
            continue;
          }
        }
      } else {
        var j = text.indexOf('>', i);
        if (j != -1) {
          var tagContent = text.substring(i + 2, j);
          var splits = tagContent.split(' ');
          splits.removeWhere((element) => element.isEmpty);
          var tagName = splits[0];
          if (s.isNotEmpty && s.last.name == tagName) {
            writeBuffer();
            s.removeLast();
            i = j + 1;
            continue;
          }
          if (tagName == 'br') {
            i = j + 1;
            buffer.write('\n');
            continue;
          }
        }
      }
    } else if (text.length - i > 8 &&
        text.startsWith('http', i) &&
        !s.any((e) => e.name == 'a')) {
      int j = i;
      for (; j < text.length; j++) {
        if (!validUrlCharAt(j)) {
          break;
        }
      }
      var url = text.substring(i, j);
      if (url.isURL) {
        writeBuffer();
        segments.add(_CommentSegment(url, const [], autoLink: true));
        i = j;
        continue;
      }
    }
    buffer.write(text[i]);
    i++;
  }
  writeBuffer();
  return _ParsedComment(List.unmodifiable(segments), List.unmodifiable(images));
}

class RichCommentContent extends StatefulWidget {
  const RichCommentContent({
    super.key,
    required this.text,
    this.showImages = true,
  });

  final String text;

  final bool showImages;

  @visibleForTesting
  static int debugParseCount = 0;

  @visibleForTesting
  static int debugSpanBuildCount = 0;

  @visibleForTesting
  static int get debugCacheEntries => _CommentParseCache.length;

  @visibleForTesting
  static void debugClearCache() => _CommentParseCache.clear();

  @override
  State<RichCommentContent> createState() => _RichCommentContentState();
}

class _RichCommentContentState extends State<RichCommentContent> {
  TextSpan? _rootSpan;
  List<_CommentImage> _images = const [];
  var _recognizers = <TapGestureRecognizer>[];
  String? _renderedText;
  Color? _renderedPrimary;
  TextStyle? _renderedDefaultStyle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ensureRendered();
  }

  @override
  void dispose() {
    _disposeRecognizers(_recognizers);
    super.dispose();
  }

  static void _disposeRecognizers(List<TapGestureRecognizer> recognizers) {
    for (final recognizer in recognizers) {
      recognizer.dispose();
    }
  }

  void _ensureRendered() {
    final primary = Theme.of(context).colorScheme.primary;
    final defaultStyle = DefaultTextStyle.of(context).style;
    if (_rootSpan != null &&
        _renderedText == widget.text &&
        _renderedPrimary == primary &&
        _renderedDefaultStyle == defaultStyle) {
      return;
    }
    RichCommentContent.debugSpanBuildCount++;
    final parsed = _CommentParseCache.get(widget.text);
    final children = <InlineSpan>[];
    final recognizers = <TapGestureRecognizer>[];
    for (final segment in parsed.segments) {
      if (segment.autoLink) {
        final recognizer = TapGestureRecognizer()
          ..onTap = () {
            _Tag.handleLink(segment.text);
          };
        recognizers.add(recognizer);
        children.add(
          TextSpan(
            text: segment.text,
            style: ts.withColor(primary),
            recognizer: recognizer,
          ),
        );
        continue;
      }
      InlineSpan span = TextSpan(text: segment.text);
      for (final tag in segment.tags) {
        span = tag.merge(span as TextSpan, context, recognizers);
      }
      children.add(span);
    }
    final previous = _recognizers;
    _recognizers = recognizers;
    _rootSpan = TextSpan(style: defaultStyle, children: children);
    _images = parsed.images;
    _renderedText = widget.text;
    _renderedPrimary = primary;
    _renderedDefaultStyle = defaultStyle;
    if (previous.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _disposeRecognizers(previous);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureRendered();
    Widget content = SelectableText.rich(
      _rootSpan!,
      contextMenuBuilder: appTextSelectionContextMenuBuilder,
    );
    if (_images.isNotEmpty && widget.showImages) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          content,
          Wrap(
            runSpacing: 4,
            spacing: 4,
            children: _images.map((e) {
              Widget image = Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                ),
                width: 100,
                height: 100,
                child: Image(
                  width: 100,
                  height: 100,
                  image: CachedImageProvider(
                    e.url,
                    decodeBudget: ImageDecodeBudget.thumbnail,
                  ),
                ),
              );
              if (e.link != null) {
                image = InkWell(
                  onTap: () {
                    _Tag.handleLink(e.link!);
                  },
                  child: image,
                );
              }
              return image;
            }).toList(),
          ),
        ],
      );
    }
    return content;
  }
}
