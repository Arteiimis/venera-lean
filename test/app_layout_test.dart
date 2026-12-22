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
}
