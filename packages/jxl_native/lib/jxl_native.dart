import 'dart:typed_data';

import 'src/jxl_ffi.dart';

export 'src/jxl_ffi.dart' show JxlDecodeException, JxlImage;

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
