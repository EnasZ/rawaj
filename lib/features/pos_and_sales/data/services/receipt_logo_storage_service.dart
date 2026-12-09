import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Keeps the shop logo inside the app's own folder.
///
/// The picked file is copied (and shrunk to the widest paper, 576 dots) into
/// `<appDocuments>/receipt_logo/`, so the receipt keeps printing after the owner
/// moves or deletes the original picture.
class ReceiptLogoStorageService {
  ReceiptLogoStorageService({
    Future<Directory> Function()? documentsDirectoryProvider,
  }) : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectoryProvider;

  /// Widest thermal head the app supports (80mm = 576 dots).
  static const int maxLogoWidthPx = 576;

  Future<Directory> _logoDirectory() async {
    Directory base;
    try {
      base = await _documentsDirectoryProvider();
    } catch (_) {
      final fallback = Platform.environment['APPDATA'] ??
          Platform.environment['LOCALAPPDATA'] ??
          Directory.current.path;
      base = Directory(p.join(fallback, 'RAWAJ'));
    }
    final dir = Directory(p.join(base.path, 'receipt_logo'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Opens the OS file dialog and returns the stored copy, or `null` when the
  /// owner cancels.
  Future<String?> pickAndStoreLogo() async {
    if (kIsWeb) return null;
    const typeGroup = XTypeGroup(
      label: 'شعار المحل / Logo',
      extensions: ['png', 'jpg', 'jpeg', 'bmp', 'gif'],
    );
    final file = await openFile(acceptedTypeGroups: const [typeGroup]);
    final sourcePath = file?.path;
    if (sourcePath == null || sourcePath.trim().isEmpty) return null;
    return storeLogoFromPath(sourcePath);
  }

  /// Copies [sourcePath] into the managed folder, shrunk to the paper width.
  Future<String?> storeLogoFromPath(String sourcePath) async {
    try {
      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final bytes = await source.readAsBytes();
      final dir = await _logoDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;

      final decoded = img.decodeImage(bytes);
      if (decoded != null) {
        final resized = decoded.width > maxLogoWidthPx
            ? img.copyResize(
                decoded,
                width: maxLogoWidthPx,
                maintainAspect: true,
                interpolation: img.Interpolation.average,
              )
            : decoded;
        final target = p.join(dir.path, 'logo_$stamp.png');
        await File(target).writeAsBytes(img.encodePng(resized), flush: true);
        return target;
      }

      // Unknown format: keep the original bytes so the printer converter can
      // still try, and the owner still has a logo.
      final extension =
          p.extension(sourcePath).isEmpty ? '.png' : p.extension(sourcePath);
      final fallback = p.join(dir.path, 'logo_$stamp$extension');
      await source.copy(fallback);
      return fallback;
    } on Object {
      return null;
    }
  }

  /// Deletes a stored logo, but only inside the managed folder.
  Future<void> deleteStoredLogo(String? logoPath) async {
    if (logoPath == null || logoPath.trim().isEmpty) return;
    try {
      final dir = await _logoDirectory();
      final target = p.normalize(logoPath);
      if (!p.isWithin(p.normalize(dir.path), target)) return;
      final file = File(target);
      if (await file.exists()) {
        await file.delete();
      }
    } on Object {
      // A logo that cannot be deleted must never block the settings screen.
    }
  }

  /// True when the stored logo file is still on disk.
  static bool fileExistsSync(String? logoPath) {
    if (logoPath == null || logoPath.trim().isEmpty || kIsWeb) return false;
    try {
      return File(logoPath).existsSync();
    } on Object {
      return false;
    }
  }
}
