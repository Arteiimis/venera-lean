import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:window_manager/window_manager.dart';

const _kTitleBarHeight = 36.0;

Window? get currentWindow => WindowManager.instance.getCurrent();

class WindowFrameController extends InheritedWidget {
  final bool isWindowFrameHidden;

  final void Function(bool) setWindowFrame;

  final void Function(WindowCloseListener listener) addCloseListener;

  final void Function(WindowCloseListener listener) removeCloseListener;

  const WindowFrameController._create({
    required this.isWindowFrameHidden,
    required this.setWindowFrame,
    required this.addCloseListener,
    required this.removeCloseListener,
    required super.child,
  });

  @override
  bool updateShouldNotify(covariant InheritedWidget oldWidget) {
    return false;
  }
}

class WindowFrame extends StatefulWidget {
  const WindowFrame(this.child, {super.key});

  final Widget child;

  @override
  State<WindowFrame> createState() => _WindowFrameState();

  static WindowFrameController of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<WindowFrameController>()!;
  }
}

typedef WindowCloseListener = bool Function();

class _WindowFrameState extends State<WindowFrame> {
  bool isWindowFrameHidden = false;
  bool useDarkTheme = false;
  var closeListeners = <WindowCloseListener>[];

  void setWindowFrame(bool show) {
    setState(() {
      isWindowFrameHidden = !show;
    });
  }

  void addCloseListener(WindowCloseListener listener) {
    closeListeners.add(listener);
  }

  void removeCloseListener(WindowCloseListener listener) {
    closeListeners.remove(listener);
  }

