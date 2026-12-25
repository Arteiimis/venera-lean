part of 'reader.dart';

/// [cancel] must not cancel a shared page or thumbnail download another
/// caller may still consume.
class ReaderPrefetchJob {
  ReaderPrefetchJob({required Future<void> done, this.cancel}) : _done = done;

  final Future<void> _done;

  Future<void> get done => _done;

  final void Function()? cancel;
}

class ReaderPrefetchRequest {
  const ReaderPrefetchRequest({
    required this.key,
    required this.priority,
    required this.start,
  });

  final String key;

  final int priority;

  final ReaderPrefetchJob Function() start;
}

class _PrefetchEntry {
  _PrefetchEntry(this.request, this.order);

  ReaderPrefetchRequest request;

  final int order;

  ReaderPrefetchJob? job;

  bool active = false;

  bool cancelled = false;
}

class _PrefetchLane {
  final entries = <String, _PrefetchEntry>{};

  int active = 0;

  int started = 0;

  int cancelled = 0;

  int nextOrder = 0;
}

/// Separate bounds let a page turn start a download while decoding stays at
/// one, and dropped windows must not wait for in-flight jobs.
class ReaderPrefetchScheduler {
  ReaderPrefetchScheduler({
    this.maxConcurrentDownloads = 2,
    this.maxConcurrentDecodes = 1,
  });

  final int maxConcurrentDownloads;

  final int maxConcurrentDecodes;

  final _downloads = _PrefetchLane();

  final _decodes = _PrefetchLane();

  bool _disposed = false;

  int get activeDownloads => _downloads.active;

  int get activeDecodes => _decodes.active;

  int get startedDownloads => _downloads.started;

  int get startedDecodes => _decodes.started;

  int get cancelledDownloads => _downloads.cancelled;

  int get cancelledDecodes => _decodes.cancelled;

  Set<String> get scheduledDownloadKeys => {
    for (final entry in _downloads.entries.values) entry.request.key,
  };

  Set<String> get scheduledDecodeKeys => {
    for (final entry in _decodes.entries.values) entry.request.key,
  };

  bool contains(String key) =>
      _downloads.entries.containsKey(key) || _decodes.entries.containsKey(key);

  void update({
    List<ReaderPrefetchRequest>? downloads,
    List<ReaderPrefetchRequest>? decodes,
  }) {
    if (_disposed) return;
    if (downloads != null) {
      _updateLane(_downloads, downloads, maxConcurrentDownloads);
    }
    if (decodes != null) {
      _updateLane(_decodes, decodes, maxConcurrentDecodes);
    }
  }

  void _updateLane(
    _PrefetchLane lane,
    List<ReaderPrefetchRequest> desired,
    int maxConcurrent,
  ) {
    final wanted = <String, ReaderPrefetchRequest>{
      for (final request in desired) request.key: request,
    };
    final obsolete = [
      for (final entry in lane.entries.entries)
        if (!wanted.containsKey(entry.key)) entry,
    ];
    for (final pair in obsolete) {
      final entry = pair.value;
      lane.entries.remove(pair.key);
      entry.cancelled = true;
      if (entry.active) {
        entry.job?.cancel?.call();
        lane.active--;
      }
      lane.cancelled++;
    }
    for (final request in wanted.values) {
      final existing = lane.entries[request.key];
      if (existing != null) {
        if (!existing.active) existing.request = request;
      } else {
        lane.entries[request.key] = _PrefetchEntry(request, lane.nextOrder++);
      }
    }
    _pump(lane, maxConcurrent);
  }

  void _pump(_PrefetchLane lane, int maxConcurrent) {
    if (_disposed) return;
    while (lane.active < maxConcurrent) {
      _PrefetchEntry? next;
      for (final entry in lane.entries.values) {
        if (entry.active || entry.cancelled) continue;
        if (next == null ||
            entry.request.priority < next.request.priority ||
            (entry.request.priority == next.request.priority &&
                entry.order < next.order)) {
          next = entry;
        }
      }
      if (next == null) return;
      next.active = true;
      lane.active++;
      ReaderPrefetchJob job;
      try {
        job = next.request.start();
      } catch (_) {
        next.active = false;
        lane.active--;
        next.cancelled = true;
        lane.entries.remove(next.request.key);
        continue;
      }
      next.job = job;
      lane.started++;
      job.done.then<void>(
        (_) => _finish(lane, next!, maxConcurrent),
        onError: (Object _, StackTrace _) =>
            _finish(lane, next!, maxConcurrent),
      );
    }
  }

