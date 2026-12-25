part of 'favorites_page.dart';

sealed class FavoritesLocation {
  const FavoritesLocation();

  String get pageKey;
}

final class FavoritesRoot extends FavoritesLocation {
  const FavoritesRoot();

  @override
  String get pageKey => 'root';
}

final class LocalFolderLocation extends FavoritesLocation {
  const LocalFolderLocation(this.folder, {this.initialSearch = false});

  final String folder;

  final bool initialSearch;

  @override
  String get pageKey => 'local:$folder';
}

final class NetworkFolderLocation extends FavoritesLocation {
  const NetworkFolderLocation(
    this.sourceKey, {
    this.subFolderId,
    this.subFolderTitle,
  });

  final String sourceKey;

  final String? subFolderId;

  final String? subFolderTitle;

  @override
  String get pageKey => 'network:$sourceKey:${subFolderId ?? ''}';
}

final class NetworkSearchLocation extends FavoritesLocation {
  const NetworkSearchLocation(
    this.sourceKey, {
    this.folderId,
    this.folderLabel,
    this.folders,
  });

  final String sourceKey;

  final String? folderId;

  final String? folderLabel;

  final Map<String, String>? folders;

  @override
  String get pageKey => 'search:$sourceKey:${folderId ?? ''}';
}

List<FavoriteData> _orderedNetworkFavorites() {
  final available = {
    for (final source in ComicSource.all())
      if (source.favoriteData != null)
        source.favoriteData!.key: source.favoriteData!,
  };
  final result = <FavoriteData>[];
  final settings = appdata.settings['favorites'];
  if (settings is! List) {
    return result;
  }
  final seen = <String>{};
  for (final item in settings) {
    final key = item.toString();
    final data = available[key];
    if (data != null && seen.add(key)) {
      result.add(data);
    }
  }
  return result;
}

List<String> _orderedNetworkFavoriteKeys() => [
  for (final favorite in _orderedNetworkFavorites()) favorite.key,
];

class FavoritesController extends ChangeNotifier {
  FavoritesController({String? initialLocalFolder})
    : standalone = initialLocalFolder != null,
      _stack = [
        if (initialLocalFolder != null) LocalFolderLocation(initialLocalFolder),
      ];

  final bool standalone;

  final List<FavoritesLocation> _stack;

  final List<FavoritesLocation> _inlineStack = [];

  List<FavoritesLocation> get _activeStack =>
      _inlineLayout && !standalone ? _inlineStack : _stack;

  bool _renaming = false;

  bool _disposed = false;

  bool _inlineLayout = false;

  bool _transientNotifyScheduled = false;

  bool Function()? _backHandler;

  bool _transientCanConsume = false;

  List<FavoritesLocation> get stack => List.unmodifiable(_activeStack);

  List<FavoritesLocation> get details => stack;

  FavoritesLocation? get current {
    final stack = _activeStack;
    return stack.isEmpty ? null : stack.last;
  }

  FavoritesLocation? get base {
    final stack = _activeStack;
    return stack.isEmpty ? null : stack.first;
  }

  FavoritesLocation get inlineSelection =>
      _inlineStack.isNotEmpty ? _inlineStack.first : _restoreWideSelection();

  bool get transientCanConsume => _transientCanConsume;

  Widget buildPageLeading(BuildContext context) {
    final detail = DetailPaneScope.maybeOf(context);
    if (detail != null) {
      final onBack = detail.onBack;
      if (onBack == null) return const SizedBox();
      return _backButton(onBack);
    }
    if (standalone) {
      return _backButton(() {
        if (!back()) Navigator.maybePop(context);
      });
    }
    return const SizedBox();
  }

