import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/translations.dart';

enum SettingScope { global, device, comic }

class SettingBinding {
  const SettingBinding({
    required this.key,
    this.scope = SettingScope.global,
    this.comicId,
    this.comicSource,
    this.onChanged,
  });

  final String key;
  final SettingScope scope;
  final String? comicId;
  final String? comicSource;
  final VoidCallback? onChanged;

  dynamic read() {
    final settings = appdata.settings;
    switch (scope) {
      case SettingScope.comic:
        if (comicId != null && comicSource != null) {
          return settings.getReaderSetting(comicId!, comicSource!, key);
        }
        return settings[key];
      case SettingScope.device:
        return settings.getDeviceReaderSetting(key);
      case SettingScope.global:
        return settings[key];
    }
  }

  void write(dynamic value) {
    final settings = appdata.settings;
    switch (scope) {
      case SettingScope.comic:
        if (comicId != null && comicSource != null) {
          settings.setReaderSetting(comicId!, comicSource!, key, value);
        } else {
          settings[key] = value;
        }
      case SettingScope.device:
        settings.setDeviceReaderSetting(key, value);
      case SettingScope.global:
        settings[key] = value;
    }
    unawaited(appdata.saveData());
    onChanged?.call();
  }

  Listenable get listenable {
    final keys = <String>[key];
    switch (scope) {
      case SettingScope.global:
        break;
      case SettingScope.device:
        keys.add('deviceSpecificSettings');
      case SettingScope.comic:
        keys
          ..add('comicSpecificSettings')
          ..add('deviceSpecificSettings');
    }
    return appdata.settings.listenKeys(keys);
  }

  bool get isModified {
    switch (scope) {
      case SettingScope.global:
        return Settings.hasDefault(key) &&
            !Settings.isDefaultValueFor(key, read());
      case SettingScope.device:
        return appdata.settings.hasDeviceReaderOverride(key);
      case SettingScope.comic:
        return comicId != null &&
            comicSource != null &&
            appdata.settings.hasComicReaderOverride(
              comicId!,
              comicSource!,
              key,
            );
    }
  }

  void reset() {
    switch (scope) {
      case SettingScope.global:
        if (Settings.hasDefault(key)) {
          write(Settings.defaultValueFor(key));
        }
      case SettingScope.device:
        appdata.settings.removeDeviceReaderSetting(key);
        unawaited(appdata.saveData());
        onChanged?.call();
      case SettingScope.comic:
        if (comicId != null && comicSource != null) {
          appdata.settings.removeReaderSetting(comicId!, comicSource!, key);
        }
        unawaited(appdata.saveData());
        onChanged?.call();
    }
  }
}

class SettingOption {
  const SettingOption(this.value, this.labelKey);

  final Object? value;
  final String labelKey;
}

class SettingsHighlightRequest {
  const SettingsHighlightRequest(this.entryId, this.token);

  final String entryId;
  final int token;
}

class SettingsHighlightController extends ChangeNotifier {
  SettingsHighlightRequest? _request;
  int _token = 0;

  SettingsHighlightRequest? get request => _request;

  void highlight(String entryId) {
    _request = SettingsHighlightRequest(entryId, ++_token);
    notifyListeners();
  }

  void clear() {
    if (_request == null) return;
    _request = null;
    notifyListeners();
  }
}

class SettingsEntryAnchor extends StatefulWidget {
  const SettingsEntryAnchor({
    super.key,
    required this.id,
    required this.child,
    this.highlight,
  });

  final String id;
  final Widget child;
  final SettingsHighlightController? highlight;

  @override
  State<SettingsEntryAnchor> createState() => _SettingsEntryAnchorState();
}

class _SettingsEntryAnchorState extends State<SettingsEntryAnchor> {
  Timer? _timer;
  int? _seenToken;
  int? _activeToken;

  @override
  void initState() {
    super.initState();
    widget.highlight?.addListener(_handleHighlight);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleHighlight());
  }

  @override
  void didUpdateWidget(covariant SettingsEntryAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highlight != widget.highlight) {
      oldWidget.highlight?.removeListener(_handleHighlight);
      widget.highlight?.addListener(_handleHighlight);
      _handleHighlight();
    }
  }

  void _handleHighlight() {
    final request = widget.highlight?.request;
    if (request == null ||
        request.entryId != widget.id ||
        _seenToken == request.token) {
      return;
    }
    _seenToken = request.token;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.25,
        duration: AppMotion.standard(context),
        curve: AppMotion.standardCurve,
      );
      setState(() => _activeToken = request.token);
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _activeToken = null);
      });
    });
  }

  @override
  void dispose() {
    widget.highlight?.removeListener(_handleHighlight);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active =
        _activeToken != null &&
        _activeToken == widget.highlight?.request?.token;
    return AnimatedContainer(
      duration: AppMotion.micro(context),
      curve: AppMotion.microCurve,
      decoration: active
          ? BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primaryContainer.toOpacity(0.36),
            )
          : null,
      child: Material(type: MaterialType.transparency, child: widget.child),
    );
  }
}

