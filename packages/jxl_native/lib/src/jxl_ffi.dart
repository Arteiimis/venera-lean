import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Thrown when libjxl rejects the stream or cannot be loaded.
class JxlDecodeException implements Exception {
  JxlDecodeException(this.message);

  final String message;

  @override
  String toString() => 'JxlDecodeException: $message';
}

/// A decoded frame as interleaved straight RGBA8888.
class JxlImage {
  const JxlImage(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}

/// libjxl prints to stderr on malformed input and the decoder state is per
/// handle, so keep the bindings free of shared mutable state: callers may run
/// [decodeJxl] concurrently from different isolates.
class JxlNative {
  JxlNative._(DynamicLibrary lib)
    : _create = lib.lookupFunction<Pointer<Void> Function(Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>)>('JxlDecoderCreate'),
      _destroy = lib.lookupFunction<Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>('JxlDecoderDestroy'),
      _subscribeEvents = lib
          .lookupFunction<Int32 Function(Pointer<Void>, Int32),
              int Function(Pointer<Void>, int)>('JxlDecoderSubscribeEvents'),
      _setInput = lib.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Uint8>, IntPtr),
          int Function(Pointer<Void>, Pointer<Uint8>, int)>('JxlDecoderSetInput'),
      _closeInput = lib.lookupFunction<Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>('JxlDecoderCloseInput'),
      _processInput = lib.lookupFunction<Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)>('JxlDecoderProcessInput'),
      _getBasicInfo = lib.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Uint8>),
          int Function(Pointer<Void>, Pointer<Uint8>)>('JxlDecoderGetBasicInfo'),
      _imageOutBufferSize = lib.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<_JxlPixelFormat>, Pointer<IntPtr>),
          int Function(Pointer<Void>, Pointer<_JxlPixelFormat>, Pointer<IntPtr>)>(
        'JxlDecoderImageOutBufferSize',
      ),
      _setImageOutBuffer = lib.lookupFunction<
          Int32 Function(
            Pointer<Void>,
            Pointer<_JxlPixelFormat>,
            Pointer<Uint8>,
            IntPtr,
          ),
          int Function(
            Pointer<Void>,
            Pointer<_JxlPixelFormat>,
            Pointer<Uint8>,
            int,
          )
        >('JxlDecoderSetImageOutBuffer');

  final Pointer<Void> Function(Pointer<Void>) _create;
  final void Function(Pointer<Void>) _destroy;
  final int Function(Pointer<Void>, int) _subscribeEvents;
  final int Function(Pointer<Void>, Pointer<Uint8>, int) _setInput;
  final void Function(Pointer<Void>) _closeInput;
  final int Function(Pointer<Void>) _processInput;
  final int Function(Pointer<Void>, Pointer<Uint8>) _getBasicInfo;
  final int Function(Pointer<Void>, Pointer<_JxlPixelFormat>, Pointer<IntPtr>)
  _imageOutBufferSize;
  final int Function(
    Pointer<Void>,
    Pointer<_JxlPixelFormat>,
    Pointer<Uint8>,
    int,
  )
  _setImageOutBuffer;

  static JxlNative? _instance;
  static String? _unavailableReason;
  static DynamicLibrary? _keepAlive;

  /// The loaded bindings, or `null` on platforms without a vendored libjxl.
  static JxlNative? get instance {
    if (_instance != null) return _instance;
    if (_unavailableReason != null) return null;
    try {
      _keepAlive = _openLibrary();
      _instance = JxlNative._(_keepAlive!);
      return _instance;
    } on Object catch (error) {
      _unavailableReason = error.toString();
      return null;
    }
  }

  /// Why [instance] is `null`, for logs and error messages.
  static String? get unavailableReason => _unavailableReason;

  /// Decodes the first frame of a JPEG XL codestream or container.
  JxlImage decode(Uint8List bytes) {
    if (bytes.isEmpty) throw JxlDecodeException('empty input');
    final decoder = _create(nullptr);
    if (decoder == nullptr) {
      throw JxlDecodeException('JxlDecoderCreate returned null');
    }
    Pointer<_JxlPixelFormat>? format;
    Pointer<Uint8>? output;
    Pointer<Uint8>? input;
    try {
      _check(
        _subscribeEvents(decoder, _eventBasicInfo | _eventFullImage),
        'subscribe events',
      );
      input = calloc<Uint8>(bytes.length);
      input.asTypedList(bytes.length).setAll(0, bytes);
      _check(_setInput(decoder, input, bytes.length), 'set input');
      _closeInput(decoder);

      var width = 0;
      var height = 0;
      while (true) {
        final status = _processInput(decoder);
        switch (status) {
          case _eventBasicInfo:
            final info = calloc<Uint8>(_basicInfoBytes);
            try {
              _check(_getBasicInfo(decoder, info), 'basic info');
              final fields = info.cast<Uint32>();
              width = fields[1];
              height = fields[2];
            } finally {
              calloc.free(info);
            }
            if (width <= 0 || height <= 0) {
              throw JxlDecodeException('invalid dimensions ${width}x$height');
            }
            format = calloc<_JxlPixelFormat>();
            format.ref
              ..numChannels = 4
              ..dataType = _typeUint8
              ..endianness = _nativeEndian
              ..align = 0;
            final sizePointer = calloc<IntPtr>();
            try {
              _check(
                _imageOutBufferSize(decoder, format, sizePointer),
                'output buffer size',
              );
              final size = sizePointer.value;
              if (size != width * height * 4) {
                throw JxlDecodeException(
                  'unexpected buffer size $size for ${width}x$height RGBA',
                );
              }
              output = calloc<Uint8>(size);
              _check(
                _setImageOutBuffer(decoder, format, output, size),
                'set output buffer',
              );
            } finally {
              calloc.free(sizePointer);
            }
          case _statusNeedImageOutBuffer:
            // The buffer is already registered at JXL_DEC_BASIC_INFO.
            continue;
          case _eventFullImage || _statusSuccess:
            if (output == null) {
              throw JxlDecodeException('no pixel buffer produced');
            }
            return JxlImage(
              width,
              height,
              Uint8List.fromList(output.asTypedList(width * height * 4)),
            );
          case _statusNeedMoreInput:
            throw JxlDecodeException('truncated codestream');
          case _eventColorEncoding:
          case _eventFrame:
            continue;
          default:
            throw JxlDecodeException('decoder status $status');
        }
      }
    } finally {
      _destroy(decoder);
      if (input != null) calloc.free(input);
      if (output != null) calloc.free(output);
      if (format != null) calloc.free(format);
    }
  }

  void _check(int status, String step) {
    if (status == _statusSuccess) return;
    throw JxlDecodeException('$step failed with status $status');
  }
}

