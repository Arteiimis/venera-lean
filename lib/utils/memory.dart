import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _GlobalMemoryStatusEx = int Function(Pointer<_MemoryStatusEx>);

final _GlobalMemoryStatusEx _globalMemoryStatusEx =
    DynamicLibrary.open('kernel32.dll').lookupFunction<
      Int32 Function(Pointer<_MemoryStatusEx>),
      _GlobalMemoryStatusEx
    >('GlobalMemoryStatusEx');

int? getFreePhysicalMemorySize() {
  if (!Platform.isWindows) return null;
  final status = calloc<_MemoryStatusEx>();
  try {
    status.ref.length = sizeOf<_MemoryStatusEx>();
    if (_globalMemoryStatusEx(status) == 0) return null;
    return status.ref.freePhysical;
  } finally {
    calloc.free(status);
  }
}

final class _MemoryStatusEx extends Struct {
  @Uint32()
  external int length;

  @Uint32()
  external int memoryLoad;

  @Uint64()
  external int totalPhysical;

  @Uint64()
  external int freePhysical;

  @Uint64()
  external int totalPageFile;

  @Uint64()
  external int freePageFile;

  @Uint64()
  external int totalVirtual;

  @Uint64()
  external int freeVirtual;

  @Uint64()
  external int availableExtendedVirtual;
}