class SettingsSection extends StatefulWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.collapsible = false,
    this.initiallyExpanded = true,
    this.showHeader = true,
    this.highlight,
    this.entryIds = const {},
  });

  final String title;
  final IconData? icon;
  final List<Widget> children;
  final bool collapsible;
  final bool initiallyExpanded;
  final bool showHeader;
  final SettingsHighlightController? highlight;
  final Set<String> entryIds;

  @override
  State<SettingsSection> createState() => _SettingsSectionState();
}

class _SettingsSectionState extends State<SettingsSection> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.collapsible || widget.initiallyExpanded;
    widget.highlight?.addListener(_expandForCurrentHighlight);
    if (_shouldExpandForHighlight) _expanded = true;
  }

  @override
  void didUpdateWidget(covariant SettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highlight != widget.highlight) {
      oldWidget.highlight?.removeListener(_expandForCurrentHighlight);
      widget.highlight?.addListener(_expandForCurrentHighlight);
      _expandForCurrentHighlight();
    }
  }

  bool get _shouldExpandForHighlight {
    final request = widget.highlight?.request;
    return widget.collapsible &&
        request != null &&
        widget.entryIds.contains(request.entryId) &&
        !_expanded;
  }

  void _expandForCurrentHighlight() {
    if (!mounted || !_shouldExpandForHighlight) return;
    setState(() => _expanded = true);
  }

  @override
  void dispose() {
    widget.highlight?.removeListener(_expandForCurrentHighlight);
    super.dispose();
  }

  void _toggle() {
    if (!widget.collapsible) return;
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final interactive = widget.collapsible;
    final header = Semantics(
      button: interactive,
      child: InkWell(
        onTap: interactive ? _toggle : null,
        child: Container(
          padding: const EdgeInsets.only(
            left: AppLayout.settingsSectionGutter,
            right: 12,
            top: 16,
            bottom: 8,
          ),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: colors.onSurface.withValues(alpha: 0.1),
              ),
            ),
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 24),
                const SizedBox(width: 8),
              ],
              Expanded(child: Text(widget.title, style: ts.s18)),
              if (interactive)
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
    final showChildren = !widget.collapsible || _expanded;
    return SliverToBoxAdapter(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppLayout.settingsContentMaxWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showHeader) header,
              SettingsAnimatedVisibility(
                visible: showChildren,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...widget.children, const SizedBox(height: 4)],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingTitleRow extends StatelessWidget {
  const _SettingTitleRow({
    required this.title,
    this.help,
    this.showReset = false,
    this.onReset,
  });

  final String title;
  final String? help;
  final bool showReset;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(title)),
        if (help != null)
          IconButton(
            icon: const Icon(Icons.help_outline, size: 18),
            tooltip: 'Help'.tl,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => showSettingHelpDialog(context, help!),
          ),
        if (showReset)
          IconButton(
            icon: const Icon(Icons.restore, size: 18),
            tooltip: 'Reset to default'.tl,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onReset,
          ),
      ],
    );
  }
}

Future<bool> confirmSettingAction({
  required BuildContext context,
  required String title,
  required String content,
  String confirmText = 'Confirm',
  bool destructive = false,
}) async {
  final colors = Theme.of(context).colorScheme;
  final result = await showAppDialog<bool>(
    context: context,
    builder: (context) => ContentDialog(
      title: title,
      content: Text(content).paddingHorizontal(16).paddingVertical(8),
      actions: [
        TextButton(
          onPressed: () => context.pop(false),
          child: Text('Cancel'.tl),
        ),
        FilledButton(
          onPressed: () => context.pop(true),
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                )
              : null,
          child: Text(confirmText.tl),
        ),
      ],
    ),
  );
  return result == true;
}

void showSettingHelpDialog(BuildContext context, String help) {
  showAppDialog<void>(
    context: context,
    builder: (context) => ContentDialog(
      title: 'Help'.tl,
      content: Text(help).paddingHorizontal(16).fixWidth(double.infinity),
      actions: [Button.filled(onPressed: context.pop, child: Text('OK'.tl))],
    ),
  );
}

