enum ShellMode { compact, rail, expanded }

enum ContentSize { compact, regular, wide }

abstract final class AppLayout {
  static const double compactMax = 600;

  static const double expandedMin = 1300;

  // Kept inside the previous class while dragging across a threshold so a
  // window edge resting on a breakpoint does not flip the shell repeatedly.
  static const double hysteresis = 24;

  static const double compactLeave = compactMax - hysteresis;

  static const double expandedLeave = expandedMin - hysteresis;

  // 256px secondary pane + 464px minimum detail width.
  static const double secondaryPaneMin = 720;

  static const double secondaryPaneLeave = secondaryPaneMin - hysteresis;

  static const double secondaryPaneWidth = 256;

  static const double railFoldedWidth = 72;

  static const double railExpandedWidth = 224;

  static const double headerHeight = 52;

  static const double bottomBarHeight = 58;

  static const double navRowHeight = 48;

  static const double pageGutterCompact = 16;

  static const double pageGutter = 24;

  static const double pageTopCompact = 12;

  static const double pageTop = 16;

  // Vertical rhythm for settings, comic sources and other grouped pages.
  static const double blockGap = 24;

  // Compact grid/card-list spacing where 24 would break density.
  static const double cardGap = 12;

  // Keeps overview tiles wide enough for the count badge beside the icon.
  static const double overviewTileMinWidth = 96;

  // Overlays cover the window rather than a shell content box; these measure
  // MediaQuery size on purpose.
  static const double overlayCompactMax = 500;

  static const double dialogCompactMax = 400;

  static const double sideBarDefaultWidth = 500;

  static const double settingSelectInlineMin = 450;

  static const double settingSliderInlineMin = 520;
}

ShellMode resolveShellMode(double width, {ShellMode? previous}) {
  if (previous == ShellMode.expanded && width >= AppLayout.expandedLeave) {
    return ShellMode.expanded;
  }
  if (width >= AppLayout.expandedMin) {
    return ShellMode.expanded;
  }
  if (previous == ShellMode.rail && width >= AppLayout.compactLeave) {
    return ShellMode.rail;
  }
  if (width >= AppLayout.compactMax) {
    return ShellMode.rail;
  }
  return ShellMode.compact;
}

double shellSidebarWidth(ShellMode mode, {required bool collapsed}) =>
    switch (mode) {
      ShellMode.compact => 0,
      ShellMode.rail => AppLayout.railFoldedWidth,
      ShellMode.expanded =>
        collapsed ? AppLayout.railFoldedWidth : AppLayout.railExpandedWidth,
    };

bool shellSidebarShowsTitles(ShellMode mode, {required bool collapsed}) =>
    mode == ShellMode.expanded && !collapsed;

ContentSize contentSizeFor(double width) {
  if (width < AppLayout.compactMax) {
    return ContentSize.compact;
  }
  if (width < AppLayout.secondaryPaneMin) {
    return ContentSize.regular;
  }
  return ContentSize.wide;
}

bool resolveInlineSecondary(double width, {required bool wasInline}) {
  return wasInline
      ? width >= AppLayout.secondaryPaneLeave
      : width >= AppLayout.secondaryPaneMin;
}
