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
  const JxlImage(this.width, this.height, this.rgba, {this.hasAlpha = true});

  final int width;
  final int height;
  final Uint8List rgba;
  final bool hasAlpha;
}

/// One frame of a JPEG XL still.
class JxlDecodedFrame {
  const JxlDecodedFrame(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}

/// A decoded frame that stays valid only until its decoder is disposed.
///
/// Its [rgba] view points into native memory; copy it before the decoder is
/// disposed.
class JxlFrameView {
  const JxlFrameView(this.width, this.height, this.rgba);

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
      _decSetParallelRunner = lib
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Void>, Pointer<Void>),
            int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
          >('JxlDecoderSetParallelRunner'),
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
  final int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
  _decSetParallelRunner;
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
  Pointer<Void> _runner = nullptr;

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

  Pointer<Void> _acquireRunner(int threads) {
    if (_runner != nullptr) return _runner;
    final create = _runnerCreate;
    if (create == null || _runnerFunction == null) return nullptr;
    final workers = threads > 0
        ? threads
        : (_runnerDefaultThreads?.call() ?? 0);
    if (workers <= 0) return nullptr;
    final runner = create(nullptr, workers.clamp(1, 16));
    if (runner != nullptr) _runner = runner;
    return _runner;
  }

  /// Destroys the worker threads of the shared runner; only call once no
  /// encoder or decoder of this isolate is using it any more.
  void releaseResources() {
    final runner = _runner;
    if (runner != nullptr) {
      _runnerDestroy?.call(runner);
      _runner = nullptr;
    }
  }

  /// Why [instance] is `null`, for logs and error messages.
  static String? get unavailableReason => _unavailableReason;

  /// Decodes the first frame of a JPEG XL codestream or container.
  JxlImage decode(Uint8List bytes) {
    final decoder = openFrameDecoder(bytes);
    try {
      final frame = decoder.nextFrame();
      if (frame == null) {
        throw JxlDecodeException('no frame in input');
      }
      return JxlImage(
        frame.width,
        frame.height,
        frame.rgba,
        hasAlpha: decoder.hasAlpha,
      );
    } finally {
      decoder.dispose();
    }
  }

  JxlFrameDecoder openFrameDecoder(Uint8List bytes) {
    return JxlFrameDecoder._(this, bytes);
  }

  JxlEncoderSession openEncoder({
    required int width,
    required int height,
    double distance = 1.0,
    int effort = 7,
    int decodingSpeed = 0,
    int threads = 0,
  }) {
    return JxlEncoderSession._(
      this,
      width: width,
      height: height,
      distance: distance,
      effort: effort,
      decodingSpeed: decodingSpeed,
      threads: threads,
    );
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
    final session = openEncoder(
      width: width,
      height: height,
      distance: distance,
      effort: effort,
      decodingSpeed: decodingSpeed,
      threads: threads,
    );
    try {
      session.addFrame(rgba);
      return session.finish();
    } finally {
      session.dispose();
    }
  }

  void _checkEncode(int status, String step) {
    if (status == _statusSuccess) return;
    throw JxlEncodeException('$step failed with status $status');
  }
}

