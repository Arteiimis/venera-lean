import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app_layout.dart';

void main() {
  test('shell mode uses breakpoints with reverse hysteresis', () {
    expect(resolveShellMode(360), ShellMode.compact);
    expect(resolveShellMode(599), ShellMode.compact);
    expect(resolveShellMode(600), ShellMode.rail);
    expect(resolveShellMode(1299), ShellMode.rail);
    expect(resolveShellMode(1300), ShellMode.expanded);

    expect(resolveShellMode(580, previous: ShellMode.rail), ShellMode.rail);
    expect(resolveShellMode(575, previous: ShellMode.rail), ShellMode.compact);
    expect(
      resolveShellMode(595, previous: ShellMode.compact),
      ShellMode.compact,
    );
    expect(
      resolveShellMode(1290, previous: ShellMode.expanded),
      ShellMode.expanded,
    );
    expect(
      resolveShellMode(1275, previous: ShellMode.expanded),
      ShellMode.rail,
    );
    expect(resolveShellMode(1290, previous: ShellMode.rail), ShellMode.rail);
  });

  test('content size uses window breakpoints', () {
    expect(contentSizeFor(360), ContentSize.compact);
    expect(contentSizeFor(599), ContentSize.compact);
    expect(contentSizeFor(600), ContentSize.regular);
    expect(contentSizeFor(719), ContentSize.regular);
    expect(contentSizeFor(720), ContentSize.wide);
  });

  test('secondary pane inline mode uses hysteresis', () {
    expect(resolveInlineSecondary(720, wasInline: false), isTrue);
    expect(resolveInlineSecondary(719, wasInline: false), isFalse);
    expect(resolveInlineSecondary(700, wasInline: true), isTrue);
    expect(resolveInlineSecondary(696, wasInline: true), isTrue);
    expect(resolveInlineSecondary(695, wasInline: true), isFalse);
    expect(resolveInlineSecondary(705, wasInline: false), isFalse);
  });

  test('sidebar width and titles follow shell mode and collapse state', () {
    expect(shellSidebarWidth(ShellMode.compact, collapsed: false), 0);
    expect(shellSidebarWidth(ShellMode.compact, collapsed: true), 0);
    expect(
      shellSidebarWidth(ShellMode.rail, collapsed: false),
      AppLayout.railFoldedWidth,
    );
    expect(
      shellSidebarWidth(ShellMode.rail, collapsed: true),
      AppLayout.railFoldedWidth,
    );
    expect(
      shellSidebarWidth(ShellMode.expanded, collapsed: false),
      AppLayout.railExpandedWidth,
    );
    expect(
      shellSidebarWidth(ShellMode.expanded, collapsed: true),
      AppLayout.railFoldedWidth,
    );

    expect(shellSidebarShowsTitles(ShellMode.compact, collapsed: false), false);
    expect(shellSidebarShowsTitles(ShellMode.compact, collapsed: true), false);
    expect(shellSidebarShowsTitles(ShellMode.rail, collapsed: false), false);
    expect(shellSidebarShowsTitles(ShellMode.rail, collapsed: true), false);
    expect(shellSidebarShowsTitles(ShellMode.expanded, collapsed: false), true);
    expect(shellSidebarShowsTitles(ShellMode.expanded, collapsed: true), false);
  });

  test('collapsed sidebar keeps wide content across the expanded range', () {
    for (final width in [AppLayout.expandedLeave, AppLayout.expandedMin]) {
      expect(
        contentSizeFor(width - AppLayout.railExpandedWidth),
        ContentSize.wide,
      );
      expect(
        contentSizeFor(width - AppLayout.railFoldedWidth),
        ContentSize.wide,
      );
    }
    for (final collapsed in [false, true]) {
      final mode = resolveShellMode(
        AppLayout.expandedLeave,
        previous: ShellMode.expanded,
      );
      expect(mode, ShellMode.expanded);
      expect(
        shellSidebarWidth(mode, collapsed: collapsed),
        collapsed ? AppLayout.railFoldedWidth : AppLayout.railExpandedWidth,
      );
    }
  });
}
