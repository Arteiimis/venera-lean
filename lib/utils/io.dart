import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:flutter_saf/flutter_saf.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/utils/ext.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart' as s;
import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/image_extensions.dart';

export 'dart:io';
export 'dart:typed_data';

class IO {
  static bool get isSelectingFiles => _isSelectingFiles;

  static bool _isSelectingFiles = false;
}

class FilePath {
  const FilePath._();

  static String join(
    String path1,
    String path2, [
    String? path3,
    String? path4,
    String? path5,
  ]) {
    return p.join(path1, path2, path3, path4, path5);
  }
}

bool _isCacheChild(String candidate) {
  try {
    final root = p.canonicalize(App.cachePath);
    final target = p.canonicalize(candidate);
    return target != root && p.isWithin(root, target);
  } catch (_) {
    return false;
  }
}

extension FileSystemEntityExt on FileSystemEntity {
  String get name {
    return p.basename(path);
  }

  Future<void> deleteIgnoreError({bool recursive = false}) async {
    try {
      await delete(recursive: recursive);
    } catch (e) {
      // ignore
    }
  }

  Future<void> deleteIfExists({bool recursive = false}) async {
    if (existsSync()) {
      await delete(recursive: recursive);
    }
  }

  void deleteIfExistsSync({bool recursive = false}) {
    if (existsSync()) {
      deleteSync(recursive: recursive);
    }
  }
}

extension FileExtension on File {
  String get extension => path.split('.').last;

  Future<void> copyMem(String newPath) async {
    var newFile = File(newPath);
    await newFile.writeAsBytes(await readAsBytes());
  }

  String get basenameWithoutExt {
    return p.basenameWithoutExtension(path);
  }
}

extension DirectoryExtension on Directory {
  Future<int> get size async {
    if (!existsSync()) return 0;
    int total = 0;
    for (var f in listSync(recursive: true)) {
      if (f is File) {
        total += await f.length();
      }
    }
    return total;
  }

  Directory renameX(String newName) {
    newName = sanitizeFileName(newName);
    return renameSync(path.replaceLast(name, newName));
  }

  File joinFile(String name) {
    return File(FilePath.join(path, name));
  }

  void deleteContentsSync({bool recursive = true}) {
    if (!existsSync()) return;
    for (var f in listSync()) {
      f.deleteIfExistsSync(recursive: recursive);
    }
  }

  Future<void> deleteContents({bool recursive = true}) async {
    if (!existsSync()) return;
    for (var f in listSync()) {
      await f.deleteIfExists(recursive: recursive);
    }
  }

  void forceCreateSync() {
    if (existsSync()) {
      deleteSync(recursive: true);
    }
    createSync(recursive: true);
  }
}

String sanitizeFileName(String fileName, {String? dir, int? maxLength}) {
  while (fileName.endsWith('.')) {
    fileName = fileName.substring(0, fileName.length - 1);
  }
  var length = maxLength ?? 255;
  if (dir != null) {
    if (!dir.endsWith('/') && !dir.endsWith('\\')) {
      dir = "$dir/";
    }
    length -= dir.length;
  }
  final invalidChars = RegExp(r'[<>:"/\\|?*]');
  final sanitizedFileName = fileName.replaceAll(invalidChars, ' ');
  var trimmedFileName = sanitizedFileName.trim();
  if (trimmedFileName.isEmpty) {
    throw Exception('Invalid File Name: Empty length.');
  }
  if (length <= 0) {
    throw Exception('Invalid File Name: Max length is less than 0.');
  }
  if (trimmedFileName.length > length) {
    trimmedFileName = trimmedFileName.substring(0, length);
  }
  return trimmedFileName;
}

