# jxl_native

Vendored libjxl binaries for JPEG XL decoding and compression.

The package does not compile anything at app build time. `native/manifest.json`
pins the binaries by SHA-256, `hook/build.dart` verifies them and registers them
as Dart code assets, and `lib/src/jxl_ffi.dart` binds the C encoder and decoder
APIs directly.

## Status

| Target | Capabilities | Source |
| --- | --- | --- |
| Windows x64 | decode, encode | upstream `jxl-x64-windows.zip` v0.13.0 |
| Android arm64-v8a, armeabi-v7a, x86_64 | decode, encode | libjxl v0.13.0 built with NDK 28.2 |
| Anything else | unsupported | `jxlSupported` is false |

## Layout

```
native/manifest.json             pinned paths and SHA-256 per target
native/windows-x64/*.dll         upstream binaries, unmodified
native/android/<abi>/*.so        libjxl v0.13.0, stripped, 16 KB aligned
hook/build.dart                  verifies checksums, registers code assets
lib/src/jxl_ffi.dart             FFI bindings and library discovery
tool/build_android.py            reproduces the Android shared libraries
```

## How the libraries are found

On Windows `hook/build.dart` registers each DLL as a code asset, so Flutter's
Windows build copies them into `build/windows/x64/native_assets/windows/`, and
the template's `install(DIRECTORY "${NATIVE_ASSETS_DIR}" ...)` puts them next to
the executable. At runtime `_openLibraries()` looks in the executable
directory, then `native_assets/windows`, then the vendored copy in this package
(used by `flutter test`). `JXL_NATIVE_DIR` overrides all of it. The Brotli,
cms and thread DLLs are loaded by absolute path before `jxl.dll` so that
Windows does not need them on `PATH` and does not pick up a different copy.

On Android the hook bundles the six `.so` files into the APK's `lib/<abi>/`
and the loader opens `libbrotlicommon.so`, `libbrotlidec.so`,
`libbrotlienc.so`, `libjxl_cms.so`, `libjxl_threads.so` and finally
`libjxl.so` by name; the dynamic linker resolves them from the application's
native library directory.

`jxl.dll` imports the Brotli, `jxl_cms` and thread DLLs, and the encoder uses
`jxl_threads.dll` for its parallel runner when it is present. Without it
encoding falls back to a single thread.

## Rebuilding the Android artefacts

```
python packages/jxl_native/tool/build_android.py
```

The script clones libjxl `v0.13.0` with the highway, brotli and skcms
submodules, builds shared libraries for the three ABIs against `android-24`
with the pinned NDK, strips them with the NDK's `llvm-strip`, writes them into
`native/android/<abi>/` and prints the SHA-256 of every file. Copy the hashes
into `native/manifest.json` and re-commit the binaries. `hook/build.dart`
verifies every file at build time, so a hash that does not match stops the
build. The 64-bit libraries must keep 16 KB ELF load alignment; NDK 28 already
links them with `-z max-page-size=16384`.

## Rebuilding the Windows artefacts

Download `jxl-x64-windows.zip` from the pinned release, copy the six DLLs
(`jxl`, `jxl_cms`, `jxl_threads`, `brotlicommon`, `brotlidec`, `brotlienc`)
from `x64-windows/bin/`, update the hashes in `native/manifest.json`, and rerun
the tests. No compiler is involved.
