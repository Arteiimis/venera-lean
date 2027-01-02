part of 'settings_page.dart';

class MultiPagesFilterPage extends StatelessWidget {
  const MultiPagesFilterPage({
    super.key,
    required this.titleKey,
    required this.settingsIndex,
    required this.pages,
  });

  final String titleKey;
  final String settingsIndex;
  final Map<String, String> pages;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text(titleKey.tl)),
      body: MultiPagesFilterBody(settingsIndex: settingsIndex, pages: pages),
    );
  }
}

Widget multiPagesFilterPopup({
  required String titleKey,
  required String settingsIndex,
  required Map<String, String> pages,
}) {
  return PopUpWidgetScaffold(
    title: titleKey.tl,
    body: MultiPagesFilterBody(settingsIndex: settingsIndex, pages: pages),
  );
}

class MultiPagesFilterBody extends StatefulWidget {
  const MultiPagesFilterBody({
    super.key,
    required this.settingsIndex,
    required this.pages,
  });

  final String settingsIndex;
  final Map<String, String> pages;

  @override
  State<MultiPagesFilterBody> createState() => _MultiPagesFilterBodyState();
}

class _MultiPagesFilterBodyState extends State<MultiPagesFilterBody> {
  late List<String> keys;
  final _scrollController = ScrollController();
  var reorderWidgetKey = UniqueKey();

