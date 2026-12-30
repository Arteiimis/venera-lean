part of 'settings_page.dart';

class ReaderSettings extends StatefulWidget {
  const ReaderSettings({
    super.key,
    this.onChanged,
    this.comicId,
    this.comicSource,
  });

  final void Function(String key)? onChanged;
  final String? comicId;
  final String? comicSource;

  @override
  State<ReaderSettings> createState() => _ReaderSettingsState();
}

class _ReaderSettingsState extends State<ReaderSettings> {
  static const _whiteRefreshSettingKey = 'flashWhiteScreenOnPageTurn';

  bool get _hasComic => widget.comicId != null && widget.comicSource != null;

  bool get _comicSpecificEnabled =>
      _hasComic &&
      appdata.settings.isComicSpecificSettingsEnabled(
        widget.comicId,
        widget.comicSource,
      );

  bool get _deviceSpecificEnabled =>
      appdata.settings.isDeviceSpecificSettingsEnabled();

  SettingScope get _scope {
    if (_comicSpecificEnabled) return SettingScope.comic;
    if (_deviceSpecificEnabled) return SettingScope.device;
    return SettingScope.global;
  }

  SettingBinding _scopedBinding(
    String key, {
    bool scoped = true,
    VoidCallback? onChanged,
  }) {
    final scope = scoped ? _scope : SettingScope.global;
    return SettingBinding(
      key: key,
      scope: scope,
      comicId: scope == SettingScope.comic ? widget.comicId : null,
      comicSource: scope == SettingScope.comic ? widget.comicSource : null,
      onChanged: onChanged,
    );
  }

  dynamic _readReaderValue(String key) => _scopedBinding(key).read();

  void _writeReaderValue(String key, dynamic value) {
    _scopedBinding(key).write(value);
  }

  SettingBinding _binding(
    SettingsEntrySpec entry, {
    bool scoped = true,
    VoidCallback? onChanged,
  }) {
    return _scopedBinding(
      entry.settingKey!,
      scoped: scoped,
      onChanged:
          onChanged ??
          (scoped ? () => _handleChanged(entry.settingKey!) : null),
    );
  }

  Listenable _readerListenable(Iterable<String> keys) {
    return appdata.settings.listenKeys({
      ...keys,
      'comicSpecificSettings',
      'deviceSpecificSettings',
    });
  }

  void _notifyReaderKeys() {
    if (widget.onChanged == null) return;
    for (final key in const [
      'readerMode',
      'enableTurnPageByVolumeKey',
      'quickCollectImage',
      ReaderOrientationBehavior.settingKey,
      'showChapterComments',
      'showChapterCommentsAtEnd',
    ]) {
      widget.onChanged!(key);
    }
  }

  void _handleChanged(String key) {
    if (key == 'readerMode') {
      final mode = _readReaderValue('readerMode')?.toString();
      if (mode?.toLowerCase().startsWith('continuous') ?? false) {
        _writeReaderValue('readerScreenPicNumberForLandscape', 1);
        _writeReaderValue('readerScreenPicNumberForPortrait', 1);
        widget.onChanged?.call('readerScreenPicNumberForLandscape');
        widget.onChanged?.call('readerScreenPicNumberForPortrait');
      }
    } else if (key == 'showChapterComments') {
      if (_readReaderValue('showChapterComments') != true) {
        _writeReaderValue('showChapterCommentsAtEnd', false);
        widget.onChanged?.call('showChapterCommentsAtEnd');
      }
    }
    widget.onChanged?.call(key);
  }

  bool _isChapterCommentsAtEndSupported() =>
      _chapterCommentsAtEndVisible(_readReaderValue);