String? _settingSupportText(
  String? subtitle,
  bool enabled,
  String? disabledReason,
) {
  return !enabled && disabledReason != null ? disabledReason.tl : subtitle?.tl;
}

Future<Object?> _showSettingMenu(
  BuildContext context,
  Rect rect, {
  required List<PopupMenuEntry<Object?>> items,
  required double minWidthCap,
}) {
  final screen = MediaQuery.sizeOf(context);
  final maxWidth = math.max(180.0, math.min(rect.width, 420.0));
  return showMenu<Object?>(
    context: context,
    useRootNavigator: true,
    elevation: 3,
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    popUpAnimationStyle: AppMotion.standardStyleFor(context),
    position: RelativeRect.fromRect(rect, Offset.zero & screen),
    constraints: BoxConstraints(
      minWidth: math.min(maxWidth, minWidthCap),
      maxWidth: maxWidth,
      maxHeight: math.min(screen.height * 0.6, 420),
    ),
    items: items,
  );
}

PopupMenuItem<Object?> _settingMenuOption({
  required BuildContext context,
  required Object? value,
  required bool selected,
  required String label,
}) {
  return PopupMenuItem<Object?>(
    value: value,
    height: 48,
    child: Row(
      children: [
        SizedBox(
          width: 24,
          child: selected
              ? Icon(
                  Icons.check,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                )
              : null,
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(label)),
      ],
    ),
  );
}

class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    this.help,
    this.icon,
    this.binding,
    this.value,
    this.onChanged,
    this.enabled = true,
    this.disabledReason,
    this.confirm,
    this.showReset = true,
  }) : assert(binding != null || value != null);

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final SettingBinding? binding;
  final bool? value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;
  final String? disabledReason;
  final Future<bool> Function(bool next)? confirm;
  final bool showReset;

  Future<void> _toggle(bool next) async {
    if (confirm != null) {
      final confirmed = await confirm!(next);
      if (!confirmed) return;
    }
    if (binding != null) {
      binding!.write(next);
    } else {
      onChanged?.call(next);
    }
  }

  Widget _build(
    BuildContext context,
    bool current,
    bool modified,
    VoidCallback? reset,
  ) {
    final support = _settingSupportText(subtitle, enabled, disabledReason);
    return ListTile(
      enabled: enabled,
      leading: icon == null ? null : Icon(icon),
      title: _SettingTitleRow(
        title: title,
        help: help,
        showReset: showReset && modified,
        onReset: reset,
      ),
      subtitle: support == null ? null : Text(support),
      trailing: Switch(
        value: current,
        onChanged: enabled ? (next) => _toggle(next) : null,
      ),
      onTap: enabled ? () => _toggle(!current) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (binding == null) {
      return _build(context, value ?? false, false, null);
    }
    return ListenableBuilder(
      listenable: binding!.listenable,
      builder: (context, _) {
        return _build(
          context,
          binding!.read() == true,
          binding!.isModified,
          binding!.reset,
        );
      },
    );
  }
}

class SettingsSelectTile extends StatelessWidget {
  const SettingsSelectTile({
    super.key,
    required this.title,
    required this.binding,
    required this.options,
    this.subtitle,
    this.help,
    this.icon,
    this.enabled = true,
    this.disabledReason,
    this.showReset = true,
  });

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final SettingBinding binding;
  final List<SettingOption> options;
  final bool enabled;
  final String? disabledReason;
  final bool showReset;

  Future<void> _choose(BuildContext context, dynamic current, Rect rect) async {
    final selected = await _showSettingMenu(
      context,
      rect,
      minWidthCap: 280,
      items: [
        for (final option in options)
          _settingMenuOption(
            context: context,
            value: option.value,
            selected: option.value == current,
            label: option.labelKey.tl,
          ),
      ],
    );
    if (selected == null) return;
    binding.write(selected);
  }

  String _labelFor(dynamic value) {
    for (final option in options) {
      if (option.value == value) return option.labelKey.tl;
    }
    return value?.toString() ?? 'None'.tl;
  }

