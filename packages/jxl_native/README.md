# jxl_native

Vendored libjxl binaries for the reader's JPEG XL support.

The package does not compile anything. `native/manifest.json` pins upstream
binaries by SHA-256, `hook/build.dart` verifies them and registers them as Dart
code assets, and `lib/src/jxl_ffi.dart` binds the C decoder API directly.

## Status

| Target | Status | Source |
| --- | --- | --- |
| Windows x64 | decode | upstream `jxl-x64-windows.zip` v0.13.0 |
| Android | not built yet | needs an NDK build, see below |
| Anything else | unsupported | `jxlSupported` is false |

`jxl.dll` imports `brotlicommon.dll`, `brotlidec.dll`, `brotlienc.dll` and
`jxl_cms.dll`, so all five files ship together. `jxl_threads.dll` is not in the
import table of v0.13.0 and is not bundled.

## Layout

```
native/manifest.json          pinned paths and SHA-256 per target
native/windows-x64/*.dll      upstream binaries, unmodified
hook/build.dart               verifies checksums, registers code assets
lib/src/jxl_ffi.dart          FFI bindings and library discovery
```

## How the DLL is found

`hook/build.dart` registers each DLL as a code asset, so Flutter's Windows
build copies them into `build/windows/x64/native_assets/windows/`, and the
template's `install(DIRECTORY "${NATIVE_ASSETS_DIR}" ...)` puts them next to the
executable. At runtime `_openLibrary()` looks in the executable directory,
then `native_assets/windows`, then the vendored copy in this package (used by
`flutter test`). `JXL_NATIVE_DIR` overrides all of it.

The three Brotli DLLs are loaded by absolute path before `jxl.dll` so that
Windows does not need them on `PATH` and does not pick up a different copy.

## Adding Android

Android has no upstream prebuilt library. Build libjxl for `arm64-v8a`,
`armeabi-v7a` and `x86_64` with the pinned NDK, with every ELF load segment
aligned to 16 KB, then add the artefacts to `native/<abi>/` and to
`manifest.json` under the matching target keys. The hook already handles any
target present in the manifest and skips the rest, so Android keeps building
until those artefacts exist.

## Rebuilding the Windows artefacts

Download `jxl-x64-windows.zip` from the pinned release, copy the five DLLs from
`x64-windows/bin/`, update the hashes in `native/manifest.json`, and rerun the
tests. No compiler is involved.