  Future<void> _clearScopeOverrides() async {
    final isComic = _scope == SettingScope.comic && _hasComic;
    final title = isComic
        ? 'Clear specific reader settings for this comic'.tl
        : 'Clear specific reader settings for this device'.tl;
    final confirmed = await confirmSettingAction(
      context: context,
      title: title,
      content: title,
      confirmText: 'Clear',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    if (isComic) {
      appdata.settings.resetComicReaderSettings(
        '${widget.comicId}@${widget.comicSource}',
      );
    } else {
      appdata.settings.resetDeviceReaderSettings();
    }
    await appdata.saveData();
    _notifyReaderKeys();
    if (mounted) setState(() {});
  }

  Widget _withVisibility(
    List<String> keys,
    bool Function() visible,
    Widget child,
  ) {
    return ListenableBuilder(
      listenable: _readerListenable(keys),
      builder: (context, _) =>
          SettingsAnimatedVisibility(visible: visible(), child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final category = SettingsRegistry.categoryById['reading']!;
    final highlight = SettingsNavigationScope.maybeOf(context)?.highlight;
    final scopeLabel = switch (_scope) {
      SettingScope.comic => 'This comic'.tl,
      SettingScope.device => 'This device'.tl,
      SettingScope.global => 'Global'.tl,
    };
    final scopeEnabled = _hasComic
        ? _comicSpecificEnabled
        : _deviceSpecificEnabled;

    Widget switchTile(SettingsEntrySpec entry) => SettingsSwitchTile(
      title: entry.titleKey.tl,
      subtitle: entry.subtitleKey?.tl,
      help: entry.helpKey?.tl,
      binding: _binding(entry),
    );

    Widget selectTile(SettingsEntrySpec entry) => SettingsSelectTile(
      title: entry.titleKey.tl,
      subtitle: entry.subtitleKey?.tl,
      help: entry.helpKey?.tl,
      binding: _binding(entry),
      options: _entryOptions(entry),
    );

    Widget sliderTile(
      SettingsEntrySpec entry, {
      required double min,
      required double max,
      required double interval,
      String Function(double value)? formatter,
    }) => SettingsSliderTile(
      title: entry.titleKey.tl,
      subtitle: entry.subtitleKey?.tl,
      help: entry.helpKey?.tl,
      binding: _binding(entry),
      min: min,
      max: max,
      interval: interval,
      formatter: formatter,
    );

    final builders = <String, SettingsEntryBuilder>{
      'reading.mode': (context, entry) => selectTile(entry),
      'reading.twoPageSpread': (context, entry) => _withVisibility(
        ['readerMode'],
        () => _twoPageSpreadVisible(_readReaderValue),
        switchTile(entry),
      ),
      'reading.screenPicLandscape': (context, entry) => _withVisibility(
        ['readerMode', 'readerTwoPageSpread'],
        () => _screenPicVisible(_readReaderValue),
        sliderTile(entry, min: 1, max: 5, interval: 1),
      ),
      'reading.screenPicPortrait': (context, entry) => _withVisibility(
        ['readerMode', 'readerTwoPageSpread'],
        () => _screenPicVisible(_readReaderValue),
        sliderTile(entry, min: 1, max: 5, interval: 1),
      ),
      'reading.singleFirstPage': (context, entry) => _withVisibility(
        [
          'readerMode',
          'readerTwoPageSpread',
          'readerScreenPicNumberForLandscape',
          'readerScreenPicNumberForPortrait',
        ],
        () => _singleFirstPageVisible(_readReaderValue),
        switchTile(entry),
      ),
      'reading.waterfall': (context, entry) => switchTile(entry),
      'reading.limitWidth': (context, entry) => switchTile(entry),
      'reading.scrollSpeed': (context, entry) => _withVisibility(
        ['readerMode'],
        () => _scrollSpeedVisible(_readReaderValue),
        sliderTile(
          entry,
          min: 0.5,
          max: 3,
          interval: 0.1,
          formatter: (value) => value.toStringAsFixed(1),
        ),
      ),
      'reading.autoTurnInterval': (context, entry) =>
          sliderTile(entry, min: 1, max: 20, interval: 1),
      'reading.tapToTurn': (context, entry) => switchTile(entry),
      'reading.reverseTap': (context, entry) => switchTile(entry),
      'reading.doubleTapZoom': (context, entry) => switchTile(entry),
      'reading.longPressZoom': (context, entry) => switchTile(entry),
      'reading.longPressZoomPosition': (context, entry) => ListenableBuilder(
        listenable: _readerListenable(['enableLongPressToZoom']),
        builder: (context, _) {
          final enabled = _readReaderValue('enableLongPressToZoom') == true;
          return SettingsSelectTile(
            title: entry.titleKey.tl,
            subtitle: entry.subtitleKey?.tl,
            help: entry.helpKey?.tl,
            binding: _binding(entry),
            options: _entryOptions(entry),
            enabled: enabled,
            disabledReason: enabled
                ? null
                : 'Turn on "Long press to zoom" first',
          );
        },
      ),
      'reading.volumeKeys': (context, entry) => switchTile(entry),
      'reading.quickCollect': (context, entry) => selectTile(entry),
      'reading.orientationBehavior': (context, entry) => SettingsSelectTile(
        title: entry.titleKey.tl,
        subtitle: entry.subtitleKey?.tl,
        help: entry.helpKey?.tl,
        binding: _binding(
          entry,
          scoped: false,
          onChanged: () =>
              widget.onChanged?.call(ReaderOrientationBehavior.settingKey),
        ),
        options: _entryOptions(entry),
      ),
      'reading.background': (context, entry) => selectTile(entry),
      'reading.nightMode': (context, entry) => selectTile(entry),
      'reading.nightModeIntensity': (context, entry) => _withVisibility(
        ['readerNightMode'],
        () => _nightModeIntensityVisible(_readReaderValue),
        sliderTile(entry, min: 0, max: 0.8, interval: 0.05),
      ),
      'reading.pageAnimation': (context, entry) => switchTile(entry),
      'reading.whiteFlash': (context, entry) => switchTile(entry),
      'reading.whiteFlashSync': (context, entry) {
        if (_hasComic) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: appdata.settings.listenKeys(['disableSyncFields']),
          builder: (context, _) => SettingsSwitchTile(
            title: entry.titleKey.tl,
            subtitle: entry.subtitleKey?.tl,
            help: entry.helpKey?.tl,
            value: !appdata.isSyncFieldDisabled(_whiteRefreshSettingKey),
            showReset: false,
            onChanged: (value) {
              appdata.setSyncFieldDisabled(_whiteRefreshSettingKey, !value);
              unawaited(appdata.saveData());
            },
          ),
        );
      },
      'reading.pageNumber': (context, entry) => switchTile(entry),
      'reading.clockBattery': (context, entry) => switchTile(entry),
      'reading.statusBar': (context, entry) => switchTile(entry),
      'reading.chapterComments': (context, entry) => switchTile(entry),
      'reading.chapterCommentsAtEnd': (context, entry) => _withVisibility(
        ['showChapterComments', 'readerMode'],
        _isChapterCommentsAtEndSupported,
        switchTile(entry),
      ),
      'reading.hideDuplicateChapters': (context, entry) => switchTile(entry),
      'reading.removeReadLaterOnComplete': (context, entry) =>
          switchTile(entry),
      'reading.reverseChapterOrder': (context, entry) => switchTile(entry),
      'reading.preloadImages': (context, entry) =>
          sliderTile(entry, min: 1, max: 16, interval: 1),
      'reading.customImageProcessing': (context, entry) =>
          SettingsNavigationTile(
            title: entry.titleKey.tl,
            subtitle: entry.subtitleKey?.tl,
            help: entry.helpKey?.tl,
            onTap: () => openSettingsSubpage(
              context,
              'reading.customImageProcessing',
              (_) => const CustomImageProcessingPage(),
            ),
          ),
    };

    return SettingsCategoryView(
      category: category,
      builders: builders,
      leadingSlivers: [
        SettingsScopeBanner(scopeLabel: scopeLabel),
        SettingsSection(
          title: 'Settings scope'.tl,
          icon: Icons.tune,
          highlight: highlight,
          children: [
            SettingsSwitchTile(
              title: _hasComic
                  ? 'Enable comic specific settings'.tl
                  : 'Enable device specific settings'.tl,
              value: scopeEnabled,
              showReset: false,
              onChanged: (value) {
                if (_hasComic) {
                  appdata.settings.setEnabledComicSpecificSettings(
                    widget.comicId!,
                    widget.comicSource!,
                    value,
                  );
                } else {
                  appdata.settings.setEnabledDeviceSpecificSettings(value);
                }
                unawaited(appdata.saveData());
                _notifyReaderKeys();
                setState(() {});
              },
            ),
            if (scopeEnabled)
              SettingsActionTile(
                title: _hasComic
                    ? 'Clear specific reader settings for this comic'.tl
                    : 'Clear specific reader settings for this device'.tl,
                actionLabel: 'Clear',
                destructive: true,
                onAction: _clearScopeOverrides,
              ),
          ],
        ),
      ],
    );
  }
}

class CustomImageProcessingPage extends StatefulWidget {
  const CustomImageProcessingPage({super.key});

  @override
  State<CustomImageProcessingPage> createState() =>
      _CustomImageProcessingPageState();
}

class _CustomImageProcessingPageState extends State<CustomImageProcessingPage>
    with _UnsavedSettingsGuard<CustomImageProcessingPage> {
  var current = '';
  int resetKey = 0;

  @override
  void initState() {
    super.initState();
    current = appdata.settings['customImageProcessing']?.toString() ?? '';
  }

  Future<void> _save() async {
    appdata.settings['customImageProcessing'] = current;
    await appdata.saveData();
    if (!mounted) return;
    setState(() => _dirty = false);
    context.showMessage(message: 'Saved'.tl);
  }

  @override
  Widget build(BuildContext context) {
    return guardUnsavedPage(
      Scaffold(
        appBar: Appbar(
          title: Text('Custom Image Processing'.tl),
          actions: [
            TextButton(
              onPressed: () {
                current = defaultCustomImageProcessing;
                _dirty = true;
                resetKey++;
                setState(() {});
              },
              child: Text('Reset'.tl),
            ),
            TextButton(onPressed: _save, child: Text('Save'.tl)),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.pageGutter,
                context.pageTopPadding,
                context.pageGutter,
                AppLayout.cardGap,
              ),
              child: SettingsGroupCard(
                children: [
                  SettingsSwitchTile(
                    title: 'Enable'.tl,
                    binding: const SettingBinding(
                      key: 'enableCustomImageProcessing',
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                margin: EdgeInsets.fromLTRB(
                  context.pageGutter,
                  0,
                  context.pageGutter,
                  context.pageBottomPadding,
                ),
                decoration: BoxDecoration(
                  color: context.colorScheme.surfaceContainerLow,
                  borderRadius: AppRadius.lgAll,
                  border: Border.all(
                    color: context.colorScheme.outlineVariant,
                    width: AppStroke.hairline,
                  ),
                ),
                child: SizedBox.expand(
                  child: CodeEditor(
                    key: ValueKey(resetKey),
                    initialValue: current,
                    onChanged: (value) {
                      current = value;
                      _dirty = true;
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      onLeave: () => context.pop(),
    );
  }
}