/// An open libjxl encoder that accepts one image frame.
///
/// Buffers are owned by the session; call [dispose] in a `finally` block.
class JxlEncoderSession {
  JxlEncoderSession._(
    this._native, {
    required int width,
    required int height,
    required double distance,
    required int effort,
    required int decodingSpeed,
    required int threads,
  }) : _width = width,
       _height = height,
       _size = width * height * 4 {
    if (width <= 0 || height <= 0) {
      throw JxlEncodeException('invalid dimensions ${width}x$height');
    }
    final encoder = _native._encCreate(nullptr);
    if (encoder == nullptr) {
      throw JxlEncodeException('JxlEncoderCreate returned null');
    }
    _encoder = encoder;
    try {
      final runner = _native._acquireRunner(threads);
      final runnerFn = _native._runnerFunction;
      if (runner != nullptr && runnerFn != null) {
        _native._checkEncode(
          _native._encSetParallelRunner(encoder, runnerFn.cast<Void>(), runner),
          'set parallel runner',
        );
      }
      final settings = _native._encFrameSettingsCreate(encoder, nullptr);
      if (settings == nullptr) {
        throw JxlEncodeException('JxlEncoderFrameSettingsCreate returned null');
      }
      _settings = settings;
      _native._checkEncode(
        _native._encFrameSettingsSetOption(settings, _optionEffort, effort),
        'effort',
      );
      _native._checkEncode(
        _native._encFrameSettingsSetOption(
          settings,
          _optionDecodingSpeed,
          decodingSpeed,
        ),
        'decoding speed',
      );
      final lossless = distance <= 0;
      _native._checkEncode(
        _native._encSetFrameDistance(settings, lossless ? 0.0 : distance),
        'frame distance',
      );
      if (lossless) {
        _native._checkEncode(
          _native._encSetFrameLossless(settings, 1),
          'lossless',
        );
      }

      final info = calloc<Uint8>(_basicInfoBytes);
      _info = info;
      _native._encInitBasicInfo(info);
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
      _native._checkEncode(
        _native._encSetBasicInfo(encoder, info),
        'basic info',
      );

      final color = calloc<Uint8>(_colorEncodingBytes);
      _color = color;
      _native._colorSetToSrgb(color, 0);
      _native._checkEncode(
        _native._encSetColorEncoding(encoder, color),
        'color encoding',
      );

      _header = calloc<Uint8>(_frameHeaderBytes);
      final format = calloc<_JxlPixelFormat>();
      _format = format;
      format.ref
        ..numChannels = 4
        ..dataType = _typeUint8
        ..endianness = _nativeEndian
        ..align = 0;
      _pixels = calloc<Uint8>(_size);
      _output = calloc<Uint8>(_outputChunk);
      _nextOut = calloc<Pointer<Uint8>>();
      _availOut = calloc<IntPtr>();
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  final JxlNative _native;
  final int _width;
  final int _height;
  final int _size;
  Pointer<Void>? _encoder;
  Pointer<Void>? _settings;
  Pointer<Uint8>? _pixels;
  Pointer<Uint8>? _info;
  Pointer<Uint8>? _color;
  Pointer<Uint8>? _header;
  Pointer<_JxlPixelFormat>? _format;
  Pointer<Uint8>? _output;
  Pointer<Pointer<Uint8>>? _nextOut;
  Pointer<IntPtr>? _availOut;
  bool _finished = false;
  bool _disposed = false;

  int get width => _width;
  int get height => _height;

  /// Adds the frame pixels to the encoder.
  void addFrame(Uint8List rgba) {
    if (_disposed || _finished || _encoder == null) {
      throw StateError('JXL encoder session is closed');
    }
    if (rgba.length != _size) {
      throw JxlEncodeException(
        'expected $_size bytes for ${_width}x$_height RGBA, got ${rgba.length}',
      );
    }
    final header = _header!;
    _native._encInitFrameHeader(header);
    _native._checkEncode(
      _native._encSetFrameHeader(_settings!, header),
      'frame header',
    );
    _pixels!.asTypedList(_size).setAll(0, rgba);
    _native._checkEncode(
      _native._encAddImageFrame(_settings!, _format!, _pixels!, _size),
      'add image frame',
    );
  }

  /// Closes the frame stream and drains the encoded codestream.
  Uint8List finish() {
    if (_disposed || _encoder == null) {
      throw StateError('JXL encoder session is closed');
    }
    if (_finished) {
      throw StateError('JXL encoder session is already finished');
    }
    _finished = true;
    final encoder = _encoder!;
    _native._encCloseInput(encoder);
    final builder = BytesBuilder(copy: false);
    final output = _output!;
    final nextOut = _nextOut!;
    final availOut = _availOut!;
    while (true) {
      nextOut.value = output;
      availOut.value = _outputChunk;
      final status = _native._encProcessOutput(encoder, nextOut, availOut);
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
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final encoder = _encoder;
    _encoder = null;
    _settings = null;
    if (encoder != null) {
      _native._encDestroy(encoder);
    }
    final pixels = _pixels;
    _pixels = null;
    if (pixels != null) calloc.free(pixels);
    final info = _info;
    _info = null;
    if (info != null) calloc.free(info);
    final color = _color;
    _color = null;
    if (color != null) calloc.free(color);
    final header = _header;
    _header = null;
    if (header != null) calloc.free(header);
    final format = _format;
    _format = null;
    if (format != null) calloc.free(format);
    final output = _output;
    _output = null;
    if (output != null) calloc.free(output);
    final nextOut = _nextOut;
    _nextOut = null;
    if (nextOut != null) calloc.free(nextOut);
    final availOut = _availOut;
    _availOut = null;
    if (availOut != null) calloc.free(availOut);
  }
}

/// Streaming decoder for a JPEG XL codestream or container.
class JxlFrameDecoder {
  JxlFrameDecoder._(this._native, Uint8List bytes) {
    if (bytes.isEmpty) throw JxlDecodeException('empty input');
    final decoder = _native._create(nullptr);
    if (decoder == nullptr) {
      throw JxlDecodeException('JxlDecoderCreate returned null');
    }
    _decoder = decoder;
    try {
      _native._check(
        _native._subscribeEvents(
          decoder,
          _eventBasicInfo | _eventColorEncoding | _eventFullImage,
        ),
        'subscribe events',
      );
      final runner = _native._acquireRunner(0);
      final runnerFn = _native._runnerFunction;
      if (runner != nullptr && runnerFn != null) {
        _native._check(
          _native._decSetParallelRunner(decoder, runnerFn.cast<Void>(), runner),
          'set parallel runner',
        );
      }
      final input = malloc<Uint8>(bytes.length);
      _input = input;
      input.asTypedList(bytes.length).setAll(0, bytes);
      _native._check(
        _native._setInput(decoder, input, bytes.length),
        'set input',
      );
      _native._closeInput(decoder);
      _readBasicInfo();
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  final JxlNative _native;
  Pointer<Void>? _decoder;
  Pointer<Uint8>? _input;
  Pointer<Uint8>? _output;
  Pointer<_JxlPixelFormat>? _format;
  int _width = 0;
  int _height = 0;
  int _size = 0;
  bool _hasAlpha = false;
  bool _bufferSet = false;
  bool _disposed = false;

  int get width => _width;
  int get height => _height;
  bool get hasAlpha => _hasAlpha;

  void _readBasicInfo() {
    final decoder = _decoder!;
    while (true) {
      final status = _native._processInput(decoder);
      if (status == _eventBasicInfo) {
        final info = calloc<Uint8>(_basicInfoBytes);
        try {
          _native._check(_native._getBasicInfo(decoder, info), 'basic info');
          final fields = info.cast<Uint32>();
          _width = fields[_indexXsize];
          _height = fields[_indexYsize];
          _hasAlpha = fields[_indexAlphaBits] != 0;
        } finally {
          calloc.free(info);
        }
        if (_width <= 0 || _height <= 0) {
          throw JxlDecodeException('invalid dimensions ${_width}x$_height');
        }
        final format = calloc<_JxlPixelFormat>();
        format.ref
          ..numChannels = 4
          ..dataType = _typeUint8
          ..endianness = _nativeEndian
          ..align = 0;
        _format = format;
        final sizePointer = calloc<IntPtr>();
        try {
          _native._check(
            _native._imageOutBufferSize(decoder, format, sizePointer),
            'output buffer size',
          );
          final size = sizePointer.value;
          if (size != _width * _height * 4) {
            throw JxlDecodeException(
              'unexpected buffer size $size for ${_width}x$_height RGBA',
            );
          }
          _size = size;
          _output = malloc<Uint8>(size);
        } finally {
          calloc.free(sizePointer);
        }
        return;
      }
      if (status == _statusNeedImageOutBuffer) {
        _ensureOutBuffer();
        continue;
      }
      if (status == _statusNeedMoreInput) {
        throw JxlDecodeException('truncated codestream');
      }
      if (status == _statusSuccess) {
        throw JxlDecodeException('no basic info produced');
      }
      if (status == _eventColorEncoding ||
          status == _eventFrame ||
          status == _eventFullImage) {
        continue;
      }
      throw JxlDecodeException('decoder status $status');
    }
  }

  void _ensureOutBuffer() {
    if (_bufferSet) return;
    _native._check(
      _native._setImageOutBuffer(_decoder!, _format!, _output!, _size),
      'set output buffer',
    );
    _bufferSet = true;
  }

  /// Decodes the first frame into the decoder's output buffer, or returns
  /// `null` when there is none.
  JxlFrameView? readFrame() {
    if (_disposed || _decoder == null) {
      throw StateError('JXL decoder has been disposed');
    }
    final decoder = _decoder!;
    while (true) {
      final status = _native._processInput(decoder);
      if (status == _statusNeedImageOutBuffer) {
        _ensureOutBuffer();
        continue;
      }
      if (status == _eventBasicInfo ||
          status == _eventColorEncoding ||
          status == _eventFrame) {
        continue;
      }
      if (status == _eventFullImage) {
        final view = JxlFrameView(_width, _height, _output!.asTypedList(_size));
        _bufferSet = false;
        return view;
      }
      if (status == _statusSuccess) return null;
      if (status == _statusNeedMoreInput) {
        throw JxlDecodeException('truncated codestream');
      }
      throw JxlDecodeException('decoder status $status');
    }
  }

  /// Decodes the first frame, or returns `null` when there is none.
  JxlDecodedFrame? nextFrame() {
    final frame = readFrame();
    if (frame == null) return null;
    return JxlDecodedFrame(
      frame.width,
      frame.height,
      Uint8List.fromList(frame.rgba),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final decoder = _decoder;
    _decoder = null;
    if (decoder != null) _native._destroy(decoder);
    final input = _input;
    _input = null;
    if (input != null) malloc.free(input);
    final output = _output;
    _output = null;
    if (output != null) malloc.free(output);
    final format = _format;
    _format = null;
    if (format != null) calloc.free(format);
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
  if (!Platform.isWindows) {
    throw JxlDecodeException(
      'libjxl is not available on ${Platform.operatingSystem}',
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
