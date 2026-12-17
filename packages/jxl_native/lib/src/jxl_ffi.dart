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

/// Thrown when libjxl cannot encode the supplied pixels.
class JxlEncodeException implements Exception {
  JxlEncodeException(this.message);

  final String message;

  @override
  String toString() => 'JxlEncodeException: $message';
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
  JxlNative._(DynamicLibrary lib, DynamicLibrary? threads)
    : _threads = threads,
      _create = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('JxlDecoderCreate'),
      _destroy = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('JxlDecoderDestroy'),
      _subscribeEvents = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Int32),
            int Function(Pointer<Void>, int)
          >('JxlDecoderSubscribeEvents'),
      _setInput = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Uint8>, IntPtr),
            int Function(Pointer<Void>, Pointer<Uint8>, int)
          >('JxlDecoderSetInput'),
      _closeInput = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('JxlDecoderCloseInput'),
      _processInput = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('JxlDecoderProcessInput'),
      _getBasicInfo = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Uint8>),
            int Function(Pointer<Void>, Pointer<Uint8>)
          >('JxlDecoderGetBasicInfo'),
      _imageOutBufferSize = lib
          .lookupFunction<
            Int32 Function(
              Pointer<Void>,
              Pointer<_JxlPixelFormat>,
              Pointer<IntPtr>,
            ),
            int Function(
              Pointer<Void>,
              Pointer<_JxlPixelFormat>,
              Pointer<IntPtr>,
            )
          >('JxlDecoderImageOutBufferSize'),
      _setImageOutBuffer = lib
          .lookupFunction<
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
          >('JxlDecoderSetImageOutBuffer'),
      _encCreate = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('JxlEncoderCreate'),
      _encDestroy = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('JxlEncoderDestroy'),
      _encSetParallelRunner = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Void>, Pointer<Void>),
            int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
          >('JxlEncoderSetParallelRunner'),
      _encFrameSettingsCreate = lib
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
          >('JxlEncoderFrameSettingsCreate'),
      _encFrameSettingsSetOption = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Int32, IntPtr),
            int Function(Pointer<Void>, int, int)
          >('JxlEncoderFrameSettingsSetOption'),
      _encSetFrameDistance = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Float),
            int Function(Pointer<Void>, double)
          >('JxlEncoderSetFrameDistance'),
      _encSetFrameLossless = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Int32),
            int Function(Pointer<Void>, int)
          >('JxlEncoderSetFrameLossless'),
      _encInitBasicInfo = lib
          .lookupFunction<
            Void Function(Pointer<Uint8>),
            void Function(Pointer<Uint8>)
          >('JxlEncoderInitBasicInfo'),
      _encSetBasicInfo = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Uint8>),
            int Function(Pointer<Void>, Pointer<Uint8>)
          >('JxlEncoderSetBasicInfo'),
      _encSetColorEncoding = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Uint8>),
            int Function(Pointer<Void>, Pointer<Uint8>)
          >('JxlEncoderSetColorEncoding'),
      _colorSetToSrgb = lib
          .lookupFunction<
            Void Function(Pointer<Uint8>, Int32),
            void Function(Pointer<Uint8>, int)
          >('JxlColorEncodingSetToSRGB'),
      _encInitFrameHeader = lib
          .lookupFunction<
            Void Function(Pointer<Uint8>),
            void Function(Pointer<Uint8>)
          >('JxlEncoderInitFrameHeader'),
      _encSetFrameHeader = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Uint8>),
            int Function(Pointer<Void>, Pointer<Uint8>)
          >('JxlEncoderSetFrameHeader'),
      _encAddImageFrame = lib
          .lookupFunction<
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
          >('JxlEncoderAddImageFrame'),
      _encCloseInput = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('JxlEncoderCloseInput'),
      _encProcessOutput = lib
          .lookupFunction<
            Int32 Function(
              Pointer<Void>,
              Pointer<Pointer<Uint8>>,
              Pointer<IntPtr>,
            ),
            int Function(
              Pointer<Void>,
              Pointer<Pointer<Uint8>>,
              Pointer<IntPtr>,
            )
          >('JxlEncoderProcessOutput');

  final DynamicLibrary? _threads;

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
  final Pointer<Void> Function(Pointer<Void>) _encCreate;
  final void Function(Pointer<Void>) _encDestroy;
  final int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
  _encSetParallelRunner;
  final Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
  _encFrameSettingsCreate;
  final int Function(Pointer<Void>, int, int) _encFrameSettingsSetOption;
  final int Function(Pointer<Void>, double) _encSetFrameDistance;
  final int Function(Pointer<Void>, int) _encSetFrameLossless;
  final void Function(Pointer<Uint8>) _encInitBasicInfo;
  final int Function(Pointer<Void>, Pointer<Uint8>) _encSetBasicInfo;
  final int Function(Pointer<Void>, Pointer<Uint8>) _encSetColorEncoding;
  final void Function(Pointer<Uint8>, int) _colorSetToSrgb;
  final void Function(Pointer<Uint8>) _encInitFrameHeader;
  final int Function(Pointer<Void>, Pointer<Uint8>) _encSetFrameHeader;
  final int Function(
    Pointer<Void>,
    Pointer<_JxlPixelFormat>,
    Pointer<Uint8>,
    int,
  )
  _encAddImageFrame;
  final void Function(Pointer<Void>) _encCloseInput;
  final int Function(Pointer<Void>, Pointer<Pointer<Uint8>>, Pointer<IntPtr>)
  _encProcessOutput;

  Pointer<Void> Function(Pointer<Void>, int)? _runnerCreate;
  void Function(Pointer<Void>)? _runnerDestroy;
  Pointer<NativeFunction<_ParallelRunnerNative>>? _runnerFunction;
  int Function()? _runnerDefaultThreads;

  static JxlNative? _instance;
  static String? _unavailableReason;
  static final List<DynamicLibrary> _handles = [];

  /// The loaded bindings, or `null` on platforms without a vendored libjxl.
  static JxlNative? get instance {
    if (_instance != null) return _instance;
    if (_unavailableReason != null) return null;
    try {
      final libraries = _openLibraries();
      _handles
        ..add(libraries.$1)
        ..add(libraries.$2 ?? libraries.$1);
      final native = JxlNative._(libraries.$1, libraries.$2);
      native._bindThreads();
      _instance = native;
      return _instance;
    } on Object catch (error) {
      _unavailableReason = error.toString();
      return null;
    }
  }

  void _bindThreads() {
    final threads = _threads;
    if (threads == null) return;
    try {
      _runnerCreate = threads
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>, IntPtr),
            Pointer<Void> Function(Pointer<Void>, int)
          >('JxlThreadParallelRunnerCreate');
      _runnerDestroy = threads
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('JxlThreadParallelRunnerDestroy');
      _runnerDefaultThreads = threads
          .lookupFunction<IntPtr Function(), int Function()>(
            'JxlThreadParallelRunnerDefaultNumWorkerThreads',
          );
      _runnerFunction = threads.lookup<NativeFunction<_ParallelRunnerNative>>(
        'JxlThreadParallelRunner',
      );
    } on Object {
      // A libjxl built without threads still encodes on one core.
      _runnerCreate = null;
      _runnerDestroy = null;
      _runnerFunction = null;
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

  /// Encodes interleaved straight RGBA8888 pixels as a JPEG XL codestream.
  ///
  /// [distance] is the butteraugli distance target; `1.0` is visually close
  /// to the source while staying much smaller. Zero selects the lossless
  /// modular path. Computation runs on libjxl's thread pool unless the
  /// platform build lacks it.
  Uint8List encode(
    Uint8List rgba,
    int width,
    int height, {
    double distance = 1.0,
    int effort = 7,
    int decodingSpeed = 0,
    int threads = 0,
  }) {
    if (width <= 0 || height <= 0) {
      throw JxlEncodeException('invalid dimensions ${width}x$height');
    }
    if (rgba.length != width * height * 4) {
      throw JxlEncodeException(
        'expected ${width * height * 4} bytes for ${width}x$height RGBA, '
        'got ${rgba.length}',
      );
    }
    final encoder = _encCreate(nullptr);
    if (encoder == nullptr) {
      throw JxlEncodeException('JxlEncoderCreate returned null');
    }
    Pointer<Void> runner = nullptr;
    Pointer<Uint8>? pixels;
    Pointer<Uint8>? info;
    Pointer<Uint8>? color;
    Pointer<Uint8>? header;
    Pointer<_JxlPixelFormat>? format;
    Pointer<Uint8>? output;
    Pointer<Pointer<Uint8>>? nextOut;
    Pointer<IntPtr>? availOut;
    try {
      final create = _runnerCreate;
      final runnerFn = _runnerFunction;
      if (create != null && runnerFn != null) {
        final workers = threads > 0
            ? threads
            : (_runnerDefaultThreads?.call() ?? 0);
        if (workers > 0) {
          runner = create(nullptr, workers.clamp(1, 8));
          if (runner != nullptr) {
            _checkEncode(
              _encSetParallelRunner(encoder, runnerFn.cast<Void>(), runner),
              'set parallel runner',
            );
          }
        }
      }
      final settings = _encFrameSettingsCreate(encoder, nullptr);
      if (settings == nullptr) {
        throw JxlEncodeException('JxlEncoderFrameSettingsCreate returned null');
      }
      _checkEncode(
        _encFrameSettingsSetOption(settings, _optionEffort, effort),
        'effort',
      );
      _checkEncode(
        _encFrameSettingsSetOption(
          settings,
          _optionDecodingSpeed,
          decodingSpeed,
        ),
        'decoding speed',
      );
      final lossless = distance <= 0;
      _checkEncode(
        _encSetFrameDistance(settings, lossless ? 0.0 : distance),
        'frame distance',
      );
      if (lossless) {
        _checkEncode(_encSetFrameLossless(settings, 1), 'lossless');
      }

      info = calloc<Uint8>(_basicInfoBytes);
      _encInitBasicInfo(info);
      final fields = info.cast<Uint32>();
      fields[_indexXsize] = width;
      fields[_indexYsize] = height;
      fields[_indexBitsPerSample] = 8;
      fields[_indexUsesOriginalProfile] = lossless ? 1 : 0;
      fields[_indexColorChannels] = 3;
      fields[_indexExtraChannels] = 1;
      fields[_indexAlphaBits] = 8;
      fields[_indexAlphaExponentBits] = 0;
      fields[_indexAlphaPremultiplied] = 0;
      _checkEncode(_encSetBasicInfo(encoder, info), 'basic info');

      color = calloc<Uint8>(_colorEncodingBytes);
      _colorSetToSrgb(color, 0);
      _checkEncode(_encSetColorEncoding(encoder, color), 'color encoding');

      header = calloc<Uint8>(_frameHeaderBytes);
      _encInitFrameHeader(header);
      _checkEncode(_encSetFrameHeader(settings, header), 'frame header');

      format = calloc<_JxlPixelFormat>();
      format.ref
        ..numChannels = 4
        ..dataType = _typeUint8
        ..endianness = _nativeEndian
        ..align = 0;
      pixels = calloc<Uint8>(rgba.length);
      pixels.asTypedList(rgba.length).setAll(0, rgba);
      _checkEncode(
        _encAddImageFrame(settings, format, pixels, rgba.length),
        'add image frame',
      );
      _encCloseInput(encoder);

      output = calloc<Uint8>(_outputChunk);
      nextOut = calloc<Pointer<Uint8>>();
      availOut = calloc<IntPtr>();
      final builder = BytesBuilder(copy: false);
      while (true) {
        nextOut.value = output;
        availOut.value = _outputChunk;
        final status = _encProcessOutput(encoder, nextOut, availOut);
        final produced = _outputChunk - availOut.value;
        if (produced > 0) {
          builder.add(Uint8List.fromList(output.asTypedList(produced)));
        }
        if (status == _statusSuccess) break;
        if (status == _encNeedMoreOutput) continue;
        throw JxlEncodeException('encoder status $status');
      }
      final encoded = builder.takeBytes();
      if (encoded.isEmpty) {
        throw JxlEncodeException('encoder produced no output');
      }
      return encoded;
    } finally {
      if (runner != nullptr) _runnerDestroy?.call(runner);
      _encDestroy(encoder);
      if (pixels != null) calloc.free(pixels);
      if (info != null) calloc.free(info);
      if (color != null) calloc.free(color);
      if (header != null) calloc.free(header);
      if (format != null) calloc.free(format);
      if (output != null) calloc.free(output);
      if (nextOut != null) calloc.free(nextOut);
      if (availOut != null) calloc.free(availOut);
    }
  }

  void _checkEncode(int status, String step) {
    if (status == _statusSuccess) return;
    throw JxlEncodeException('$step failed with status $status');
  }
}