Future<void> copyDirectory(Directory source, Directory destination) async {
  List<FileSystemEntity> contents = source.listSync();
  for (FileSystemEntity content in contents) {
    if (FileSystemEntity.typeSync(content.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FileSystemException(
        'Refusing to copy a symbolic link from an archive',
      );
    }
    String newPath = FilePath.join(destination.path, content.name);

    if (content is File) {
      // Reopen listing handles and copy in bounded chunks; SAF may return
      // short reads and libraries can contain files larger than available RAM.
      final input = File(content.path).openSync();
      try {
        final target = File(newPath)..createSync();
        final output = target.openSync(mode: FileMode.write);
        try {
          while (true) {
            final bytes = input.readSync(64 * 1024);
            if (bytes.isEmpty) break;
            output.writeFromSync(bytes);
          }
          output.flushSync();
        } finally {
          output.closeSync();
        }
      } finally {
        input.closeSync();
      }
    } else if (content is Directory) {
      Directory newDirectory = Directory(newPath);
      newDirectory.createSync();
      await copyDirectory(content.absolute, newDirectory.absolute);
    }
  }
}

Future<void> copyDirectoryIsolate(
  Directory source,
  Directory destination,
) async {
  await Isolate.run(() => overrideIO(() => copyDirectory(source, destination)));
}

class DirectoryStats {
  const DirectoryStats({
    required this.bytes,
    required this.pages,
    required this.jxlPages,
  });

  final int bytes;
  final int pages;
  final int jxlPages;
}

/// Total size in bytes of every regular file under [directory], measured on a
/// worker isolate. The synchronous walk keeps the UI isolate free: the async
/// `Directory.list` + `File.length` pair costs one IO service round trip per
/// file on the calling isolate, which is noticeable for libraries with tens of
/// thousands of pages. Links are not followed, matching the previous count.
Future<int> directorySizeIsolate(String directory) =>
    Isolate.run(() => _directoryStatsSync(directory, const []).bytes);

// Counts pages with the same file rules as LocalManager.getImages so cover.*,
// hidden files, unrelated files and nested non-chapter folders are excluded.
Future<DirectoryStats> directoryStatsIsolate(
  String directory,
  List<String> pageDirectories,
) => Isolate.run(() => _directoryStatsSync(directory, pageDirectories));

DirectoryStats _directoryStatsSync(
  String directory,
  List<String> pageDirectories,
) {
  final pageDirectorySet = {
    for (final path in pageDirectories) p.canonicalize(path),
  };
  var bytes = 0;
  var pages = 0;
  var jxlPages = 0;
  // The root is listed unguarded so that a missing comic reports an error
  // instead of a plausible zero.
  final pending = <(List<FileSystemEntity>, bool)>[
    (
      Directory(directory).listSync(followLinks: false),
      pageDirectorySet.contains(p.canonicalize(directory)),
    ),
  ];
  while (pending.isNotEmpty) {
    final (entries, isPageDirectory) = pending.removeLast();
    for (final entity in entries) {
      if (entity is Directory) {
        try {
          pending.add((
            entity.listSync(followLinks: false),
            pageDirectorySet.contains(p.canonicalize(entity.path)),
          ));
        } on FileSystemException {
          // An unreadable subdirectory must not void the whole total.
        }
      } else if (entity is File) {
        try {
          bytes += entity.lengthSync();
        } on FileSystemException {
          // ignore: empty_catches
        }
        if (!isPageDirectory) continue;
        final name = entity.name.toLowerCase();
        if (name.startsWith('.') || name.startsWith('cover.')) continue;
        final dot = name.lastIndexOf('.');
        final extension = dot <= 0 || dot == name.length - 1
            ? ''
            : name.substring(dot + 1);
        if (!imageExtensions.contains(extension)) continue;
        pages++;
        if (extension == 'jxl') jxlPages++;
      }
    }
  }
  return DirectoryStats(bytes: bytes, pages: pages, jxlPages: jxlPages);
}

String findValidDirectoryName(String path, String directory) {
  var name = sanitizeFileName(directory);
  var dir = Directory("$path/$name");
  var i = 1;
  while (dir.existsSync() && dir.listSync().isNotEmpty) {
    name = sanitizeFileName("$directory($i)");
    dir = Directory("$path/$name");
    i++;
  }
  return name;
}

class DirectoryPicker {
  /// Pick a directory.
  ///
  /// The directory may not be usable after the instance is GCed.
  DirectoryPicker();

  static final _finalizer = Finalizer<String>((path) {
    if (_isCacheChild(path)) {
      Directory(path).deleteIgnoreError();
    }
    if (App.isIOS || App.isMacOS) {
      _methodChannel.invokeMethod("stopAccessingSecurityScopedResource");
    }
  });

  static const _methodChannel = MethodChannel("venera/method_channel");

  Future<Directory?> pickDirectory({bool directAccess = false}) async {
    IO._isSelectingFiles = true;
    try {
      String? directory;
      if (App.isWindows || App.isLinux) {
        directory = await file_selector.getDirectoryPath();
      } else if (App.isAndroid) {
        directory = (await AndroidDirectory.pickDirectory())?.path;
        if (directory != null && directAccess) {
          var cache = FilePath.join(App.cachePath, "selected_directory");
          if (Directory(cache).existsSync()) {
            Directory(cache).deleteSync(recursive: true);
          }
          Directory(cache).createSync();
          await copyDirectoryIsolate(Directory(directory), Directory(cache));
          directory = cache;
        }
      } else {
        directory = await _methodChannel.invokeMethod<String?>(
          "getDirectoryPath",
        );
      }
      if (directory == null) return null;
      _finalizer.attach(this, directory);
      return Directory(directory);
    } finally {
      Future.delayed(const Duration(milliseconds: 100), () {
        IO._isSelectingFiles = false;
      });
    }
  }
}

class IOSDirectoryPicker {
  static const MethodChannel _channel = MethodChannel("venera/method_channel");

  static Future<String?> selectDirectory() async {
    IO._isSelectingFiles = true;
    try {
      final String? path = await _channel.invokeMethod('selectDirectory');
      return path;
    } catch (e) {
      return e.toString();
    } finally {
      Future.delayed(const Duration(milliseconds: 100), () {
        IO._isSelectingFiles = false;
      });
    }
  }
}

Future<FileSelectResult?> selectFile({required List<String> ext}) async {
  IO._isSelectingFiles = true;
  try {
    var extensions = App.isMacOS || App.isIOS ? null : ext;
    file_selector.XTypeGroup typeGroup = file_selector.XTypeGroup(
      label: 'files',
      extensions: extensions,
    );
    FileSelectResult? file;
    if (App.isAndroid) {
      const selectFileChannel = MethodChannel("venera/select_file");
      String mimeType = "*/*";
      if (ext.length == 1) {
        mimeType = FileType.fromExtension(ext[0]).mime;
        if (mimeType == "application/octet-stream") {
          mimeType = "*/*";
        }
      }
      var filePath = await selectFileChannel.invokeMethod(
        "selectFile",
        mimeType,
      );
      if (filePath == null) return null;
      file = FileSelectResult(filePath);
    } else {
      var xFile = await file_selector.openFile(
        acceptedTypeGroups: <file_selector.XTypeGroup>[typeGroup],
      );
      if (xFile == null) return null;
      file = FileSelectResult(xFile.path);
    }
    if (!ext.contains(file.path.split(".").last)) {
      App.rootContext.showMessage(
        message: "Invalid file type: ${file.path.split(".").last}",
      );
      return null;
    }
    return file;
  } finally {
    Future.delayed(const Duration(milliseconds: 100), () {
      IO._isSelectingFiles = false;
    });
  }
}

Future<String?> selectDirectory() async {
  IO._isSelectingFiles = true;
  try {
    var path = await file_selector.getDirectoryPath();
    return path;
  } finally {
    Future.delayed(const Duration(milliseconds: 100), () {
      IO._isSelectingFiles = false;
    });
  }
}

Future<String?> selectDirectoryIOS() async {
  return IOSDirectoryPicker.selectDirectory();
}

Future<void> saveFile({
  Uint8List? data,
  required String filename,
  File? file,
}) async {
  if (data == null && file == null) {
    throw Exception("data and file cannot be null at the same time");
  }
  IO._isSelectingFiles = true;
  try {
    if (data != null) {
      var cache = FilePath.join(App.cachePath, filename);
      if (File(cache).existsSync()) {
        File(cache).deleteSync();
      }
      await File(cache).writeAsBytes(data);
      file = File(cache);
    }
    if (App.isMobile) {
      final params = SaveFileDialogParams(sourceFilePath: file!.path);
      await FlutterFileDialog.saveFile(params: params);
    } else {
      final result = await file_selector.getSaveLocation(
        suggestedName: filename,
      );
      if (result != null) {
        var xFile = file_selector.XFile(file!.path);
        await xFile.saveTo(result.path);
      }
    }
  } finally {
    Future.delayed(const Duration(milliseconds: 100), () {
      IO._isSelectingFiles = false;
    });
  }
}

final class _IOOverrides extends IOOverrides {
  @override
  Future<FileSystemEntityType> fseGetType(String path, bool followLinks) =>
      App.isAndroid && path.startsWith('android://')
      ? AndroidFile.fromPath(path).then(
          (file) async => await file!.exists()
              ? (await file.stat()).type
              : FileSystemEntityType.notFound,
        )
      : super.fseGetType('$path\x00', followLinks);

  @override
  FileSystemEntityType fseGetTypeSync(String path, bool followLinks) =>
      App.isAndroid && path.startsWith('android://')
      ? _safTypeSync(path)
      : super.fseGetTypeSync('$path\x00', followLinks);

  FileSystemEntityType _safTypeSync(String path) {
    final file = AndroidFile.fromPathSync(path)!;
    return file.existsSync()
        ? file.statSync().type
        : FileSystemEntityType.notFound;
  }

  @override
  Directory createDirectory(String path) {
    if (App.isAndroid) {
      var dir = AndroidDirectory.fromPathSync(path);
      if (dir == null) {
        return super.createDirectory(path);
      }
      return dir;
    } else {
      return super.createDirectory(path);
    }
  }

  @override
  File createFile(String path) {
    if (path.startsWith("file://")) {
      path = path.substring(7);
    }
    if (App.isAndroid) {
      var f = AndroidFile.fromPathSync(path);
      if (f == null) {
        return super.createFile(path);
      }
      return f;
    } else {
      return super.createFile(path);
    }
  }
}

T overrideIO<T>(T Function() f) {
  return IOOverrides.runWithIOOverrides<T>(f, _IOOverrides());
}

class Share {
  static void shareFile({
    required Uint8List data,
    required String filename,
    required String mime,
  }) {
    if (!App.isWindows) {
      s.SharePlus.instance.share(
        s.ShareParams(
          files: [s.XFile.fromData(data, mimeType: mime)],
          fileNameOverrides: [filename],
        ),
      );
    } else {
      var file = File(FilePath.join(App.cachePath, filename));
      file.writeAsBytesSync(data);
      s.SharePlus.instance.share(s.ShareParams(files: [s.XFile(file.path)]));
    }
  }

  static void shareText(String text) {
    s.SharePlus.instance.share(s.ShareParams(text: text));
  }
}

String bytesToReadableString(int bytes) {
  if (bytes < 1024) {
    return "$bytes B";
  } else if (bytes < 1024 * 1024) {
    return "${(bytes / 1024).toStringAsFixed(2)} KB";
  } else if (bytes < 1024 * 1024 * 1024) {
    return "${(bytes / 1024 / 1024).toStringAsFixed(2)} MB";
  } else {
    return "${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB";
  }
}

class FileSelectResult {
  final String path;

  static final _finalizer = Finalizer<String>((path) {
    if (_isCacheChild(path)) {
      File(path).deleteIgnoreError();
    }
  });

  FileSelectResult(this.path) {
    _finalizer.attach(this, path);
  }

  Future<void> saveTo(String path) async {
    await File(this.path).copy(path);
  }

  Future<Uint8List> readAsBytes() {
    return File(path).readAsBytes();
  }

  String get name => File(path).name;
}