  void _onClose() {
    for (var listener in closeListeners) {
      if (!listener()) {
        return;
      }
    }
    WindowPlacement.flushSync();
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    if (App.isMobile) return widget.child;

    Widget body = Stack(
      children: [
        Positioned.fill(
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: isWindowFrameHidden
                  ? null
                  : const EdgeInsets.only(top: _kTitleBarHeight),
            ),
            child: widget.child,
          ),
        ),
        if (!isWindowFrameHidden)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Material(
              color: Colors.transparent,
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(brightness: useDarkTheme ? Brightness.dark : null),
                child: Builder(
                  builder: (context) {
                    return SizedBox(
                      height: _kTitleBarHeight,
                      child: Row(
                        children: [
                          if (App.isMacOS)
                            DragToMoveArea(
                              child: const SizedBox(
                                height: double.infinity,
                                width: 16,
                              ),
                            ).paddingRight(52)
                          else
                            const SizedBox(width: 12),
                          Expanded(
                            child: DragToMoveArea(
                              child:
                                  Text(
                                        'Venera Lean',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color:
                                              (useDarkTheme ||
                                                  context.brightness ==
                                                      Brightness.dark)
                                              ? Colors.white
                                              : Colors.black,
                                        ),
                                      )
                                      .toAlign(Alignment.centerLeft)
                                      .paddingLeft(4 + (App.isMacOS ? 25 : 0)),
                            ),
                          ),
                          if (kDebugMode)
                            const TextButton(
                              onPressed: debug,
                              child: Text('Debug'),
                            ),
                          if (!App.isMacOS) _WindowButtons(onClose: _onClose),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );

    if (App.isLinux) {
      body = VirtualWindowFrame(child: body);
    }

    return WindowFrameController._create(
      isWindowFrameHidden: isWindowFrameHidden,
      setWindowFrame: setWindowFrame,
      addCloseListener: addCloseListener,
      removeCloseListener: removeCloseListener,
      child: body,
    );
  }
}

class _WindowButtons extends StatefulWidget {
  const _WindowButtons({required this.onClose});

  final void Function() onClose;

  @override
  State<_WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<_WindowButtons> {
  final ValueNotifier<bool> _isMaximized = ValueNotifier(false);

  Window? _window;
  ListenerId? _listener;

  @override
  void initState() {
    var window = currentWindow;
    _window = window;
    if (window != null) {
      _isMaximized.value = window.isMaximized;
      _listener = window.addListener(_onWindowEvent);
    }
    super.initState();
  }

  @override
  void dispose() {
    _isMaximized.dispose();
    var listener = _listener;
    if (listener != null) _window?.removeListener(listener);
    super.dispose();
  }

  // The native core reports a single "restored" event for leaving the
  // maximized and the minimized state alike, so the maximized flag is read
  // back from the window instead of being derived from the event.
  void _onWindowEvent(WindowEvent event) {
    switch (event) {
      case WindowMaximizedEvent():
        _isMaximized.value = true;
      case WindowRestoredEvent():
        _isMaximized.value = _window?.isMaximized ?? false;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = dark ? Colors.white : Colors.black;
    final hoverColor = dark ? Colors.white30 : Colors.black12;

    return SizedBox(
      width: 138,
      height: _kTitleBarHeight,
      child: Row(
        children: [
          WindowButton(
            icon: MinimizeIcon(color: color),
            hoverColor: hoverColor,
            onPressed: () {
              var window = currentWindow;
              if (window == null) return;
              if (window.isMinimized) {
                window.restore();
              } else {
                window.minimize();
              }
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _isMaximized,
            builder: (context, isMaximized, _) => isMaximized
                ? WindowButton(
                    icon: RestoreIcon(color: color),
                    hoverColor: hoverColor,
                    onPressed: () {
                      currentWindow?.unmaximize();
                    },
                  )
                : WindowButton(
                    icon: MaximizeIcon(color: color),
                    hoverColor: hoverColor,
                    onPressed: () {
                      currentWindow?.maximize();
                    },
                  ),
          ),
          WindowButton(
            icon: CloseIcon(color: color),
            hoverIcon: CloseIcon(color: !dark ? Colors.white : Colors.black),
            hoverColor: Colors.red,
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }
}

class WindowButton extends StatefulWidget {
  const WindowButton({
    required this.icon,
    required this.onPressed,
    required this.hoverColor,
    this.hoverIcon,
    super.key,
  });

  final Widget icon;

  final void Function() onPressed;

  final Color hoverColor;

  final Widget? hoverIcon;

  @override
  State<WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<WindowButton> {
  final ValueNotifier<bool> _isHovering = ValueNotifier(false);

  @override
  void dispose() {
    _isHovering.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (event) => _isHovering.value = true,
      onExit: (event) => _isHovering.value = false,
      child: GestureDetector(
        onTap: widget.onPressed,
        child: ValueListenableBuilder<bool>(
          valueListenable: _isHovering,
          builder: (context, isHovering, _) => Container(
            width: 46,
            height: double.infinity,
            decoration: BoxDecoration(
              color: isHovering ? widget.hoverColor : null,
            ),
            child: isHovering ? widget.hoverIcon ?? widget.icon : widget.icon,
          ),
        ),
      ),
    );
  }
}

class CloseIcon extends StatelessWidget {
  final Color color;

  const CloseIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_ClosePainter(color));
}

class _ClosePainter extends _IconPainter {
  _ClosePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color, true);
    canvas.drawLine(const Offset(0, 0), Offset(size.width, size.height), p);
    canvas.drawLine(Offset(0, size.height), Offset(size.width, 0), p);
  }
}

class MaximizeIcon extends StatelessWidget {
  final Color color;

  const MaximizeIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_MaximizePainter(color));
}

class _MaximizePainter extends _IconPainter {
  _MaximizePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color);
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width - 1, size.height - 1), p);
  }
}

class RestoreIcon extends StatelessWidget {
  final Color color;

  const RestoreIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_RestorePainter(color));
}

class _RestorePainter extends _IconPainter {
  _RestorePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color);
    canvas.drawRect(Rect.fromLTRB(0, 2, size.width - 2, size.height), p);
    canvas.drawLine(const Offset(2, 2), const Offset(2, 0), p);
    canvas.drawLine(const Offset(2, 0), Offset(size.width, 0), p);
    canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width, size.height - 2),
      p,
    );
    canvas.drawLine(
      Offset(size.width, size.height - 2),
      Offset(size.width - 2, size.height - 2),
      p,
    );
  }
}