  void _finish(_PrefetchLane lane, _PrefetchEntry entry, int maxConcurrent) {
    if (_disposed) return;
    if (!identical(lane.entries[entry.request.key], entry)) return;
    if (entry.cancelled) return;
    entry.cancelled = true;
    lane.active--;
    lane.entries.remove(entry.request.key);
    _pump(lane, maxConcurrent);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final lane in [_downloads, _decodes]) {
      for (final entry in lane.entries.values) {
        entry.cancelled = true;
        if (entry.active) {
          entry.job?.cancel?.call();
          lane.active--;
        }
        lane.cancelled++;
      }
      lane.entries.clear();
    }
  }
}

class _ReaderPagePrefetcher {
  _ReaderPagePrefetcher({
    required this.reader,
    required this.context,
    required this.currentPage,
    required this.maxPage,
    required this.pageImageIndices,
  });

  final _ReaderState reader;

  final BuildContext context;

  final int Function() currentPage;

  final int Function() maxPage;

  final List<int> Function(int page) pageImageIndices;

  final scheduler = ReaderPrefetchScheduler(
    maxConcurrentDownloads: 2,
    maxConcurrentDecodes: 1,
  );

  final _completedDownloads = <String>{};

  final _completedDecodes = <String>{};

  int? _lastCenter;

  List<String>? _lastImages;

  bool _refreshScheduled = false;

  bool _suspended = false;

  bool _disposed = false;

  void suspend() {
    if (_disposed || _suspended) return;
    _suspended = true;
    scheduler.update(downloads: const [], decodes: const []);
  }

  void resume() {
    if (_disposed) return;
    _suspended = false;
    updateWindow(force: true);
  }

  void updateWindow({bool force = false}) {
    if (_disposed || _suspended || reader._isScrubbingSlider) {
      return;
    }
    final center = currentPage();
    final images = reader.images;
    if (!force && center == _lastCenter && identical(images, _lastImages)) {
      return;
    }
    _lastCenter = center;
    _lastImages = images;
    _applyWindow(center);
  }

  void _applyWindow(int center) {
    final images = reader.images;
    if (_disposed || _suspended || images == null) return;
    final preload =
        (reader.readerSetting('preloadImageCount') as num?)?.toInt() ?? 0;
    final max = maxPage();
    final windowKeys = <String>{};
    for (var page = center - preload; page <= center + preload; page++) {
      if (page < 1 || page > max) continue;
      for (final index in pageImageIndices(page)) {
        if (index < 0 || index >= images.length) continue;
        windowKeys.add(
          _readerImageProvider(reader, images[index], index + 1).key,
        );
      }
    }
    _completedDownloads.removeWhere((key) => !windowKeys.contains(key));
    _completedDecodes.removeWhere((key) => !windowKeys.contains(key));

    final downloads = <ReaderPrefetchRequest>[];
    final decodes = <ReaderPrefetchRequest>[];
    if (preload > 0) {
      for (var distance = 1; distance <= preload; distance++) {
        for (final offset in [-distance, distance]) {
          final page = center + offset;
          if (page < 1 || page > max) continue;
          final indices = pageImageIndices(page);
          for (var slot = 0; slot < indices.length; slot++) {
            final index = indices[slot];
            if (index < 0 || index >= images.length) continue;
            final imageKey = images[index];
            if (imageKey.startsWith('file://')) continue;
            final provider = _readerImageProvider(reader, imageKey, index + 1);
            final key = provider.key;
            if (_completedDownloads.contains(key)) continue;
            downloads.add(
              ReaderPrefetchRequest(
                key: key,
                priority: distance * 100 + slot,
                start: () => _startDownload(provider),
              ),
            );
          }
        }
      }
    }

    // Only adjacent screens warm up: wider windows would queue decodes behind
    // pages the reader is unlikely to reach next. Network pages must wait
    // until their bytes landed so the warm-up does not duplicate the download.
    for (final (offset, tier) in const [(1, 0), (-1, 1)]) {
      final page = center + offset;
      if (page < 1 || page > max) continue;
      final indices = pageImageIndices(page);
      for (var slot = 0; slot < indices.length; slot++) {
        final index = indices[slot];
        if (index < 0 || index >= images.length) continue;
        final imageKey = images[index];
        final provider = _readerImageProvider(reader, imageKey, index + 1);
        final key = provider.key;
        if (_completedDecodes.contains(key)) continue;
        final local = imageKey.startsWith('file://');
        if (!local && !_completedDownloads.contains(key)) continue;
        decodes.add(
          ReaderPrefetchRequest(
            key: key,
            priority: tier * 100 + slot,
            start: () => _startDecode(provider),
          ),
        );
      }
    }

    scheduler.update(downloads: downloads, decodes: decodes);
  }

