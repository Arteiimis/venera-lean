import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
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
    final header = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: interactive,
        child: InkWell(
          onTap: interactive ? _toggle : null,
          child: Row(
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 20, color: colors.textSecondary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  widget.title,
                  style: AppText.headline.copyWith(
                    fontSize: 18,
                    height: 24 / 18,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              if (interactive)
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: colors.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
    final showChildren = !widget.collapsible || _expanded;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: AppLayout.blockGap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showHeader) header,
            SettingsAnimatedVisibility(
              visible: showChildren,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.children.isNotEmpty) ...[
                    if (widget.showHeader) const SizedBox(height: 8),
                    SettingsGroupCard(children: widget.children),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: AppStroke.rule,
                thickness: AppStroke.rule,
                color: colors.outlineVariant,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SettingActionButton extends StatelessWidget {
  const _SettingActionButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 18),
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      color: color,
      onPressed: onPressed,
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.footer,
    this.icon,
    this.leading,
    this.trailing,
    this.below,
    this.onTap,
    this.enabled = true,
    this.help,
    this.showReset = false,
    this.onReset,
  });

  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? footer;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;
  final bool enabled;
  final String? help;
  final bool showReset;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final secondary = enabled
        ? colors.textSecondary
        : colors.textSecondary.withValues(alpha: 0.4);
    final titleColor = enabled
        ? colors.onSurface
        : colors.onSurface.withValues(alpha: 0.38);
    Widget? sub = subtitleWidget;
    if (subtitle != null) {
      sub = Text(subtitle!, style: AppText.caption.copyWith(color: secondary));
    } else if (sub != null) {
      sub = DefaultTextStyle(
        style: AppText.caption.copyWith(color: secondary),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        child: sub,
      );
    }
    final actionCount = (help != null ? 1 : 0) + (showReset ? 1 : 0);
    Widget content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final trailingMax =
                (constraints.maxWidth - 12 - 80 - actionCount * 48).clamp(
                  0.0,
                  double.infinity,
                );
            return Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 12),
                ] else if (icon != null) ...[
                  Icon(icon, size: 20, color: secondary),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppText.labelSm.copyWith(color: titleColor),
                      ),
                      if (sub != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: sub,
                        ),
                      if (footer != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: DefaultTextStyle(
                            style: AppText.caption.copyWith(color: secondary),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            child: footer!,
                          ),
                        ),
                      if (below != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: below,
                        ),
                    ],
                  ),
                ),
                if (help != null)
                  _SettingActionButton(
                    icon: Icons.help_outline,
                    tooltip: 'Help'.tl,
                    color: secondary,
                    onPressed: enabled
                        ? () => showSettingHelpDialog(context, help!)
                        : null,
                  ),
                if (showReset)
                  _SettingActionButton(
                    icon: Icons.restore,
                    tooltip: 'Reset to default'.tl,
                    color: secondary,
                    onPressed: enabled ? onReset : null,
                  ),
                if (trailing != null) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: trailingMax),
                    child: trailing!,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
    if (onTap != null || !enabled) {
      content = Semantics(
        button: onTap != null,
        enabled: enabled,
        child: InkWell(onTap: enabled ? onTap : null, child: content),
      );
    }
    return content;
  }
}

TextStyle settingsValueStyle(BuildContext context, {bool enabled = true}) {
  final colors = Theme.of(context).colorScheme;
  return AppText.bodySm.copyWith(
    fontWeight: FontWeight.w500,
    color: enabled
        ? colors.textSecondary
        : colors.textSecondary.withValues(alpha: 0.4),
  );
}

Widget settingsChevron(BuildContext context, {bool enabled = true}) {
  final colors = Theme.of(context).colorScheme;
  return Icon(
    Icons.chevron_right,
    size: 20,
    color: enabled
        ? colors.textTertiary
        : colors.textTertiary.withValues(alpha: 0.4),
  );
}

