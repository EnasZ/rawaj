import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores resized/compressed product photos inside local app documents
/// (`<appDocDir>/product_images/`) so SQLite only persists a lightweight file path
/// and never bloats with image BLOBs.
class ProductImageStorageService {
  ProductImageStorageService({
    ImagePicker? imagePicker,
    Future<Directory> Function()? documentsDirectoryProvider,
  })  : _imagePicker = imagePicker ?? ImagePicker(),
        _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  final ImagePicker _imagePicker;
  final Future<Directory> Function() _documentsDirectoryProvider;

  static const int maxImageDimensionPx = 720;
  static const int jpegQuality = 82;

  bool get isDesktopPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  bool get isMobilePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<Directory> _ensureProductImagesDirectory() async {
    Directory docDir;
    try {
      docDir = await _documentsDirectoryProvider();
    } catch (_) {
      final fallbackBase = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Platform.environment['USERPROFILE'] ??
          Directory.current.path;
      docDir = Directory(p.join(fallbackBase, 'RAWAJ'));
    }
    final targetDir = Directory(p.join(docDir.path, 'product_images'));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    return targetDir;
  }

  /// Opens the platform-appropriate picker:
  /// - Android / iOS: native gallery picker via `image_picker`
  /// - Windows / Desktop: native OS file dialog via `file_selector`
  ///
  /// Returns the compressed local file path, or `null` if the user cancelled.
  Future<String?> pickAndSaveProductImage({
    required String productHintId,
    String? previousImagePath,
  }) async {
    if (kIsWeb) {
      return null;
    }

    String? sourcePath;
    if (isDesktopPlatform) {
      const typeGroup = XTypeGroup(
        label: 'صور المنتجات / Images',
        extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp'],
      );
      final file = await openFile(acceptedTypeGroups: const [typeGroup]);
      sourcePath = file?.path;
    } else {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: maxImageDimensionPx.toDouble(),
        maxHeight: maxImageDimensionPx.toDouble(),
        imageQuality: jpegQuality,
      );
      sourcePath = picked?.path;
    }

    if (sourcePath == null || sourcePath.trim().isEmpty) {
      return null;
    }

    final savedPath = await importImageFile(
      sourcePath: sourcePath,
      productHintId: productHintId,
    );
    if (savedPath != null &&
        previousImagePath != null &&
        previousImagePath.trim().isNotEmpty &&
        previousImagePath != savedPath) {
      await deleteManagedImage(previousImagePath);
    }
    return savedPath;
  }

  /// Resizes (max 720px), JPEG-compresses, and writes an existing file on disk
  /// into `<appDocDir>/product_images/`. Exposed publicly for offline/desktop tests.
  Future<String?> importImageFile({
    required String sourcePath,
    required String productHintId,
  }) async {
    final srcFile = File(sourcePath);
    if (!await srcFile.exists()) {
      return null;
    }

    final imagesDir = await _ensureProductImagesDirectory();
    final sanitizedHint = productHintId
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final ts = DateTime.now().millisecondsSinceEpoch;

    try {
      final rawBytes = await srcFile.readAsBytes();
      final decoded = img.decodeImage(rawBytes);
      if (decoded != null) {
        final resized = _resizeWithinBounds(decoded, maxImageDimensionPx);
        final encodedJpg = img.encodeJpg(resized, quality: jpegQuality);
        final destPath = p.join(
          imagesDir.path,
          '${sanitizedHint}_$ts.jpg',
        );
        await File(destPath).writeAsBytes(encodedJpg, flush: true);
        return destPath;
      }
    } catch (_) {
      // Fallback below copies original bytes if decoder rejects an edge format.
    }

    final ext = p.extension(sourcePath).trim().isEmpty
        ? '.jpg'
        : p.extension(sourcePath).toLowerCase();
    final fallbackPath = p.join(imagesDir.path, '${sanitizedHint}_$ts$ext');
    await srcFile.copy(fallbackPath);
    return fallbackPath;
  }

  img.Image _resizeWithinBounds(img.Image source, int maxSide) {
    if (source.width <= maxSide && source.height <= maxSide) {
      return source;
    }
    if (source.width >= source.height) {
      return img.copyResize(source, width: maxSide);
    }
    return img.copyResize(source, height: maxSide);
  }

  /// Deletes the local image only if it resides inside our managed `product_images` folder.
  Future<void> deleteManagedImage(String? imagePath) async {
    if (imagePath == null || imagePath.trim().isEmpty) {
      return;
    }
    try {
      final imagesDir = await _ensureProductImagesDirectory();
      final normalizedTarget = p.normalize(imagePath);
      final normalizedDir = p.normalize(imagesDir.path);
      if (!p.isWithin(normalizedDir, normalizedTarget)) {
        return;
      }
      final file = File(normalizedTarget);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Deletion failure must never crash product workflows.
    }
  }

  /// Safely checks whether a saved local image file still exists on disk.
  static bool fileExistsSync(String? imagePath) {
    if (imagePath == null || imagePath.trim().isEmpty || kIsWeb) {
      return false;
    }
    try {
      return File(imagePath).existsSync();
    } catch (_) {
      return false;
    }
  }
}

final productImageStorageServiceProvider =
    Provider<ProductImageStorageService>((ref) {
  return ProductImageStorageService();
});