  ReaderPrefetchJob _startDownload(ReaderImageProvider provider) {
    final completer = Completer<void>();
    StreamSubscription<ImageDownloadProgress>? subscription;
    var finished = false;
    var cancelled = false;
    void finish() {
      if (finished) return;
      finished = true;
      if (!completer.isCompleted) completer.complete();
    }

    void begin() {
      if (cancelled) {
        finish();
        return;
      }
      subscription =
          ImageDownloader.loadComicImage(
            provider.imageKey,
            provider.sourceKey,
            provider.cid,
            provider.eid,
          ).listen(
            (event) {
              if (cancelled) return;
              final bytes = event.imageBytes;
              if (bytes == null) return;
              subscription?.cancel();
              final key = ReaderImageDimensions.keyFor(provider);
              ReaderImageDimensions.readSizeFromBytes(bytes).then((size) {
                if (size != null && !cancelled) {
                  ReaderImageDimensions.put(key, size);
                }
              });
              if (!cancelled) {
                _completedDownloads.add(provider.key);
                _scheduleRefresh();
              }
              finish();
            },
            onError: (Object _) => finish(),
            onDone: finish,
            cancelOnError: true,
          );
    }

    begin();
    return ReaderPrefetchJob(
      done: completer.future,
      cancel: () {
        if (cancelled) return;
        cancelled = true;
        subscription?.cancel();
        finish();
      },
    );
  }

  ReaderPrefetchJob _startDecode(ReaderImageProvider provider) {
    final completer = Completer<void>();
    var finished = false;
    var cancelled = false;
    ImageStream? stream;
    ImageStreamListener? listener;
    void finish() {
      if (finished) return;
      finished = true;
      if (!completer.isCompleted) completer.complete();
    }

    void release() {
      final target = stream;
      final current = listener;
      if (target == null || current == null) return;
      try {
        target.removeListener(current);
      } catch (_) {
        // ignore: empty_catches
      }
    }

    listener = ImageStreamListener(
      (info, synchronous) {
        if (cancelled) {
          info.dispose();
          return;
        }
        ReaderImageDimensions.put(
          ReaderImageDimensions.keyFor(provider),
          Size(info.image.width.toDouble(), info.image.height.toDouble()),
        );
        if (!cancelled) {
          _completedDecodes.add(provider.key);
          _scheduleRefresh();
        }
        release();
        SchedulerBinding.instance.addPostFrameCallback((_) => info.dispose());
        finish();
      },
      onError: (Object error, StackTrace? stack) {
        if (cancelled) return;
        release();
        _completedDecodes.add(provider.key);
        _scheduleRefresh();
        finish();
      },
    );

    void begin() {
      if (cancelled) {
        finish();
        return;
      }
      stream = provider.resolve(createLocalImageConfiguration(context));
      stream!.addListener(listener!);
    }

    begin();
    return ReaderPrefetchJob(
      done: completer.future,
      cancel: () {
        if (finished) return;
        cancelled = true;
        release();
        finish();
      },
    );
  }

  void _scheduleRefresh() {
    if (_disposed || _refreshScheduled) return;
    _refreshScheduled = true;
    scheduleMicrotask(() {
      _refreshScheduled = false;
      if (_disposed) return;
      final center = currentPage();
      _lastCenter = center;
      _lastImages = reader.images;
      _applyWindow(center);
    });
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    scheduler.dispose();
    _completedDownloads.clear();
    _completedDecodes.clear();
  }
}
