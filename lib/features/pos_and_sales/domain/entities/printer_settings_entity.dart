/// Paper size of the thermal roll, in the printer's own dots.
///
/// An 80mm head prints 576 dots per line, a 58mm head 384 dots. The character
/// count is the classic 12-dot font width, used for the plain-text preview and
/// for text-mode printing.
enum ReceiptPaperSize {
  mm58('58mm', 384, 32, '58 مم (32 حرفاً)'),
  mm80('80mm', 576, 48, '80 مم (48 حرفاً)');

  const ReceiptPaperSize(
    this.code,
    this.dotsPerLine,
    this.charactersPerLine,
    this.labelAr,
  );

  final String code;
  final int dotsPerLine;
  final int charactersPerLine;
  final String labelAr;

  static ReceiptPaperSize fromCode(String? raw) {
    return ReceiptPaperSize.values.firstWhere(
      (size) => size.code == raw,
      orElse: () => ReceiptPaperSize.mm80,
    );
  }
}

/// How the Arabic receipt reaches the printer.
enum ReceiptArabicMode {
  /// The whole receipt is drawn to a 1-bit bitmap and sent with `GS v 0`, so
  /// the printer never has to shape Arabic itself. Always correct, slightly
  /// slower, and the default.
  image('image', 'صورة (مضمونة لكل الطابعات)'),

  /// The receipt is sent as ESC/POS text in the CP1256 Arabic code page. Fast,
  /// but the printer has to render Arabic itself.
  text('text', 'نص سريع (لو الطابعة بتدعم العربي)');

  const ReceiptArabicMode(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static ReceiptArabicMode fromCode(String? raw) {
    return ReceiptArabicMode.values.firstWhere(
      (mode) => mode.code == raw,
      orElse: () => ReceiptArabicMode.image,
    );
  }
}

/// Locally persisted receipt-printer configuration.
///
/// Stored as key/value rows in the existing `app_settings` table, so it survives
/// restarts and app upgrades without a schema change.
class PrinterSettingsEntity {
  const PrinterSettingsEntity({
    this.printerName = '',
    this.paperSize = ReceiptPaperSize.mm80,
    this.arabicMode = ReceiptArabicMode.image,
    this.drawerKickEnabled = true,
    this.autoPrintOnCheckout = true,
    this.showTaxBreakdownOnReceipt = true,
    this.logoPath,
    this.footerNoteAr = 'شكراً لزيارتكم',
  });

  /// Exact Windows printer queue name, as returned by the spooler.
  final String printerName;
  final ReceiptPaperSize paperSize;
  final ReceiptArabicMode arabicMode;

  /// Pulse the cash drawer after a completed cash sale.
  final bool drawerKickEnabled;

  /// Print the receipt automatically when a sale is committed.
  final bool autoPrintOnCheckout;
  final bool showTaxBreakdownOnReceipt;

  /// Local file of the shop logo printed at the top of the receipt.
  final String? logoPath;

  /// Last line of the printed receipt.
  final String footerNoteAr;

  /// True when a printer queue has been chosen.
  bool get hasPrinter => printerName.trim().isNotEmpty;

  /// Dots available for content on one line of the chosen paper.
  int get printableDots => paperSize.dotsPerLine;

  PrinterSettingsEntity copyWith({
    String? printerName,
    ReceiptPaperSize? paperSize,
    ReceiptArabicMode? arabicMode,
    bool? drawerKickEnabled,
    bool? autoPrintOnCheckout,
    bool? showTaxBreakdownOnReceipt,
    String? logoPath,
    bool clearLogo = false,
    String? footerNoteAr,
  }) {
    return PrinterSettingsEntity(
      printerName: printerName ?? this.printerName,
      paperSize: paperSize ?? this.paperSize,
      arabicMode: arabicMode ?? this.arabicMode,
      drawerKickEnabled: drawerKickEnabled ?? this.drawerKickEnabled,
      autoPrintOnCheckout: autoPrintOnCheckout ?? this.autoPrintOnCheckout,
      showTaxBreakdownOnReceipt:
          showTaxBreakdownOnReceipt ?? this.showTaxBreakdownOnReceipt,
      logoPath: clearLogo ? null : (logoPath ?? this.logoPath),
      footerNoteAr: footerNoteAr ?? this.footerNoteAr,
    );
  }

  /// Keys written to `app_settings`.
  static const String keyPrinterName = 'printer_name';
  static const String keyPaperSize = 'printer_paper_size';
  static const String keyArabicMode = 'printer_arabic_mode';
  static const String keyDrawerKick = 'printer_drawer_kick';
  static const String keyAutoPrint = 'printer_auto_print';
  static const String keyShowTax = 'printer_show_tax';
  static const String keyLogoPath = 'printer_logo_path';
  static const String keyFooterNote = 'printer_footer_note';

  /// The whole set of keys this entity owns, in a stable order.
  static const List<String> allKeys = <String>[
    keyPrinterName,
    keyPaperSize,
    keyArabicMode,
    keyDrawerKick,
    keyAutoPrint,
    keyShowTax,
    keyLogoPath,
    keyFooterNote,
  ];

  /// Converts to the key/value rows written to `app_settings`.
  Map<String, String> toKeyValueMap() {
    return <String, String>{
      keyPrinterName: printerName,
      keyPaperSize: paperSize.code,
      keyArabicMode: arabicMode.code,
      keyDrawerKick: drawerKickEnabled ? '1' : '0',
      keyAutoPrint: autoPrintOnCheckout ? '1' : '0',
      keyShowTax: showTaxBreakdownOnReceipt ? '1' : '0',
      keyLogoPath: logoPath ?? '',
      keyFooterNote: footerNoteAr,
    };
  }

  /// Rebuilds the entity from `app_settings` rows, falling back to the defaults
  /// for any key the device has never written.
  factory PrinterSettingsEntity.fromKeyValueMap(Map<String, String> map) {
    const defaults = PrinterSettingsEntity();
    final logo = map[keyLogoPath];
    return PrinterSettingsEntity(
      printerName: map[keyPrinterName] ?? defaults.printerName,
      paperSize: ReceiptPaperSize.fromCode(map[keyPaperSize]),
      arabicMode: ReceiptArabicMode.fromCode(map[keyArabicMode]),
      drawerKickEnabled:
          _readBool(map[keyDrawerKick]) ?? defaults.drawerKickEnabled,
      autoPrintOnCheckout:
          _readBool(map[keyAutoPrint]) ?? defaults.autoPrintOnCheckout,
      showTaxBreakdownOnReceipt:
          _readBool(map[keyShowTax]) ?? defaults.showTaxBreakdownOnReceipt,
      logoPath: (logo == null || logo.isEmpty) ? null : logo,
      footerNoteAr: map[keyFooterNote] ?? defaults.footerNoteAr,
    );
  }

  static bool? _readBool(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return raw == '1' || raw.toLowerCase() == 'true';
  }
}