  Widget _backButton(VoidCallback onPressed) {
    return Tooltip(
      message: "Back".tl,
      child: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: onPressed,
      ),
    );
  }

  void select(FavoritesLocation location) {
    final stack = _activeStack;
    final previousKey = stack.isEmpty ? null : stack.last.pageKey;
    stack
      ..clear()
      ..add(location);
    if (previousKey != location.pageKey) {
      _clearBackHandler();
    }
    _saveWideSelection(location);
    notifyListeners();
  }

  void updateInlineLayout(bool inline) {
    if (inline == _inlineLayout) {
      return;
    }
    _inlineLayout = inline;
    // Wide pane selections live on a separate stack so shrinking the window
    // lands on the compact overview instead of the auto-selected pane.
    if (inline) {
      if (!standalone && _stack.isNotEmpty) {
        _inlineStack
          ..clear()
          ..addAll(_stack);
      }
    } else {
      _inlineStack.clear();
    }
  }

  void push(FavoritesLocation location) {
    final stack = _activeStack;
    // Inline layout shows a remembered folder without putting it on the stack;
    // materialize it before pushing so the pushed page still has a parent.
    final materialized = stack.isEmpty && !standalone && _inlineLayout;
    if (materialized) {
      stack.add(inlineSelection);
    }
    if (stack.isNotEmpty && stack.last.pageKey == location.pageKey) {
      if (materialized) {
        _clearBackHandler();
        notifyListeners();
      }
      return;
    }
    stack.add(location);
    _clearBackHandler();
    notifyListeners();
  }

  void replaceCurrent(FavoritesLocation location) {
    final stack = _activeStack;
    if (stack.isEmpty) {
      stack.add(location);
    } else {
      stack[stack.length - 1] = location;
    }
    if (stack.length == 1) {
      _saveWideSelection(location);
    }
    notifyListeners();
  }

  bool back() {
    final handler = _backHandler;
    if (_transientCanConsume && handler != null && handler()) {
      return true;
    }
    final stack = _activeStack;
    if (stack.isNotEmpty) {
      stack.removeLast();
      _clearBackHandler();
      notifyListeners();
      return true;
    }
    return false;
  }

  void resetToBase() {
    final stack = _activeStack;
    if (_inlineLayout && !standalone) {
      if (stack.length <= 1) {
        return;
      }
      stack.removeRange(1, stack.length);
    } else {
      if (stack.isEmpty) {
        return;
      }
      stack.clear();
    }
    _clearBackHandler();
    notifyListeners();
  }

  void removeLocalFolder(String name) {
    final stack = _activeStack;
    final index = stack.indexWhere(
      (e) => e is LocalFolderLocation && e.folder == name,
    );
    if (index < 0) {
      return;
    }
    stack.removeRange(index, stack.length);
    _clearBackHandler();
    notifyListeners();
  }

  void renameLocalFolder(String before, String after) {
    _renaming = true;
    try {
      LocalFavoritesManager().rename(before, after);
    } finally {
      _renaming = false;
    }
    replaceCurrent(LocalFolderLocation(after));
  }

  void normalize() {
    if (_renaming) {
      return;
    }
    final previousTopKey = current?.pageKey;
    if (!_removeInvalid()) {
      return;
    }
    if (current?.pageKey != previousTopKey) {
      _clearBackHandler();
    }
    notifyListeners();
  }

  void rememberInlineSelection() {
    if (standalone) return;
    _writeWideSelection(inlineSelection);
  }

  void bindBackHandler(bool Function() handler, {required bool active}) {
    _backHandler = handler;
    if (_transientCanConsume == active) {
      return;
    }
    _transientCanConsume = active;
    _scheduleTransientNotify();
  }

  void updateBackHandlerActive(bool active) {
    if (_transientCanConsume == active) {
      return;
    }
    _transientCanConsume = active;
    notifyListeners();
  }

  void unbindBackHandler(bool Function() handler) {
    if (identical(_backHandler, handler)) {
      _backHandler = null;
      if (_transientCanConsume) {
        _transientCanConsume = false;
        _scheduleTransientNotify();
      }
    }
  }

  void _scheduleTransientNotify() {
    if (_transientNotifyScheduled) {
      return;
    }
    _transientNotifyScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _transientNotifyScheduled = false;
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _clearBackHandler() {
    _backHandler = null;
    _transientCanConsume = false;
  }

  bool _removeInvalid() {
    final before = _stack.length + _inlineStack.length;
    bool invalid(FavoritesLocation location) => !_isValid(location);
    _stack.removeWhere(invalid);
    _inlineStack.removeWhere(invalid);
    return _stack.length + _inlineStack.length != before;
  }

  bool _isValid(FavoritesLocation location) {
    return switch (location) {
      FavoritesRoot() => true,
      LocalFolderLocation(:final folder) =>
        folder == _localAllFolderLabel ||
            LocalFavoritesManager().existsFolder(folder),
      NetworkFolderLocation(:final sourceKey) =>
        getFavoriteDataOrNull(sourceKey) != null,
      NetworkSearchLocation(:final sourceKey) =>
        getFavoriteDataOrNull(sourceKey) != null,
    };
  }

  FavoritesLocation _restoreWideSelection() {
    final raw = appdata.implicitData['favoritesWideSelection'];
    FavoritesLocation? candidate;
    if (raw is Map) {
      if (raw['type'] == 'local') {
        final folder = raw['folder'];
        if (folder is String) {
          candidate = LocalFolderLocation(folder);
        }
      } else if (raw['type'] == 'network') {
        final source = raw['source'];
        if (source is String) {
          candidate = NetworkFolderLocation(source);
        }
      }
    }
    if (candidate != null && _isValid(candidate)) {
      return candidate;
    }
    return _defaultWideLocation();
  }

  FavoritesLocation _defaultWideLocation() {
    final manager = LocalFavoritesManager();
    if (manager.folderNames.isNotEmpty || manager.totalComics > 0) {
      return const LocalFolderLocation(_localAllFolderLabel);
    }
    final network = _orderedNetworkFavoriteKeys();
    if (network.isNotEmpty) {
      return NetworkFolderLocation(network.first);
    }
    return const LocalFolderLocation(_localAllFolderLabel);
  }

  void _saveWideSelection(FavoritesLocation location) {
    if (standalone || !_inlineLayout) return;
    _writeWideSelection(location);
  }

  void _writeWideSelection(FavoritesLocation location) {
    Map<String, Object?>? data;
    if (location is LocalFolderLocation) {
      data = {'type': 'local', 'folder': location.folder};
    } else if (location is NetworkFolderLocation &&
        location.subFolderId == null) {
      data = {'type': 'network', 'source': location.sourceKey};
    }
    if (data == null) {
      return;
    }
    final existing = appdata.implicitData['favoritesWideSelection'];
    if (existing is Map &&
        existing['type'] == data['type'] &&
        existing['folder'] == data['folder'] &&
        existing['source'] == data['source']) {
      return;
    }
    appdata.implicitData['favoritesWideSelection'] = data;
    appdata.writeImplicitData();
  }
}