class MinimizeIcon extends StatelessWidget {
  final Color color;

  const MinimizeIcon({super.key, required this.color});

  @override
  Widget build(BuildContext context) => _AlignedPaint(_MinimizePainter(color));
}

class _MinimizePainter extends _IconPainter {
  _MinimizePainter(super.color);

  @override
  void paint(Canvas canvas, Size size) {
    Paint p = getPaint(color);
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      p,
    );
  }
}

abstract class _IconPainter extends CustomPainter {
  _IconPainter(this.color);

  final Color color;

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AlignedPaint extends StatelessWidget {
  const _AlignedPaint(this.painter);

  final CustomPainter painter;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.center,
      child: CustomPaint(size: const Size(10, 10), painter: painter),
    );
  }
}

Paint getPaint(Color color, [bool isAntiAlias = false]) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..isAntiAlias = isAntiAlias
  ..strokeWidth = 1;

class WindowPlacement {
  final Rect rect;

  final bool isMaximized;

  const WindowPlacement(this.rect, this.isMaximized);

  void applyToWindow() {
    var window = currentWindow;
    if (window == null) return;
    window.bounds = rect.toNative();

    if (!validate(rect)) {
      window.center();
    }

    if (isMaximized) {
      window.maximize();
    }
  }

  Future<void> writeToFile() async {
    var file = File("${App.dataPath}/window_placement");
    await file.writeAsString(
      jsonEncode({
        'width': rect.width,
        'height': rect.height,
        'x': rect.topLeft.dx,
        'y': rect.topLeft.dy,
        'isMaximized': isMaximized,
      }),
    );
  }

  static Future<WindowPlacement> loadFromFile() async {
    try {
      var file = File("${App.dataPath}/window_placement");
      if (!file.existsSync()) {
        return defaultPlacement;
      }
      var json = jsonDecode(await file.readAsString());
      var rect = Rect.fromLTWH(
        json['x'],
        json['y'],
        json['width'],
        json['height'],
      );
      return WindowPlacement(rect, json['isMaximized']);
    } catch (e) {
      return defaultPlacement;
    }
  }

  static Rect? lastValidRect;

  @visibleForTesting
  static Window? Function()? windowProvider;

  @visibleForTesting
  static Future<void> Function(WindowPlacement placement)? writeOverride;

  static Window? get _window => windowProvider?.call() ?? currentWindow;

  static WindowPlacement get current {
    var window = _window;
    var rect = window?.bounds.toRect() ?? defaultPlacement.rect;
    if (validate(rect)) {
      lastValidRect = rect;
    } else {
      rect = lastValidRect ?? defaultPlacement.rect;
    }
    return WindowPlacement(rect, window?.isMaximized ?? false);
  }

  static const defaultPlacement = WindowPlacement(
    Rect.fromLTWH(10, 10, 900, 600),
    false,
  );

  static WindowPlacement cache = defaultPlacement;

  static const _writeDebounce = Duration(milliseconds: 250);

  static Timer? timer;

  static Window? _observedWindow;

  static ListenerId? _listener;

  static void loop() {
    final window = _window;
    if (window == null) return;
    if (identical(window, _observedWindow) && _listener != null) return;
    final oldWindow = _observedWindow;
    final oldListener = _listener;
    if (oldWindow != null && oldListener != null) {
      oldWindow.removeListener(oldListener);
    }
    _observedWindow = window;
    _listener = window.addListener(_onWindowEvent);
    scheduleMicrotask(() {
      if (identical(window, _observedWindow)) unawaited(_refresh());
    });
  }

  static void _onWindowEvent(WindowEvent event) {
    switch (event) {
      case WindowMovedEvent():
      case WindowResizedEvent():
      case WindowMaximizedEvent():
      case WindowRestoredEvent():
        _scheduleWrite();
      case WindowCloseRequestedEvent():
      case WindowClosedEvent():
        // The debounce timer may still be pending when the native window goes
        // away; write synchronously so the last position is not lost.
        flushSync();
      default:
        break;
    }
  }

