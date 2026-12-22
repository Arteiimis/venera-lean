const int defaultImageCacheLimit = 100 << 20;

int readerImageCacheLimit(int freePhysicalMemory) {
  if (freePhysicalMemory < 1 << 30) {
    return 100 << 20;
  } else if (freePhysicalMemory < 2 << 30) {
    return 200 << 20;
  } else if (freePhysicalMemory < 4 << 30) {
    return 300 << 20;
  }
  return 500 << 20;
}

/// Raises [currentLimit] to the reader budget, never lowers it.
///
/// Lowering `ImageCache.maximumSizeBytes` evicts LRU entries immediately, so
/// resetting to 100 MiB on every reader exit evicted the library covers
/// decoded before entering and forced them to decode again on return. The limit
/// is an upper bound and the cache allocates on demand, so keeping the highest
/// budget used in this session removes the oscillation without reserving RAM.
int readerImageCacheSessionLimit(int currentLimit, int freePhysicalMemory) {
  final target = readerImageCacheLimit(freePhysicalMemory);
  return target > currentLimit ? target : currentLimit;
}