  Widget _build(
    BuildContext context,
    dynamic current,
    bool modified,
    VoidCallback reset,
  ) {
    final currentLabel = _labelFor(current);
    final support = _settingSupportText(subtitle, enabled, disabledReason);
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = constraints.maxWidth >= AppLayout.settingSelectInlineMin;
        final tile = ListTile(
          enabled: enabled,
          leading: icon == null ? null : Icon(icon),
          title: _SettingTitleRow(
            title: title,
            help: help,
            showReset: showReset && modified,
            onReset: reset,
          ),
          subtitle: inline
              ? (support == null ? null : Text(support))
              : Text(
                  support == null ? currentLabel : '$currentLabel · $support',
                ),
          trailing: inline
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Text(
                        currentLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right),
                  ],
                )
              : const Icon(Icons.chevron_right),
          onTap: null,
        );
        return Semantics(
          button: true,
          enabled: enabled,
          value: currentLabel,
          child: Builder(
            builder: (context) {
              return InkWell(
                onTap: enabled
                    ? () {
                        final box = context.findRenderObject() as RenderBox;
                        final offset = box.localToGlobal(Offset.zero);
                        _choose(context, current, offset & box.size);
                      }
                    : null,
                child: tile,
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: binding.listenable,
      builder: (context, _) {
        return _build(
          context,
          binding.read(),
          binding.isModified,
          binding.reset,
        );
      },
    );
  }
}

class SettingsSliderTile extends StatefulWidget {
  const SettingsSliderTile({
    super.key,
    required this.title,
    required this.binding,
    required this.min,
    required this.max,
    required this.interval,
    this.subtitle,
    this.help,
    this.icon,
    this.formatter,
    this.enabled = true,
    this.disabledReason,
    this.showReset = true,
  });

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final SettingBinding binding;
  final double min;
  final double max;
  final double interval;
  final String Function(double value)? formatter;
  final bool enabled;
  final String? disabledReason;
  final bool showReset;

  @override
  State<SettingsSliderTile> createState() => _SettingsSliderTileState();
}

class _SettingsSliderTileState extends State<SettingsSliderTile> {
  double? _draft;

  void _commit(double value) {
    final stored = value.toInt() == value ? value.toInt() : value;
    widget.binding.write(stored);
  }

  String _format(double value) {
    if (widget.formatter != null) return widget.formatter!(value);
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.binding.listenable,
      builder: (context, _) {
        final stored =
            (widget.binding.read() as num?)?.toDouble() ?? widget.min;
        final value = (_draft ?? stored).clamp(widget.min, widget.max);
        final support = _settingSupportText(
          widget.subtitle,
          widget.enabled,
          widget.disabledReason,
        );
        return ListTile(
          enabled: widget.enabled,
          leading: widget.icon == null ? null : Icon(widget.icon),
          title: _SettingTitleRow(
            title: widget.title,
            help: widget.help,
            showReset: widget.showReset && widget.binding.isModified,
            onReset: widget.binding.reset,
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (support != null) Text(support),
              Slider(
                value: value,
                onChanged: widget.enabled
                    ? (next) {
                        setState(() => _draft = next);
                      }
                    : null,
                onChangeEnd: widget.enabled
                    ? (next) {
                        setState(() => _draft = null);
                        _commit(next);
                      }
                    : null,
                divisions: ((widget.max - widget.min) / widget.interval)
                    .toInt(),
                min: widget.min,
                max: widget.max,
              ),
            ],
          ),
          trailing: Text(_format(value), style: ts.s12),
        );
      },
    );
  }
}

class SettingsNumberTile extends StatelessWidget {
  const SettingsNumberTile({
    super.key,
    required this.title,
    required this.binding,
    required this.presets,
    required this.min,
    required this.max,
    required this.format,
    required this.dialogTitle,
    required this.hintText,
    this.subtitle,
    this.help,
    this.icon,
    this.enabled = true,
    this.disabledReason,
    this.showReset = true,
  });

  static const _customValue = '__settings_custom_number__';

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final SettingBinding binding;
  final List<int> presets;
  final int min;
  final int max;
  final String Function(int value) format;
  final String dialogTitle;
  final String hintText;
  final bool enabled;
  final String? disabledReason;
  final bool showReset;

