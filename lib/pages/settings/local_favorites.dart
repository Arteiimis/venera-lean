part of 'settings_page.dart';

class FavoritesSettings extends StatelessWidget {
  const FavoritesSettings({super.key});

  Future<void> _deleteInvalid(BuildContext context) async {
    final confirmed = await confirmSettingAction(
      context: context,
      title: 'Delete all unavailable local favorite items'.tl,
      content: 'Delete all unavailable local favorite items'.tl,
      confirmText: 'Delete',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final controller = showLoadingDialog(
      context,
      allowCancel: false,
      allowBackground: true,
      message: 'Delete all unavailable local favorite items'.tl,
    );
    try {
      final count = await LocalFavoritesManager().removeInvalid();
      final message = 'Deleted @a favorite items'.tlParams({'a': count});
      controller.setMessage(message);
      if (context.mounted) context.showMessage(message: message);
    } catch (error) {
      controller.fail(error);
      if (context.mounted) {
        context.showMessage(message: error.toString());
      }
    } finally {
      controller.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['favorites']!;
    final builders = <String, SettingsEntryBuilder>{
      'favorites.localFirst': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
      ),
      'favorites.autoClosePanel': (context, entry) => SettingsSwitchTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
      ),
      'favorites.newFavoriteAddTo': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'favorites.moveAfterRead': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'favorites.quickFavorite': (context, entry) {
        final folders = LocalFavoritesManager().folderNames;
        return SettingsSelectTile(
          title: entry.titleKey.tl,
          subtitle: entry.subtitleKey?.tl,
          help: entry.helpKey?.tl,
          binding: _entryBinding(entry),
          options: [for (final name in folders) SettingOption(name, name)],
          enabled: folders.isNotEmpty,
          disabledReason: folders.isEmpty ? 'No favorite folders' : null,
        );
      },
      'favorites.onClick': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        binding: _entryBinding(entry),
        options: _entryOptions(entry),
      ),
      'favorites.deleteInvalid': (context, entry) => SettingsActionTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        actionLabel: 'Delete',
        destructive: true,
        onAction: () => _deleteInvalid(context),
      ),
    };
    return SettingsCategoryView(category: category, builders: builders);
  }
}
