import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

class ComicSourceEditorPage extends StatefulWidget {
  const ComicSourceEditorPage(
    this.path,
    this.onExit, {
    super.key,
    this.readFile,
    this.writeFile,
  });

  final String path;

  final void Function() onExit;

  final Future<String> Function()? readFile;

  final Future<void> Function(String content)? writeFile;

  @override
  State<ComicSourceEditorPage> createState() => _ComicSourceEditorPageState();
}

class _ComicSourceEditorPageState extends State<ComicSourceEditorPage> {
  String? _loaded;
  var _current = '';
  Object? _loadError;
  var _closing = false;
  var _writeStarted = false;
  var _exitHandled = false;
  var _allowPop = false;

  Future<String> _defaultRead() => File(widget.path).readAsString();

  Future<void> _defaultWrite(String content) =>
      File(widget.path).writeAsString(content);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final content = await (widget.readFile ?? _defaultRead)();
      if (!mounted) return;
      setState(() {
        _loaded = content;
        _current = content;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
      });
    }
  }

  void _notifyExit() {
    if (_exitHandled) return;
    _exitHandled = true;
    widget.onExit();
  }

  Future<void> _saveAndExit() async {
    if (_closing) return;
    _closing = true;
    if (_loaded != null && !_writeStarted) {
      _writeStarted = true;
      final content = _current;
      try {
        await (widget.writeFile ?? _defaultWrite)(content);
      } catch (error) {
        _writeStarted = false;
        _closing = false;
        if (!mounted) {
          _notifyExit();
          return;
        }
        context.showMessage(message: error.toString());
        return;
      }
    }
    _notifyExit();
    if (!mounted) return;
    setState(() {
      _allowPop = true;
    });
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    if (!_exitHandled && !_writeStarted) {
      _exitHandled = true;
      if (_loaded != null) {
        _writeStarted = true;
        final content = _current;
        unawaited(
          Future<void>.sync(
            () => (widget.writeFile ?? _defaultWrite)(content),
          ).then<void>(
            (_) {
              widget.onExit();
            },
            onError: (Object _, StackTrace _) {
              widget.onExit();
            },
          ),
        );
      } else {
        widget.onExit();
      }
    }
    super.dispose();
  }

  Widget _buildBody(BuildContext context) {
    if (_loadError != null) {
      return Center(child: Text(_loadError.toString()));
    }
    final loaded = _loaded;
    if (loaded == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return CodeEditor(
      initialValue: loaded,
      onChanged: (value) => _current = value,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_saveAndExit());
      },
      child: Scaffold(
        appBar: Appbar(title: Text("Edit".tl)),
        body: Column(
          children: [
            Container(height: 0.6, color: context.colorScheme.outlineVariant),
            Expanded(child: _buildBody(context)),
          ],
        ),
      ),
    );
  }
}