  Future<void> _choose(BuildContext context, int current, Rect rect) async {
    final values = {...presets, current}.toList()..sort();
    final selected = await _showSettingMenu(
      context,
      rect,
      minWidthCap: 260,
      items: [
        for (final value in values)
          _settingMenuOption(
            context: context,
            value: value,
            selected: value == current,
            label: format(value),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<Object?>(
          value: _customValue,
          height: 48,
          child: Text('Custom…'.tl),
        ),
      ],
    );
    if (selected == null) return;
    if (selected == _customValue) {
      await showInputDialog(
        context: context,
        title: dialogTitle.tl,
        hintText: hintText.tl,
        initialValue: '$current',
        inputValidator: RegExp(r'^\d+$'),
        onConfirm: (text) {
          final parsed = int.tryParse(text);
          if (parsed == null || parsed < min || parsed > max) {
            return 'Between @min and @max MB'.tlParams({
              'min': min,
              'max': max,
            });
          }
          binding.write(parsed);
          return null;
        },
      );
      return;
    }
    if (selected is int) binding.write(selected);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: binding.listenable,
      builder: (context, _) {
        final current =
            (binding.read() as num?)?.toInt() ??
            (Settings.defaultValueFor(binding.key) as num?)?.toInt() ??
            min;
        final support = _settingSupportText(subtitle, enabled, disabledReason);
        return Semantics(
          button: true,
          enabled: enabled,
          value: format(current),
          child: Builder(
            builder: (context) {
              return InkWell(
                onTap: enabled
                    ? () {
                        final box = context.findRenderObject() as RenderBox;
                        final offset = box.localToGlobal(Offset.zero);
                        _choose(context, current, offset & box.size);
                      }
                    : null,
                child: ListTile(
                  enabled: enabled,
                  leading: icon == null ? null : Icon(icon),
                  title: _SettingTitleRow(
                    title: title,
                    help: help,
                    showReset: showReset && binding.isModified,
                    onReset: binding.reset,
                  ),
                  subtitle: support == null ? null : Text(support),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(format(current)),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class SettingsNavigationTile extends StatelessWidget {
  const SettingsNavigationTile({
    super.key,
    required this.title,
    this.subtitle,
    this.help,
    this.icon,
    this.trailingText,
    required this.onTap,
    this.enabled = true,
    this.disabledReason,
  });

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final String? trailingText;
  final VoidCallback onTap;
  final bool enabled;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final support = _settingSupportText(subtitle, enabled, disabledReason);
    return ListTile(
      enabled: enabled,
      leading: icon == null ? null : Icon(icon),
      title: _SettingTitleRow(title: title, help: help),
      subtitle: support == null ? null : Text(support),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingText != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                trailingText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: enabled ? onTap : null,
    );
  }
}

class SettingsActionTile extends StatelessWidget {
  const SettingsActionTile({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.onAction,
    this.subtitle,
    this.help,
    this.icon,
    this.destructive = false,
    this.enabled = true,
    this.disabledReason,
  });

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final String actionLabel;
  final VoidCallback onAction;
  final bool destructive;
  final bool enabled;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final support = _settingSupportText(subtitle, enabled, disabledReason);
    return ListTile(
      enabled: enabled,
      leading: icon == null ? null : Icon(icon),
      title: _SettingTitleRow(title: title, help: help),
      subtitle: support == null ? null : Text(support),
      trailing: TextButton(
        onPressed: enabled ? onAction : null,
        style: TextButton.styleFrom(
          foregroundColor: destructive ? colors.error : null,
          minimumSize: const Size(64, 48),
        ),
        child: Text(actionLabel.tl),
      ),
    );
  }
}

class SettingsInfoTile extends StatelessWidget {
  const SettingsInfoTile({
    super.key,
    required this.title,
    this.subtitle,
    this.help,
    this.icon,
    this.trailing,
  });

  final String title;
  final Widget? subtitle;
  final String? help;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: icon == null ? null : Icon(icon),
      title: _SettingTitleRow(title: title, help: help),
      subtitle: subtitle,
      trailing: trailing,
    );
  }
}

class SettingsContentLimit extends StatelessWidget {
  const SettingsContentLimit({
    super.key,
    required this.child,
    this.expand = false,
  });

  final Widget child;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final content = expand
        ? SizedBox.expand(child: child)
        : SizedBox(width: double.infinity, child: child);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppLayout.settingsContentMaxWidth,
        ),
        child: content,
      ),
    );
  }
}

double settingsContentSideInset(double availableWidth) {
  final excess = availableWidth - AppLayout.settingsContentMaxWidth;
  return excess > 0 ? excess / 2 : 0;
}

class SettingsScopeBanner extends StatelessWidget {
  const SettingsScopeBanner({super.key, required this.scopeLabel});

  final String scopeLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppLayout.settingsContentMaxWidth,
          ),
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.primaryContainer.toOpacity(0.4),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.tune, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Currently editing: @scope'.tlParams({'scope': scopeLabel}),
                    style: ts.s14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsAnimatedVisibility extends StatelessWidget {
  const SettingsAnimatedVisibility({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: AppMotion.standard(context),
      curve: AppMotion.standardCurve,
      alignment: Alignment.topCenter,
      child: visible ? child : const SizedBox(width: double.infinity),
    );
  }
}