  @override
  void initState() {
    final stored = appdata.settings[widget.settingsIndex];
    keys = [
      if (stored is List)
        for (final value in stored)
          if (value is String && value.isNotEmpty) value,
    ];
    super.initState();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _persist() {
    appdata.settings[widget.settingsIndex] = List<String>.from(keys);
    unawaited(appdata.saveData());
  }

  @override
  Widget build(BuildContext context) {
    final tiles = [for (final key in keys) buildItem(context, key)];
    return Column(
      children: [
        Expanded(
          child: ReorderableBuilder<String>(
            key: reorderWidgetKey,
            scrollController: _scrollController,
            longPressDelay: App.isDesktop
                ? const Duration(milliseconds: 100)
                : const Duration(milliseconds: 500),
            dragChildBoxDecoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: AppRadius.lgAll,
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
                width: AppStroke.hairline,
              ),
              boxShadow: [
                BoxShadow(
                  color: Theme.of(
                    context,
                  ).colorScheme.shadow.withValues(alpha: 0.16),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            onReorder: (reorderFunc) {
              setState(() {
                keys = List<String>.from(reorderFunc(keys));
              });
              _persist();
            },
            children: tiles,
            builder: (children) {
              return SmoothScrollProvider(
                controller: _scrollController,
                builder: (context, controller, physics) {
                  final textScale =
                      MediaQuery.textScalerOf(context).scale(14) / 14;
                  final rowExtent =
                      56.0 + 32.0 * (textScale - 1).clamp(0.0, 3.0);
                  return GridView(
                    controller: controller,
                    physics: physics,
                    padding: EdgeInsets.fromLTRB(
                      context.pageGutter,
                      context.pageTopPadding,
                      context.pageGutter,
                      8,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 1,
                      mainAxisExtent: rowExtent,
                    ),
                    children: children,
                  );
                },
              );
            },
          ),
        ),
        if (keys.length < widget.pages.length)
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.pageGutter,
              8,
              context.pageGutter,
              context.pageBottomPadding,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: showAddDialog,
                icon: const Icon(Icons.add),
                label: Text('Add'.tl),
              ),
            ),
          ),
      ],
    );
  }

  Widget buildItem(BuildContext context, String key) {
    Widget removeButton = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: IconButton(
        tooltip: 'Delete'.tl,
        onPressed: () {
          setState(() => keys.remove(key));
          _persist();
        },
        icon: const Icon(Icons.delete_outline),
      ),
    );

    return ListTile(
      title: Text(
        widget.pages[key] ?? "(Invalid) $key",
        style: AppText.labelSm.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
      key: Key(key),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          removeButton,
          Icon(
            Icons.drag_handle,
            color: Theme.of(context).colorScheme.textTertiary,
          ),
        ],
      ),
    );
  }

  void showAddDialog() {
    final canAdd = <String, String>{};
    widget.pages.forEach((key, value) {
      if (!keys.contains(key)) {
        canAdd[key] = value;
      }
    });
    var selected = <String>[];
    showAppDialog<void>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: 'Add'.tl,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: canAdd.entries
                    .map(
                      (e) => CheckboxListTile(
                        value: selected.contains(e.key),
                        title: Text(e.value),
                        key: Key(e.key),
                        onChanged: (value) {
                          setState(() {
                            if (value!) {
                              selected.add(e.key);
                            } else {
                              selected.remove(e.key);
                            }
                          });
                        },
                      ),
                    )
                    .toList(),
              ),
              actions: [
                if (selected.length < canAdd.length)
                  TextButton(
                    child: Text('Select All'.tl),
                    onPressed: () {
                      setState(() {
                        selected = canAdd.keys.toList();
                      });
                    },
                  )
                else
                  TextButton(
                    child: Text('Deselect All'.tl),
                    onPressed: () {
                      setState(() {
                        selected.clear();
                      });
                    },
                  ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: selected.isNotEmpty
                      ? () {
                          this.setState(() {
                            keys.addAll(selected);
                          });
                          _persist();
                          Navigator.pop(context);
                        }
                      : null,
                  child: Text('Add'.tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class BlockingWordsPage extends StatefulWidget {
  const BlockingWordsPage({
    super.key,
    required this.titleKey,
    required this.settingsKey,
  });

  final String titleKey;
  final String settingsKey;

  @override
  State<BlockingWordsPage> createState() => _BlockingWordsPageState();
}

class _BlockingWordsPageState extends State<BlockingWordsPage> {
  List<String> get _words {
    final value = appdata.settings[widget.settingsKey];
    return value is List ? value.whereType<String>().toList() : <String>[];
  }

  void _save() {
    unawaited(appdata.saveData());
  }

  @override
  Widget build(BuildContext context) {
    final words = _words;
    return Scaffold(
      appBar: Appbar(
        title: Text(widget.titleKey.tl),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text('Add'.tl),
            onPressed: add,
          ),
        ],
      ),
      body: SmoothScrollProvider(
        builder: (context, controller, physics) => ListView.builder(
          controller: controller,
          physics: physics,
          padding: EdgeInsets.fromLTRB(
            context.pageGutter,
            context.pageTopPadding,
            context.pageGutter,
            context.pageBottomPadding,
          ),
          itemCount: words.length,
          itemBuilder: (context, index) {
            return ListTile(
              title: Text(
                words[index],
                style: AppText.labelSm.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              trailing: IconButton(
                tooltip: 'Delete'.tl,
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  words.removeAt(index);
                  appdata.settings[widget.settingsKey] = words;
                  _save();
                  setState(() {});
                },
              ),
            );
          },
        ),
      ),
    );
  }

  void add() {
    showAppDialog<void>(
      context: App.rootContext,
      builder: (context) {
        final controller = TextEditingController();
        String? error;
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: 'Add keyword'.tl,
              content: TextField(
                contextMenuBuilder: appTextSelectionContextMenuBuilder,
                controller: controller,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  label: Text('Keyword'.tl),
                  errorText: error,
                ),
                onChanged: (s) {
                  if (error != null) {
                    setState(() {
                      error = null;
                    });
                  }
                },
              ).paddingHorizontal(12),
              actions: [
                Button.filled(
                  onPressed: () {
                    final words = _words;
                    if (words.contains(controller.text)) {
                      setState(() {
                        error = 'Keyword already exists'.tl;
                      });
                      return;
                    }
                    words.add(controller.text);
                    appdata.settings[widget.settingsKey] = words;
                    _save();
                    this.setState(() {});
                    context.pop();
                  },
                  child: Text('Add'.tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