/// A `JxlParallelRunner` callback passed to `JxlEncoderSetParallelRunner`.
typedef _ParallelRunnerNative =
    Int32 Function(
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      Uint32,
      Uint32,
    );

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

/// `JxlEncoderFrameSettingId` values used by [JxlNative.encode].
const int _optionEffort = 0;
const int _optionDecodingSpeed = 1;
const int _encNeedMoreOutput = 2;

/// Field indices of `JxlBasicInfo` viewed as 32-bit words. The header gives
/// `sizeof` 204 in libjxl 0.13; the buffer is oversized so a new field cannot
/// turn a version bump into a heap overflow.
const int _indexXsize = 1;
const int _indexYsize = 2;
const int _indexBitsPerSample = 3;
const int _indexUsesOriginalProfile = 9;
const int _indexColorChannels = 13;
const int _indexExtraChannels = 14;
const int _indexAlphaBits = 15;
const int _indexAlphaExponentBits = 16;
const int _indexAlphaPremultiplied = 17;

const int _colorEncodingBytes = 128;
const int _frameHeaderBytes = 256;
const int _outputChunk = 64 * 1024;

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

DynamicLibrary? _threadsLibrary;

(DynamicLibrary, DynamicLibrary?) _openLibraries() {
  if (Platform.isAndroid) {
    for (final dependency in _androidDependencies) {
      DynamicLibrary.open(dependency);
    }
    return (
      DynamicLibrary.open(_androidLibraryName),
      DynamicLibrary.open('libjxl_threads.so'),
    );
  }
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
    final threads = _join(directory, 'jxl_threads.dll');
    if (File(threads).existsSync()) {
      _threadsLibrary = DynamicLibrary.open(threads);
    }
    return (DynamicLibrary.open(library), _threadsLibrary);
  }
  throw JxlDecodeException(
    'libjxl not found for ${Platform.operatingSystem} '
    '(searched ${directories.length} paths)',
  );
}

const String _libraryName = 'jxl.dll';
const String _androidLibraryName = 'libjxl.so';
const List<String> _dependencies = [
  'brotlicommon.dll',
  'brotlidec.dll',
  'brotlienc.dll',
  'jxl_cms.dll',
  'jxl_threads.dll',
];
const List<String> _androidDependencies = [
  'libbrotlicommon.so',
  'libbrotlidec.so',
  'libbrotlienc.so',
  'libjxl_cms.so',
  'libjxl_threads.so',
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

String _join(String left, String right) => left.endsWith(Platform.pathSeparator)
    ? '$left$right'
    : '$left${Platform.pathSeparator}$right';