class CompactSwitch extends StatelessWidget {
  const CompactSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Transform.scale(
              scale: 0.75,
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: Switch(
                    value: value,
                    onChanged: onChanged,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingSliderThumbShape extends SliderComponentShape {
  const _RingSliderThumbShape({required this.ringColor});

  static const double radius = 8;
  static const double ringWidth = 2;
  final Color ringColor;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius + ringWidth / 2);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final enabledColor = sliderTheme.thumbColor ?? ringColor;
    final disabledColor =
        sliderTheme.disabledThumbColor ?? enabledColor.withValues(alpha: 0.38);
    final color =
        Color.lerp(disabledColor, enabledColor, enableAnimation.value) ??
        enabledColor;
    final canvas = context.canvas;
    canvas.drawCircle(
      center,
      radius + ringWidth / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ringWidth
        ..color = ringColor,
    );
    canvas.drawCircle(center, radius, Paint()..color = color);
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

Future<Object?> showSettingsMenu(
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

PopupMenuItem<Object?> settingsMenuOption({
  required BuildContext context,
  required Object? value,
  required bool selected,
  required String label,
}) {
  return PopupMenuItem<Object?>(
    value: value,
    height: 48,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      children: [
        SizedBox(
          width: 18,
          child: selected
              ? Icon(
                  Icons.check,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                )
              : null,
        ),
        const SizedBox(width: 10),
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
    return SettingsRow(
      title: title,
      help: help,
      showReset: showReset && modified,
      onReset: reset,
      icon: icon,
      enabled: enabled,
      subtitle: support,
      onTap: enabled ? () => _toggle(!current) : null,
      trailing: CompactSwitch(
        value: current,
        onChanged: enabled ? (next) => _toggle(next) : null,
      ),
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

class SettingsChoice {
  const SettingsChoice(this.value, this.label);

  final Object? value;
  final String label;
}

class SettingsSelectRow extends StatelessWidget {
  const SettingsSelectRow({
    super.key,
    required this.title,
    required this.value,
    required this.choices,
    required this.onSelected,
    this.subtitle,
    this.help,
    this.icon,
    this.enabled = true,
    this.disabledReason,
    this.showReset = false,
    this.onReset,
  });

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final Object? value;
  final List<SettingsChoice> choices;
  final ValueChanged<Object?> onSelected;
  final bool enabled;
  final String? disabledReason;
  final bool showReset;
  final VoidCallback? onReset;

  Future<void> _choose(BuildContext context, Rect rect) async {
    final selected = await showSettingsMenu(
      context,
      rect,
      minWidthCap: 280,
      items: [
        for (final choice in choices)
          settingsMenuOption(
            context: context,
            value: choice.value,
            selected: choice.value == value,
            label: choice.label,
          ),
      ],
    );
    if (selected == null) return;
    onSelected(selected);
  }

  String _labelFor(Object? current) {
    for (final choice in choices) {
      if (choice.value == current) return choice.label;
    }
    return current?.toString() ?? 'None'.tl;
  }

  @override
  Widget build(BuildContext context) {
    final currentLabel = _labelFor(value);
    final support = _settingSupportText(subtitle, enabled, disabledReason);
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = constraints.maxWidth >= AppLayout.settingSelectInlineMin;
        final chevron = settingsChevron(context, enabled: enabled);
        return Semantics(
          button: true,
          enabled: enabled,
          value: currentLabel,
          child: Builder(
            builder: (rowContext) {
              return SettingsRow(
                title: title,
                help: help,
                showReset: showReset,
                onReset: onReset,
                icon: icon,
                enabled: enabled,
                subtitle: inline
                    ? support
                    : (support == null
                          ? currentLabel
                          : '$currentLabel · $support'),
                trailing: inline
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 240),
                              child: Text(
                                currentLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: settingsValueStyle(
                                  context,
                                  enabled: enabled,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          chevron,
                        ],
                      )
                    : chevron,
                onTap: enabled
                    ? () {
                        final box = rowContext.findRenderObject() as RenderBox;
                        final offset = box.localToGlobal(Offset.zero);
                        _choose(rowContext, offset & box.size);
                      }
                    : null,
              );
            },
          ),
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: binding.listenable,
      builder: (context, _) {
        return SettingsSelectRow(
          title: title,
          value: binding.read(),
          choices: [
            for (final option in options)
              SettingsChoice(option.value, option.labelKey.tl),
          ],
          onSelected: (value) => binding.write(value),
          subtitle: subtitle,
          help: help,
          icon: icon,
          enabled: enabled,
          disabledReason: disabledReason,
          showReset: showReset && binding.isModified,
          onReset: binding.reset,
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
        final colors = Theme.of(context).colorScheme;
        final slider = SliderTheme(
          data: Theme.of(context).sliderTheme.copyWith(
            trackHeight: 4,
            activeTrackColor: colors.primary,
            inactiveTrackColor: colors.surfaceContainerHighest,
            thumbColor: colors.primary,
            overlayColor: colors.primary.withValues(alpha: 0.12),
            trackShape: const RoundedRectSliderTrackShape(),
            tickMarkShape: SliderTickMarkShape.noTickMark,
            thumbShape: _RingSliderThumbShape(
              ringColor: colors.surfaceContainerLow,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          ),
          child: Slider(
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
            divisions: ((widget.max - widget.min) / widget.interval).toInt(),
            min: widget.min,
            max: widget.max,
          ),
        );
        final valueText = Text(
          _format(value),
          style: settingsValueStyle(context, enabled: widget.enabled),
        );
        Widget control({required bool inline}) {
          final row = Row(
            children: [
              Expanded(child: slider),
              const SizedBox(width: 12),
              valueText,
            ],
          );
          return inline ? SizedBox(width: 260, child: row) : row;
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final inline =
                constraints.maxWidth >= AppLayout.settingSliderInlineMin;
            return SettingsRow(
              title: widget.title,
              help: widget.help,
              showReset: widget.showReset && widget.binding.isModified,
              onReset: widget.binding.reset,
              icon: widget.icon,
              enabled: widget.enabled,
              subtitle: support,
              trailing: inline ? control(inline: true) : null,
              below: inline ? null : control(inline: false),
            );
          },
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
    final selected = await showSettingsMenu(
      context,
      rect,
      minWidthCap: 260,
      items: [
        for (final value in values)
          settingsMenuOption(
            context: context,
            value: value,
            selected: value == current,
            label: format(value),
          ),
        const PopupMenuDivider(),
        settingsMenuOption(
          context: context,
          value: _customValue,
          selected: false,
          label: 'Custom…'.tl,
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
            builder: (rowContext) {
              return SettingsRow(
                title: title,
                help: help,
                showReset: showReset && binding.isModified,
                onReset: binding.reset,
                icon: icon,
                enabled: enabled,
                subtitle: support,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      format(current),
                      style: settingsValueStyle(context, enabled: enabled),
                    ),
                    const SizedBox(width: 6),
                    settingsChevron(context, enabled: enabled),
                  ],
                ),
                onTap: enabled
                    ? () {
                        final box = rowContext.findRenderObject() as RenderBox;
                        final offset = box.localToGlobal(Offset.zero);
                        _choose(context, current, offset & box.size);
                      }
                    : null,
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
    this.leading,
    this.trailingText,
    required this.onTap,
    this.enabled = true,
    this.disabledReason,
  });

  final String title;
  final String? subtitle;
  final String? help;
  final IconData? icon;
  final Widget? leading;
  final String? trailingText;
  final VoidCallback onTap;
  final bool enabled;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final support = _settingSupportText(subtitle, enabled, disabledReason);
    return SettingsRow(
      title: title,
      help: help,
      icon: icon,
      leading: leading,
      enabled: enabled,
      subtitle: support,
      onTap: enabled ? onTap : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingText != null) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                trailingText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: settingsValueStyle(context, enabled: enabled),
              ),
            ),
            const SizedBox(width: 6),
          ],
          settingsChevron(context, enabled: enabled),
        ],
      ),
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
    this.footer,
    this.help,
    this.icon,
    this.destructive = false,
    this.enabled = true,
    this.disabledReason,
  });

  final String title;
  final String? subtitle;
  final Widget? footer;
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
    return SettingsRow(
      title: title,
      help: help,
      icon: icon,
      enabled: enabled,
      subtitle: support,
      footer: footer,
      trailing: TextButton(
        onPressed: enabled ? onAction : null,
        style: TextButton.styleFrom(
          foregroundColor: destructive ? colors.error : null,
          minimumSize: const Size(64, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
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
    this.footer,
    this.help,
    this.icon,
    this.trailing,
  });

  final String title;
  final Widget? subtitle;
  final Widget? footer;
  final String? help;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      title: title,
      help: help,
      icon: icon,
      subtitleWidget: subtitle,
      footer: footer,
      trailing: trailing,
    );
  }
}

class SettingsScopeBanner extends StatelessWidget {
  const SettingsScopeBanner({super.key, required this.scopeLabel});

  final String scopeLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: dark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: colors.primary.withValues(alpha: 0.22),
              width: AppStroke.rule,
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.tune, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Currently editing: @scope'.tlParams({'scope': scopeLabel}),
                  style: AppText.caption.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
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
