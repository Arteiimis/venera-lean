import 'dart:typed_data';

import 'src/jxl_ffi.dart';

export 'src/jxl_ffi.dart'
    show
        JxlDecodedFrame,
        JxlDecodeException,
        JxlEncoderSession,
        JxlEncodeException,
        JxlFrameDecoder,
        JxlFrameView,
        JxlImage;

/// Whether a vendored libjxl is available for the current platform.
bool get jxlSupported => JxlNative.instance != null;

/// Why [jxlSupported] is false, for logs and error messages.
String? get jxlUnavailableReason => JxlNative.unavailableReason;

/// Decodes the first frame of [bytes] to interleaved straight RGBA8888.
///
/// This is synchronous and CPU bound; call it away from the UI isolate.
JxlImage decodeJxl(Uint8List bytes) {
  final native = JxlNative.instance;
  if (native == null) {
    throw JxlDecodeException(
      'libjxl is not available on this platform'
      '${jxlUnavailableReason == null ? '' : ': $jxlUnavailableReason'}',
    );
  }
  return native.decode(bytes);
}

/// Encodes interleaved straight RGBA8888 pixels as a JPEG XL codestream.
///
/// [distance] is the butteraugli target, [effort] trades encode time for
/// density and [decodingSpeed] trades a little density for faster decoding.
/// This is synchronous and CPU bound; call it away from the UI isolate.
Uint8List encodeJxl(
  Uint8List rgba,
  int width,
  int height, {
  double distance = 1.0,
  int effort = 7,
  int decodingSpeed = 0,
  int threads = 0,
}) {
  final native = JxlNative.instance;
  if (native == null) {
    throw JxlEncodeException(
      'libjxl is not available on this platform'
      '${jxlUnavailableReason == null ? '' : ': $jxlUnavailableReason'}',
    );
  }
  return native.encode(
    rgba,
    width,
    height,
    distance: distance,
    effort: effort,
    decodingSpeed: decodingSpeed,
    threads: threads,
  );
}

/// Open a frame decoder for a codestream.
JxlFrameDecoder openJxlFrameDecoder(Uint8List bytes) {
  final native = JxlNative.instance;
  if (native == null) {
    throw JxlDecodeException(
      'libjxl is not available on this platform'
      '${jxlUnavailableReason == null ? '' : ': $jxlUnavailableReason'}',
    );
  }
  return native.openFrameDecoder(bytes);
}

/// Opens an encoder session for one image.
JxlEncoderSession openJxlEncoder({
  required int width,
  required int height,
  double distance = 1.0,
  int effort = 7,
  int decodingSpeed = 0,
  int threads = 0,
}) {
  final native = JxlNative.instance;
  if (native == null) {
    throw JxlEncodeException(
      'libjxl is not available on this platform'
      '${jxlUnavailableReason == null ? '' : ': $jxlUnavailableReason'}',
    );
  }
  return native.openEncoder(
    width: width,
    height: height,
    distance: distance,
    effort: effort,
    decodingSpeed: decodingSpeed,
    threads: threads,
  );
}

/// Stops the shared libjxl worker threads of the current isolate. Call in a
/// worker isolate before it exits; later calls on this isolate restart them.
void releaseJxlResources() {
  JxlNative.instance?.releaseResources();
}