/// `JxlDecoderStatus` values that are not events.
const int _statusSuccess = 0;
const int _statusNeedMoreInput = 2;
const int _statusNeedImageOutBuffer = 5;

/// `JxlDecoderStatus` event bits passed to `JxlDecoderSubscribeEvents`.
const int _eventBasicInfo = 0x40;
const int _eventColorEncoding = 0x100;
const int _eventFrame = 0x400;
const int _eventFullImage = 0x1000;

/// `JxlDataType` / `JxlEndianness` values used for the output buffer.
const int _typeUint8 = 2;
const int _nativeEndian = 0;

/// `sizeof(JxlBasicInfo)` is 132 in libjxl 0.13; the extra room keeps a future
/// field addition from turning a version bump into a heap overflow.
const int _basicInfoBytes = 512;

final class _JxlPixelFormat extends Struct {
  @Uint32()
  external int numChannels;

  @Int32()
  external int dataType;

  @Int32()
  external int endianness;

  @Size()
  external int align;
}

DynamicLibrary _openLibrary() {
  final directories = _candidateDirectories();
  for (final directory in directories) {
    final library = _join(directory, _libraryName);
    if (!File(library).existsSync()) continue;
    // jxl.dll imports these by name; loading them first pins them to the same
    // directory so Windows does not need it on PATH.
    for (final dependency in _dependencies) {
      final path = _join(directory, dependency);
      if (File(path).existsSync()) DynamicLibrary.open(path);
    }
    return DynamicLibrary.open(library);
  }
  throw JxlDecodeException(
    'libjxl not found for ${Platform.operatingSystem} '
    '(searched ${directories.length} paths)',
  );
}

const String _libraryName = 'jxl.dll';
const List<String> _dependencies = [
  'brotlicommon.dll',
  'brotlidec.dll',
  'brotlienc.dll',
  'jxl_cms.dll',
];

List<String> _candidateDirectories() {
  final directories = <String>[];
  final override = Platform.environment['JXL_NATIVE_DIR'];
  if (override != null && override.isNotEmpty) directories.add(override);
  final executableDirectory = File(Platform.resolvedExecutable).parent.path;
  directories
    ..add(executableDirectory)
    ..add(_join(executableDirectory, 'native_assets'))
    ..add(_join(_join(executableDirectory, 'native_assets'), 'windows'));
  // Tests and `dart run` execute from the repository, where the vendored copy
  // is the only one available.
  var directory = Directory.current.path;
  for (var depth = 0; depth < 8; depth++) {
    directories.add(
      _join(
        _join(_join(_join(directory, 'packages'), 'jxl_native'), 'native'),
        'windows-x64',
      ),
    );
    final parent = Directory(directory).parent.path;
    if (parent == directory) break;
    directory = parent;
  }
  return directories;
}

String _join(String left, String right) =>
    left.endsWith(Platform.pathSeparator)
    ? '$left$right'
    : '$left${Platform.pathSeparator}$right';
