import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/database/database_provider.dart';
import 'package:rawaj/features/pos_and_sales/data/repositories/printer_settings_repository_impl.dart';
import 'package:rawaj/features/pos_and_sales/data/services/i_receipt_transport.dart';
import 'package:rawaj/features/pos_and_sales/data/services/receipt_logo_storage_service.dart';
import 'package:rawaj/features/pos_and_sales/data/services/receipt_transport_factory.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/repositories/i_printer_settings_repository.dart';
import 'package:rawaj/features/pos_and_sales/domain/services/i_receipt_printer_service.dart';

/// Local store of the receipt printer configuration.
final printerSettingsRepositoryProvider = Provider<IPrinterSettingsRepository>(
  (ref) => PrinterSettingsRepositoryImpl(ref.watch(appDatabaseProvider)),
);

/// How raw ESC/POS bytes reach the printer on this platform.
final receiptTransportProvider = Provider<IReceiptTransport>(
  (ref) => createDefaultReceiptTransport(),
);

/// Stores the shop logo inside the app folder.
final receiptLogoStorageProvider = Provider<ReceiptLogoStorageService>(
  (ref) => ReceiptLogoStorageService(),
);

/// The printer the POS uses after every committed sale.
///
/// Settings are re-read from SQLite on each print, so a change in the settings
/// screen applies to the next receipt without restarting the app.
final receiptPrinterServiceProvider = Provider<LocalThermalReceiptPrinterService>(
  (ref) {
    final repository = ref.watch(printerSettingsRepositoryProvider);
    return LocalThermalReceiptPrinterService(
      transport: ref.watch(receiptTransportProvider),
      settingsLoader: () async {
        final result = await repository.loadPrinterSettings();
        return result.getOrElse((_) => const PrinterSettingsEntity());
      },
    );
  },
);

final printerSettingsControllerProvider =
    AsyncNotifierProvider<PrinterSettingsController, PrinterSettingsEntity>(
  PrinterSettingsController.new,
);

/// Reads, edits and persists the receipt printer settings.
class PrinterSettingsController extends AsyncNotifier<PrinterSettingsEntity> {
  @override
  Future<PrinterSettingsEntity> build() async {
    final repository = ref.watch(printerSettingsRepositoryProvider);
    final result = await repository.loadPrinterSettings();
    return result.getOrElse((_) => const PrinterSettingsEntity());
  }

  /// Installed printer queues, or the Arabic reason they could not be read.
  Future<(List<String>, String?)> listPrinters() async {
    final transport = ref.read(receiptTransportProvider);
    if (!transport.isSupported) {
      return (const <String>[], transport.unsupportedReasonAr);
    }
    try {
      return (await transport.listInstalledPrinters(), null);
    } on ReceiptTransportException catch (e) {
      return (const <String>[], e.messageAr);
    } on Object catch (e) {
      return (const <String>[], 'تعذر قراءة قائمة الطابعات: $e');
    }
  }

  Future<bool> selectPrinter(String printerName) {
    return _update((current) => current.copyWith(printerName: printerName));
  }

  Future<bool> selectPaperSize(ReceiptPaperSize paperSize) {
    return _update((current) => current.copyWith(paperSize: paperSize));
  }

  Future<bool> selectArabicMode(ReceiptArabicMode mode) {
    return _update((current) => current.copyWith(arabicMode: mode));
  }

  Future<bool> setDrawerKickEnabled(bool enabled) {
    return _update((current) => current.copyWith(drawerKickEnabled: enabled));
  }

  Future<bool> setAutoPrintOnCheckout(bool enabled) {
    return _update((current) => current.copyWith(autoPrintOnCheckout: enabled));
  }

  Future<bool> setShowTaxBreakdown(bool enabled) {
    return _update(
      (current) => current.copyWith(showTaxBreakdownOnReceipt: enabled),
    );
  }

  Future<bool> setFooterNote(String footer) {
    return _update((current) => current.copyWith(footerNoteAr: footer));
  }

  Future<bool> setLogoPath(String? path) {
    return _update(
      (current) => path == null || path.isEmpty
          ? current.copyWith(clearLogo: true)
          : current.copyWith(logoPath: path),
    );
  }

  /// Opens the file dialog, stores a copy of the chosen logo and selects it.
  ///
  /// Returns the stored path, or `null` when the owner cancelled or the file
  /// could not be read.
  Future<String?> pickAndStoreLogo() async {
    final storage = ref.read(receiptLogoStorageProvider);
    final stored = await storage.pickAndStoreLogo();
    if (stored == null) return null;
    final previous = state.valueOrNull?.logoPath;
    await setLogoPath(stored);
    if (previous != null && previous != stored) {
      await storage.deleteStoredLogo(previous);
    }
    return stored;
  }

  /// Removes the logo from the receipt and deletes the stored copy.
  Future<void> clearLogo() async {
    final previous = state.valueOrNull?.logoPath;
    await setLogoPath(null);
    await ref.read(receiptLogoStorageProvider).deleteStoredLogo(previous);
  }

  /// Prints a diagnostic page on the configured printer.
  Future<Either<String, Unit>> printTestPage(String companyNameAr) async {
    final settings = state.valueOrNull ?? const PrinterSettingsEntity();
    final service = ref.read(receiptPrinterServiceProvider);
    final result = await service.printTestPage(
      settings: settings,
      companyNameAr: companyNameAr,
    );
    return result.fold<Either<String, Unit>>(
      (failure) => Left(failure.messageAr),
      (value) => Right(value),
    );
  }

  /// Fires the drawer pulse on the configured printer.
  Future<Either<String, Unit>> testCashDrawer() async {
    final settings = state.valueOrNull ?? const PrinterSettingsEntity();
    final service = ref.read(receiptPrinterServiceProvider);
    final result = await service.openCashDrawer(settings: settings);
    return result.fold<Either<String, Unit>>(
      (failure) => Left(failure.messageAr),
      (value) => Right(value),
    );
  }

  Future<bool> _update(
    PrinterSettingsEntity Function(PrinterSettingsEntity current) change,
  ) async {
    final current = state.valueOrNull ?? const PrinterSettingsEntity();
    final updated = change(current);
    final repository = ref.read(printerSettingsRepositoryProvider);
    final result = await repository.savePrinterSettings(updated);
    state = AsyncData(updated);
    return result.isRight();
  }
}
