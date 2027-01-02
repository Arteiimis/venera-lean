part of 'settings_page.dart';

class BackupSettings extends StatelessWidget {
  const BackupSettings({super.key});

  Future<void> _export(BuildContext context) async {
    final controller = showLoadingDialog(
      context,
      allowCancel: false,
      allowBackground: true,
      message: 'Export App Data'.tl,
    );
    File? file;
    try {
      file = await exportAppData(false);
      await saveFile(filename: 'data.venera', file: file);
    } catch (error) {
      controller.fail(error);
      if (context.mounted) {
        context.showMessage(message: error.toString());
      }
    } finally {
      await file?.deleteIgnoreError();
      controller.close();
    }
  }

  Future<void> _import(BuildContext context) async {
    final file = await selectFile(ext: ['venera', 'picadata']);
    if (file == null || !context.mounted) return;
    final confirmed = await confirmSettingAction(
      context: context,
      title: 'Import App Data'.tl,
      content:
          'Import only trusted backups. Saved accounts and login sessions will be restored.'
              .tl,
      confirmText: 'Import',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final controller = showLoadingDialog(
      context,
      allowCancel: false,
      barrierDismissible: false,
      message: 'Import App Data'.tl,
    );
    final cacheFile = File(FilePath.join(App.cachePath, 'import_data_temp'));
    var skippedSources = <String>[];
    try {
      await file.saveTo(cacheFile.path);
      if (file.name.endsWith('picadata')) {
        await importPicaData(cacheFile);
      } else {
        skippedSources = await importAppData(cacheFile);
      }
    } on UpstreamBackupException catch (error) {
      controller.fail(error);
      if (context.mounted) {
        context.showMessage(
          message:
              'This backup was created by another app. Use "Migrate from Venera Prime".'
                  .tl,
        );
      }
    } catch (error, stack) {
      controller.fail(error);
      Log.error('Import data', error, stack);
      if (context.mounted) {
        context.showMessage(message: 'Failed to import data'.tl);
      }
    } finally {
      await cacheFile.deleteIgnoreError();
      controller.close();
      App.forceRebuild();
    }
    if (skippedSources.isNotEmpty) {
      await showAppDialog<void>(
        context: App.rootContext,
        builder: (context) => ContentDialog(
          title: 'Import completed with warnings'.tl,
          content: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SelectableText(
              'Skipped empty source scripts: @files'.tlParams({
                'files': skippedSources.join('\n'),
              }),
              contextMenuBuilder: appTextSelectionContextMenuBuilder,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Close'.tl),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _migrate(BuildContext context) async {
    final file = await selectFile(ext: ['venera']);
    if (file == null || !context.mounted) return;
    final confirmed = await confirmSettingAction(
      context: context,
      title: 'Migrate from Venera Prime'.tl,
      content:
          'One-time import of a Venera Prime backup (settings, accounts, history, favorites). Reading statistics and follow updates stay removed.'
              .tl,
      confirmText: 'Migrate',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    // Migration replaces live databases, so keep its view modal.
    final controller = showLoadingDialog(
      context,
      allowCancel: false,
      barrierDismissible: false,
      message: 'Migrate from Venera Prime'.tl,
    );
    final cacheFile = File(
      FilePath.join(App.cachePath, 'migrate_upstream_temp'),
    );
    try {
      await file.saveTo(cacheFile.path);
      await importAppData(cacheFile, allowUpstream: true);
      if (context.mounted) {
        context.showMessage(message: 'Backup restored'.tl);
      }
    } catch (error, stack) {
      controller.fail(error);
      Log.error('Migrate data', error, stack);
      if (context.mounted) {
        context.showMessage(message: 'Failed to import data'.tl);
      }
    } finally {
      await cacheFile.deleteIgnoreError();
      controller.close();
      App.forceRebuild();
    }
  }

  bool _isConfigured() {
    final configs = appdata.settings['webdav'];
    return configs is List &&
        configs.length == 3 &&
        configs.whereType<String>().length == 3 &&
        configs[0].trim().isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['backup']!;
    final builders = <String, SettingsEntryBuilder>{
      'backup.export': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Export',
        onAction: () => _export(context),
      ),
      'backup.import': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Import',
        onAction: () => _import(context),
      ),
      'backup.migrate': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Migrate',
        onAction: () => _migrate(context),
      ),
      'backup.webdav': (context, entry) => ListenableBuilder(
        listenable: appdata.settings.listenKeys(['webdav']),
        builder: (context, _) => SettingsNavigationTile(
          title: entry.titleKey.tl,
          subtitle: entry.subtitleKey?.tl,
          trailingText: _isConfigured() ? 'Configured'.tl : 'Not configured'.tl,
          onTap: () => openSettingsSubpage(
            context,
            'backup.webdav',
            (_) => const WebdavSettingsPage(),
          ),
        ),
      ),
    };
    return SettingsCategoryView(category: category, builders: builders);
  }
}