  static void _scheduleWrite() {
    timer?.cancel();
    timer = Timer(_writeDebounce, () {
      timer = null;
      unawaited(_refresh());
    });
  }

  static bool _changed(WindowPlacement placement) =>
      placement.rect != cache.rect ||
      placement.isMaximized != cache.isMaximized;

  static Future<void> _persist(WindowPlacement placement) {
    final override = writeOverride;
    if (override != null) return override(placement);
    return placement.writeToFile();
  }

  static Future<void> _refresh() async {
    final placement = current;
    if (!_changed(placement)) return;
    cache = placement;
    await _persist(placement);
  }

  static Future<void> flush() async {
    timer?.cancel();
    timer = null;
    if (_observedWindow == null) return;
    await _refresh();
  }

  static void flushSync() {
    timer?.cancel();
    timer = null;
    if (_observedWindow == null) return;
    final placement = current;
    if (!_changed(placement)) return;
    cache = placement;
    final override = writeOverride;
    if (override != null) {
      unawaited(override(placement));
      return;
    }
    try {
      File("${App.dataPath}/window_placement").writeAsStringSync(
        jsonEncode({
          'width': placement.rect.width,
          'height': placement.rect.height,
          'x': placement.rect.topLeft.dx,
          'y': placement.rect.topLeft.dy,
          'isMaximized': placement.isMaximized,
        }),
      );
    } catch (_) {
      // ignore: empty_catches
    }
  }

  @visibleForTesting
  static void stop() {
    timer?.cancel();
    timer = null;
    final window = _observedWindow;
    final listener = _listener;
    if (window != null && listener != null) {
      window.removeListener(listener);
    }
    _observedWindow = null;
    _listener = null;
  }

  static bool validate(Rect rect) {
    return rect.topLeft.dx >= 0 && rect.topLeft.dy >= 0;
  }
}

class VirtualWindowFrame extends StatefulWidget {
  const VirtualWindowFrame({super.key, required this.child});

  final Widget child;

  @override
  State<StatefulWidget> createState() => _VirtualWindowFrameState();
}

class _VirtualWindowFrameState extends State<VirtualWindowFrame> {
  bool _isFocused = true;
  bool _isMaximized = false;
  bool _isFullScreen = false;

  Window? _window;
  ListenerId? _listener;

  @override
  void initState() {
    var window = currentWindow;
    _window = window;
    if (window != null) {
      _isFocused = window.isFocused;
      _isMaximized = window.isMaximized;
      _isFullScreen = window.isFullScreen;
      _listener = window.addListener(_onWindowEvent);
    }
    super.initState();
  }

  @override
  void dispose() {
    var listener = _listener;
    if (listener != null) _window?.removeListener(listener);
    super.dispose();
  }

  void _onWindowEvent(WindowEvent event) {
    switch (event) {
      case WindowFocusedEvent():
        setState(() {
          _isFocused = true;
        });
      case WindowBlurredEvent():
        setState(() {
          _isFocused = false;
        });
      case WindowMaximizedEvent():
        setState(() {
          _isMaximized = true;
        });
      case WindowRestoredEvent():
        var isMaximized = _window?.isMaximized ?? false;
        if (isMaximized != _isMaximized) {
          setState(() {
            _isMaximized = isMaximized;
          });
        }
      case WindowEnteredFullScreenEvent():
        setState(() {
          _isFullScreen = true;
        });
      case WindowExitedFullScreenEvent():
        setState(() {
          _isFullScreen = false;
        });
      default:
        break;
    }
  }

  Widget _buildVirtualWindowFrame(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_isMaximized ? 0 : 8),
        color: Colors.transparent,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.toOpacity(_isFocused ? 0.4 : 0.2),
            blurRadius: 4,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DragToResizeArea(
      enableResizeEdges: (_isMaximized || _isFullScreen) ? [] : null,
      child: Padding(
        padding: EdgeInsets.all(_isMaximized ? 0 : 4),
        child: _buildVirtualWindowFrame(context),
      ),
    );
  }
}

void debug() {
  ComicSourceManager().reload();
}
