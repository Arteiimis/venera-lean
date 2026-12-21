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
        initialLocalFolder != null
            ? LocalFolderLocation(initialLocalFolder)
            : const FavoritesRoot(),
      ];

  final bool standalone;

  final List<FavoritesLocation> _stack;

  bool _wide = false;

  bool _laidOut = false;

  bool _renaming = false;

  bool _disposed = false;

  bool _transientNotifyScheduled = false;

  bool Function()? _backHandler;

  bool _transientCanConsume = false;

  bool get wide => _wide;

  bool get canGoBack => _stack.length > 1;

  FavoritesLocation get current => _stack.last;

  FavoritesLocation get base => _stack.first;

  List<FavoritesLocation> get locations => List.unmodifiable(_stack);

  bool get transientCanConsume => _transientCanConsume;

  Widget buildLeading() {
    if (_wide && canGoBack) {
      return _backButton(back);
    }
    return const SizedBox();
  }

  Widget buildPageLeading(BuildContext context) {
    if (_wide) {
      return buildLeading();
    }
    return _backButton(() {
      if (!back() && standalone) {
        Navigator.maybePop(context);
      }
    });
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

  void setWide(bool value) {
    if (standalone) {
      value = false;
    }
    if (_laidOut) {
      if (_wide == value) {
        return;
      }
    } else {
      _laidOut = true;
      if (!value) {
        _wide = false;
        return;
      }
    }
    _wide = value;
    if (value) {
      if (_stack.first is FavoritesRoot) {
        _stack.removeAt(0);
      }
      _removeInvalid();
      if (_stack.isEmpty) {
        _stack.add(_restoreWideSelection());
      }
      _scheduleWideSelectionSave(_stack.first);
    } else if (_stack.first is! FavoritesRoot) {
      _stack.insert(0, const FavoritesRoot());
    }
  }

  void select(FavoritesLocation location) {
    if (!_wide) {
      push(location);
      return;
    }
    _stack
      ..clear()
      ..add(location);
    _saveWideSelection(location);
    notifyListeners();
  }

  void push(FavoritesLocation location) {
    if (current.pageKey == location.pageKey) {
      return;
    }
    _stack.add(location);
    _clearBackHandler();
    notifyListeners();
  }

  void replaceCurrent(FavoritesLocation location) {
    _stack[_stack.length - 1] = location;
    if (_wide && _stack.length == 1) {
      _saveWideSelection(location);
    }
    notifyListeners();
  }

  bool back() {
    final handler = _backHandler;
    if (_transientCanConsume && handler != null && handler()) {
      return true;
    }
    if (_stack.length > 1) {
      _stack.removeLast();
      _clearBackHandler();
      notifyListeners();
      return true;
    }
    return false;
  }

  void resetToBase() {
    if (_stack.length <= 1) {
      return;
    }
    _stack.removeRange(1, _stack.length);
    _clearBackHandler();
    notifyListeners();
  }

  void removeLocalFolder(String name) {
    final index = _stack.indexWhere(
      (e) => e is LocalFolderLocation && e.folder == name,
    );
    if (index < 0) {
      return;
    }
    _stack.removeRange(index, _stack.length);
    if (_stack.isEmpty) {
      _stack.add(standalone ? const FavoritesRoot() : _defaultWideLocation());
      if (_wide) {
        _saveWideSelection(_stack.first);
      }
    }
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
    final previousTopKey = _stack.isEmpty ? null : _stack.last.pageKey;
    if (!_removeInvalid()) {
      return;
    }
    if (_stack.isEmpty) {
      _stack.add(_wide ? _defaultWideLocation() : const FavoritesRoot());
    }
    if (_wide) {
      _saveWideSelection(_stack.first);
    }
    if (_stack.isEmpty || _stack.last.pageKey != previousTopKey) {
      _clearBackHandler();
    }
    notifyListeners();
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
    final before = _stack.length;
    _stack.removeWhere((location) => !_isValid(location));
    return _stack.length != before;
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
    if (!_wide || standalone) {
      return;
    }
    _writeWideSelection(location);
  }

  void _scheduleWideSelectionSave(FavoritesLocation location) {
    if (!_wide || standalone) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && _wide && !standalone) {
        _writeWideSelection(location);
      }
    });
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
    appdata.implicitData['favoritesWideSelection'] = data;
    appdata.writeImplicitData();
  }
}
