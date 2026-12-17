#!/usr/bin/env python3
"""Build the Android libjxl binaries vendored in native/android/.

Requires an Android SDK with NDK 28.2 (or ANDROID_NDK_HOME), its CMake
package or cmake on PATH, ninja, git, and Python 3.9+.

    python packages/jxl_native/tool/build_android.py

libjxl v0.13.0 is cloned with its highway, brotli and skcms submodules into
the --work directory, built as shared libraries for the three ABIs the app
ships, stripped with the NDK's llvm-strip, and copied into
native/android/<abi>/. The SHA-256 of every output is printed for
native/manifest.json. Builds are not bit-reproducible across NDK versions:
bump the manifest hashes after rebuilding and re-commit the binaries.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import pathlib
import shutil
import subprocess
import sys

VERSION = "v0.13.0"
UPSTREAM = "https://github.com/libjxl/libjxl.git"
SUBMODULES = ("third_party/highway", "third_party/brotli", "third_party/skcms")
ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")
LIBRARIES = {
    "lib/libjxl.so": "libjxl.so",
    "lib/libjxl_threads.so": "libjxl_threads.so",
    "lib/libjxl_cms.so": "libjxl_cms.so",
    "third_party/brotli/libbrotlicommon.so": "libbrotlicommon.so",
    "third_party/brotli/libbrotlidec.so": "libbrotlidec.so",
    "third_party/brotli/libbrotlienc.so": "libbrotlienc.so",
}
CMAKE_FLAGS = (
    "-DANDROID_PLATFORM=android-24",
    "-DANDROID_STL=c++_static",
    "-DCMAKE_BUILD_TYPE=Release",
    "-DBUILD_SHARED_LIBS=ON",
    "-DBUILD_TESTING=OFF",
    "-DJPEGXL_ENABLE_TOOLS=OFF",
    "-DJPEGXL_ENABLE_DEVTOOLS=OFF",
    "-DJPEGXL_ENABLE_MANPAGES=OFF",
    "-DJPEGXL_ENABLE_BENCHMARK=OFF",
    "-DJPEGXL_ENABLE_EXAMPLES=OFF",
    "-DJPEGXL_ENABLE_DOXYGEN=OFF",
    "-DJPEGXL_ENABLE_JNI=OFF",
    "-DJPEGXL_ENABLE_SJPEG=OFF",
    "-DJPEGXL_ENABLE_OPENEXR=OFF",
    "-DJPEGXL_ENABLE_SKCMS=ON",
    "-DJPEGXL_ENABLE_TCMALLOC=OFF",
    "-DJPEGXL_ENABLE_PLUGINS=OFF",
    "-DJPEGXL_ENABLE_COVERAGE=OFF",
    "-DJPEGXL_ENABLE_LTO=OFF",
)


def run(args: list[str], **kwargs) -> None:
    print("+", " ".join(args), flush=True)
    subprocess.run(args, check=True, **kwargs)


def capture(args: list[str]) -> str:
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def find_sdk() -> pathlib.Path:
    for var in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        value = os.environ.get(var)
        if value and pathlib.Path(value).is_dir():
            return pathlib.Path(value)
    raise SystemExit("ANDROID_HOME is not set")


def find_ndk(override: str | None) -> pathlib.Path:
    if override:
        return pathlib.Path(override)
    if os.environ.get("ANDROID_NDK_HOME"):
        return pathlib.Path(os.environ["ANDROID_NDK_HOME"])
    ndk_root = find_sdk() / "ndk"
    preferred = ndk_root / "28.2.13676358"
    if preferred.is_dir():
        return preferred
    candidates = sorted(p for p in ndk_root.iterdir() if p.is_dir())
    if not candidates:
        raise SystemExit("no NDK installed under ANDROID_HOME/ndk")
    return candidates[-1]


def find_cmake(override: str | None) -> str:
    if override:
        return override
    sdk_cmake = find_sdk() / "cmake"
    if sdk_cmake.is_dir():
        candidates = sorted(
            (p / "bin" / "cmake.exe", p / "bin" / "cmake")
            for p in sdk_cmake.iterdir()
            if p.is_dir()
        )
        for exe in reversed(candidates):
            for candidate in exe:
                if candidate.exists():
                    return str(candidate)
    found = shutil.which("cmake")
    if not found:
        raise SystemExit("cmake not found; install it or pass --cmake")
    return found


def find_strip(ndk: pathlib.Path) -> pathlib.Path:
    host = {
        "win32": "windows-x86_64",
        "darwin": "darwin-x86_64",
        "linux": "linux-x86_64",
    }[sys.platform]
    name = "llvm-strip.exe" if sys.platform == "win32" else "llvm-strip"
    strip = ndk / "toolchains" / "llvm" / "prebuilt" / host / "bin" / name
    if not strip.exists():
        raise SystemExit(f"llvm-strip not found at {strip}")
    return strip


def ensure_sources(work: pathlib.Path, src: pathlib.Path) -> None:
    if (src / "CMakeLists.txt").exists():
        return
    if src.exists():
        shutil.rmtree(src)
    run(["git", "clone", "--depth", "1", "--branch", VERSION, UPSTREAM, str(src)])
    run(["git", "-C", str(src), "submodule", "update", "--init", "--depth", "1", *SUBMODULES])


def sha256(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ndk", help="path to the Android NDK")
    parser.add_argument("--cmake", help="path to the cmake executable")
    parser.add_argument(
        "--work",
        default=str(pathlib.Path(os.environ.get("TEMP", "/tmp")) / "jxl-android-build"),
        help="build directory (sources, per-ABI build trees)",
    )
    parser.add_argument(
        "--jobs", type=int, default=os.cpu_count() or 4, help="parallel build jobs"
    )
    args = parser.parse_args()

    package = pathlib.Path(__file__).resolve().parent.parent
    work = pathlib.Path(args.work).resolve()
    work.mkdir(parents=True, exist_ok=True)
    src = work / "src"
    ndk = find_ndk(args.ndk)
    cmake = find_cmake(args.cmake)
    strip = find_strip(ndk)
    ensure_sources(work, src)

    for abi in ABIS:
        build = work / f"build-{abi}"
        if build.exists():
            shutil.rmtree(build)
        build.mkdir(parents=True)
        toolchain = ndk / "build" / "cmake" / "android.toolchain.cmake"
        run(
            [
                cmake,
                "-S",
                str(src),
                "-B",
                str(build),
                "-G",
                "Ninja",
                f"-DCMAKE_TOOLCHAIN_FILE={toolchain}",
                f"-DANDROID_ABI={abi}",
                *CMAKE_FLAGS,
            ]
        )
        run([cmake, "--build", str(build), "-j", str(args.jobs)])
        destination = package / "native" / "android" / abi
        destination.mkdir(parents=True, exist_ok=True)
        for relative, name in LIBRARIES.items():
            target = destination / name
            shutil.copyfile(build / relative, target)
            run([str(strip), "--strip-unneeded", str(target)])
            print(f"{abi}/{name} {sha256(target)}")


if __name__ == "__main__":
    main()
