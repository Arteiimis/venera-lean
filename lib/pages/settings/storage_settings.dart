part of 'settings_page.dart';

class StorageSettings extends StatelessWidget {
  const StorageSettings({super.key});

  Future<void> _setLocalPath(BuildContext context) async {
    final confirmed = await confirmSettingAction(
      context: context,
      title: 'Set New Storage Path'.tl,
      content:
          'Choose an empty folder. Finish or cancel queued downloads before moving.'
              .tl,
      confirmText: 'Continue',
    );
    if (!confirmed || !context.mounted) return;
    String? result;
    try {
      if (App.isAndroid) {
        var picker = DirectoryPicker();
        result = (await picker.pickDirectory())?.path;
      } else {
        result = await selectDirectory();
      }
    } catch (error) {
      if (context.mounted) {
        context.showMessage(message: error.toString());
      }
      return;
    }
    if (result == null) return;
    final loadingDialog = showLoadingDialog(
      App.rootContext,
      barrierDismissible: false,
      allowCancel: false,
      message: 'Set New Storage Path'.tl,
    );
    try {
      final res = await ImportComic.withLibraryLock(
        () => LocalManager().setNewPath(result!),
      );
      if (res != null) loadingDialog.fail(res);
      if (!context.mounted) return;
      context.showMessage(message: res ?? 'Path set successfully'.tl);
    } catch (error) {
      loadingDialog.fail(error);
      if (context.mounted) {
        context.showMessage(message: error.toString());
      }
    } finally {
      loadingDialog.close();
    }
  }

  Future<void> _refreshLibrary(BuildContext context) async {
    var cancelled = false;
    final loading = showLoadingDialog(
      context,
      allowBackground: true,
      message: 'Refresh local library'.tl,
      onCancel: () => cancelled = true,
    );
    try {
      final result = await ImportComic.withLibraryLock(
        () => LocalManager().refresh(isCanceled: () => cancelled),
      );
      if (cancelled) return;
      final message = 'Found @found comics, @missing missing'.tlParams({
        'found': result.discovered,
        'missing': result.missing,
      });
      loading.setMessage(message);
      if (context.mounted) context.showMessage(message: message);
    } catch (error) {
      loading.fail(error);
      if (context.mounted) {
        context.showMessage(message: error.toString());
      }
    } finally {
      loading.close();
    }
  }

  Future<void> _clearCache(BuildContext context) async {
    final confirmed = await confirmSettingAction(
      context: context,
      title: 'Clear Cache'.tl,
      content: 'Clear Cache'.tl,
      confirmText: 'Clear',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final loadingDialog = showLoadingDialog(
      App.rootContext,
      barrierDismissible: false,
      allowCancel: false,
      allowBackground: true,
      taskKey: 'cache-clear',
      message: 'Clear Cache'.tl,
    );
    try {
      await CacheManager().clear();
      if (context.mounted) {
        context.showMessage(message: 'Cache cleared'.tl);
      }
    } catch (error) {
      loadingDialog.fail(error);
    } finally {
      loadingDialog.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['storage']!;
    final builders = <String, SettingsEntryBuilder>{
      'storage.localPath': (context, entry) => ListenableBuilder(
        listenable: LocalManager(),
        builder: (context, _) {
          final path = LocalManager().isInitialized ? LocalManager().path : '';
          return SettingsInfoTile(
            title: entry.titleKey.tl,
            subtitle: Text(path, softWrap: false),
            trailing: IconButton(
              tooltip: 'Copy'.tl,
              iconSize: 20,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 40, height: 40),
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: path));
                context.showMessage(message: 'Path copied to clipboard'.tl);
              },
            ),
          );
        },
      ),
      'storage.setLocalPath': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Set',
        onAction: () => _setLocalPath(context),
      ),
      'storage.refreshLibrary': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Refresh',
        onAction: () => _refreshLibrary(context),
      ),
      'storage.cacheSize': (context, entry) => ValueListenableBuilder<int>(
        valueListenable: CacheManager().sizeListenable,
        builder: (context, size, _) => SettingsInfoTile(
          title: entry.titleKey.tl,
          subtitle: Text(bytesToReadableString(size)),
        ),
      ),
      'storage.cacheRetention': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        help: entry.helpKey?.tl,
        binding: _entryBinding(entry),
        options: const [
          SettingOption(1, '1 day'),
          SettingOption(3, '3 days'),
          SettingOption(7, '7 days'),
          SettingOption(30, '30 days'),
          SettingOption(0, 'Never'),
        ],
      ),
      'storage.cacheLimit': (context, entry) => SettingsNumberTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(
          entry,
          onChanged: () {
            CacheManager().setLimitSize(appdata.settings['cacheSize'] as int);
          },
        ),
        presets: const [256, 512, 1024, 2048, 4096, 8192, 16384],
        min: 0,
        max: 65536,
        format: (mb) => '$mb MB',
        dialogTitle: 'Set Cache Limit',
        hintText: 'Size in MB',
      ),
      'storage.archiveLimit': (context, entry) => SettingsNumberTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        help: entry.helpKey?.tl,
        binding: _entryBinding(entry),
        presets: const [256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536],
        min: ArchiveLimits.minExpandedLimitMB,
        max: ArchiveLimits.maxExpandedLimitMB,
        format: (mb) => mb % 1024 == 0 ? '${mb ~/ 1024} GB' : '$mb MB',
        dialogTitle: 'Set extraction size limit',
        hintText: 'Size in MB',
      ),
      'storage.clearCache': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        footer: const TaskStatusText(taskKey: 'cache-cleanup'),
        actionLabel: 'Clear',
        destructive: true,
        onAction: () => _clearCache(context),
      ),
      'storage.downloadThreads': (context, entry) => SettingsSliderTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
        min: 1,
        max: 16,
        interval: 1,
      ),
      'storage.jxlCompress': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
      ),
    };
    return SettingsCategoryView(category: category, builders: builders);
  }
}
