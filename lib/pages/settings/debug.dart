part of 'settings_page.dart';

class AdvancedSettings extends StatelessWidget {
  const AdvancedSettings({super.key});

  Future<void> _restoreDefaults(BuildContext context) async {
    final confirmed = await confirmSettingAction(
      context: context,
      title: 'Restore default settings'.tl,
      content:
          'All app preferences will be reset to defaults on this device. Accounts, sources, favorites, history, block lists, page lists and per-comic overrides are kept.'
              .tl,
      confirmText: 'Restore',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    appdata.settings.resetKeys(SettingsRegistry.resettableSettingKeys);
    appdata.settings.resetDeviceReaderSettings();
    await appdata.saveData();
    JsEngine().resetDio();
    App.forceRebuildTree();
    if (context.mounted) {
      context.showMessage(message: 'Settings restored'.tl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['advanced']!;
    final builders = <String, SettingsEntryBuilder>{
      'advanced.reloadConfigs': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Reload',
        onAction: () => ComicSourceManager().reload(),
      ),
      'advanced.logs': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        onTap: () => openSettingsSubpage(
          context,
          'advanced.logs',
          (_) => const LogsPage(),
        ),
      ),
      'advanced.jsEvaluator': (context, entry) => SettingsNavigationTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        onTap: () => openSettingsSubpage(
          context,
          'advanced.jsEvaluator',
          (_) => const JsEvaluatorPage(),
        ),
      ),
      'advanced.restoreDefaults': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Restore',
        destructive: true,
        onAction: () => _restoreDefaults(context),
      ),
    };
    return SettingsCategoryView(category: category, builders: builders);
  }
}

class JsEvaluatorPage extends StatefulWidget {
  const JsEvaluatorPage({super.key});

  @override
  State<JsEvaluatorPage> createState() => _JsEvaluatorPageState();
}

class _JsEvaluatorPageState extends State<JsEvaluatorPage> {
  final controller = TextEditingController();

  var result = '';

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _run() {
    try {
      var res = JsEngine().runCode(controller.text, '<debug>');
      setState(() {
        result = res.toString();
      });
    } catch (e) {
      setState(() {
        result = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text('JS Evaluator'.tl)),
      body: SmoothScrollProvider(
        builder: (context, scrollController, physics) => SingleChildScrollView(
          controller: scrollController,
          physics: physics,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 200,
                margin: EdgeInsets.fromLTRB(
                  context.pageGutter,
                  context.pageTopPadding,
                  context.pageGutter,
                  8,
                ),
                child: TextField(
                  contextMenuBuilder: appTextSelectionContextMenuBuilder,
                  controller: controller,
                  maxLines: null,
                  expands: true,
                  textAlign: TextAlign.start,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.all(8),
                  ),
                ),
              ),
              TextButton(
                onPressed: _run,
                child: Text('Run'.tl),
              ).toAlign(Alignment.centerRight).paddingRight(context.pageGutter),
              Text(
                'Result'.tl,
                style: ts.s16.copyWith(fontWeight: FontWeight.w600),
              ).toAlign(Alignment.centerLeft).paddingLeft(context.pageGutter),
              Container(
                height: 200,
                margin: EdgeInsets.fromLTRB(
                  context.pageGutter,
                  8,
                  context.pageGutter,
                  context.pageBottomPadding,
                ),
                decoration: BoxDecoration(
                  color: context.colorScheme.surfaceContainerLow,
                  border: Border.all(
                    color: context.colorScheme.outlineVariant,
                    width: AppStroke.hairline,
                  ),
                  borderRadius: AppRadius.lgAll,
                ),
                child: SmoothScrollProvider(
                  builder: (context, controller, physics) =>
                      SingleChildScrollView(
                        controller: controller,
                        physics: physics,
                        child: SelectableText(
                          result,
                          contextMenuBuilder:
                              appTextSelectionContextMenuBuilder,
                        ).paddingAll(4),
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
