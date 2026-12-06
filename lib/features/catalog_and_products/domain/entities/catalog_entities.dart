import 'package:bizflow/core/config/app_constants.dart';

/// Product Category Entity scoped to a Company.
class CategoryEntity {
  final String id;
  final String companyId;
  final String? parentId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final bool isActive;

  const CategoryEntity({
    required this.id,
    required this.companyId,
    this.parentId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    this.isActive = true,
  });
}

/// Unit of Measurement Entity (e.g., Piece, Box, Carton, Kg).
class UnitOfMeasureEntity {
  final String id;
  final String companyId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final bool allowDecimalQty;
  final bool isActive;

  const UnitOfMeasureEntity({
    required this.id,
    required this.companyId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    this.allowDecimalQty = false,
    this.isActive = true,
  });
}

/// Master Product Entity.
/// Supports retail, supermarket, clothing, cafe, and warehouse items without arbitrary restrictions.
class ProductEntity {
  final String id;
  final String companyId;
  final String? categoryId;
  final String baseUnitId;
  final String sku;
  final String nameAr;
  final String? nameEn;
  final String? description;
  final String? imagePath;
  final bool trackInventory;
  final bool hasVariants;
  final bool trackExpiry;
  final int taxRateBps; // e.g., 1500 = 15.00%
  final bool isTaxInclusive;
  final int reorderLevelScaled; // scaled * 10000
  final bool isActive;
  final int createdAt;

  const ProductEntity({
    required this.id,
    required this.companyId,
    this.categoryId,
    required this.baseUnitId,
    required this.sku,
    required this.nameAr,
    this.nameEn,
    this.description,
    this.imagePath,
    this.trackInventory = true,
    this.hasVariants = false,
    this.trackExpiry = false,
    this.taxRateBps = 1500,
    this.isTaxInclusive = true,
    this.reorderLevelScaled = 0,
    this.isActive = true,
    required this.createdAt,
  });

  ProductEntity copyWith({
    String? categoryId,
    String? baseUnitId,
    String? sku,
    String? nameAr,
    String? nameEn,
    String? description,
    String? imagePath,
    bool clearImagePath = false,
    bool? trackInventory,
    bool? hasVariants,
    bool? trackExpiry,
    int? taxRateBps,
    bool? isTaxInclusive,
    int? reorderLevelScaled,
    bool? isActive,
  }) {
    return ProductEntity(
      id: id,
      companyId: companyId,
      categoryId: categoryId ?? this.categoryId,
      baseUnitId: baseUnitId ?? this.baseUnitId,
      sku: sku ?? this.sku,
      nameAr: nameAr ?? this.nameAr,
      nameEn: nameEn ?? this.nameEn,
      description: description ?? this.description,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      trackInventory: trackInventory ?? this.trackInventory,
      hasVariants: hasVariants ?? this.hasVariants,
      trackExpiry: trackExpiry ?? this.trackExpiry,
      taxRateBps: taxRateBps ?? this.taxRateBps,
      isTaxInclusive: isTaxInclusive ?? this.isTaxInclusive,
      reorderLevelScaled: reorderLevelScaled ?? this.reorderLevelScaled,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
    );
  }
}

/// Product Variant Entity (e.g., DEFAULT or Clothing Size/Color like XL / Black).
class ProductVariantEntity {
  final String id;
  final String companyId;
  final String productId;
  final String variantCode;
  final String nameAr;
  final String? nameEn;
  final String? sizeLabel;
  final String? colorLabel;
  final int purchasePriceMinor;
  final int salePriceMinor;
  final int minSalePriceMinor;
  final int wholesalePriceMinor;
  final int reorderLevelScaled;
  final bool isActive;

  const ProductVariantEntity({
    required this.id,
    required this.companyId,
    required this.productId,
    required this.variantCode,
    required this.nameAr,
    this.nameEn,
    this.sizeLabel,
    this.colorLabel,
    required this.purchasePriceMinor,
    required this.salePriceMinor,
    this.minSalePriceMinor = 0,
    this.wholesalePriceMinor = 0,
    this.reorderLevelScaled = 0,
    this.isActive = true,
  });
}

/// Barcode Mapping Entity linking a unique company barcode to a Product, Variant,
/// Unit of Measure, and explicit Conversion Factor.
class ProductBarcodeEntity {
  final String id;
  final String companyId;
  final String productId;
  final String variantId;
  final String unitId;
  final String barcode;
  final int conversionFactorScaled; // 10000 = 1.0000 base unit; 120000 = 12 base units
  final int unitPurchasePriceMinor;
  final int unitSalePriceMinor;
  final bool isPrimary;
  final bool isActive;

  const ProductBarcodeEntity({
    required this.id,
    required this.companyId,
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.barcode,
    required this.conversionFactorScaled,
    required this.unitPurchasePriceMinor,
    required this.unitSalePriceMinor,
    this.isPrimary = false,
    this.isActive = true,
  });
}

/// Complete aggregate view of a Product with its Variants and Barcodes.
class ProductAggregate {
  final ProductEntity product;
  final List<ProductVariantEntity> variants;
  final List<ProductBarcodeEntity> barcodes;

  const ProductAggregate({
    required this.product,
    required this.variants,
    required this.barcodes,
  });
}

/// Result returned when scanning or looking up a barcode at POS or Warehouse.
class BarcodeResolutionResult {
  final ProductEntity product;
  final ProductVariantEntity variant;
  final UnitOfMeasureEntity unit;
  final ProductBarcodeEntity barcodeEntry;

  const BarcodeResolutionResult({
    required this.product,
    required this.variant,
    required this.unit,
    required this.barcodeEntry,
  });

  /// Converts a quantity in the scanned barcode's packaging unit into base units.
  int toBaseQuantityScaled(int scannedQtyScaled) {
    return UnitConversionCalculator.toBaseQuantityScaled(
      unitQuantityScaled: scannedQtyScaled,
      conversionFactorScaled: barcodeEntry.conversionFactorScaled,
    );
  }
}

/// Search and filter criteria for querying the company catalog.
class ProductFilterQuery {
  final String? companyId;
  final String searchQuery;
  final String? categoryId;
  final String? warehouseId;
  final bool activeOnly;
  final bool? hasVariantsFilter;

  const ProductFilterQuery({
    this.companyId,
    this.searchQuery = '',
    this.categoryId,
    this.warehouseId,
    this.activeOnly = false,
    this.hasVariantsFilter,
  });
}

typedef ProductSearchFilter = ProductFilterQuery;

/// Input specification for an additional packaging barcode during product creation.
class BarcodeInputSpec {
  final String unitId;
  final String barcode;
  final int conversionFactorScaled;
  final int unitPurchasePriceMinor;
  final int unitSalePriceMinor;
  final bool isPrimary;

  const BarcodeInputSpec({
    required this.unitId,
    required this.barcode,
    this.conversionFactorScaled = AppConstants.quantityScaleFactor,
    required this.unitPurchasePriceMinor,
    required this.unitSalePriceMinor,
    this.isPrimary = false,
  });
}

/// Structured input for creating a Product with its default variant and barcodes.
class CreateProductInput {
  final String companyId;
  final String? categoryId;
  final String baseUnitId;
  final bool baseUnitAllowsDecimals;
  final String sku;
  final String nameAr;
  final String? nameEn;
  final String? description;
  final String? imagePath;
  final bool trackInventory;
  final bool hasVariants;
  final bool trackExpiry;
  final int taxRateBps;
  final bool isTaxInclusive;
  final int purchasePriceMinor;
  final int salePriceMinor;
  final int minSalePriceMinor;
  final int reorderLevelScaled;
  final String? primaryBarcode;
  final List<BarcodeInputSpec> additionalBarcodes;

  const CreateProductInput({
    required this.companyId,
    this.categoryId,
    required this.baseUnitId,
    this.baseUnitAllowsDecimals = false,
    required this.sku,
    required this.nameAr,
    this.nameEn,
    this.description,
    this.imagePath,
    this.trackInventory = true,
    this.hasVariants = false,
    this.trackExpiry = false,
    this.taxRateBps = 1500,
    this.isTaxInclusive = true,
    int? purchasePriceMinor,
    int? defaultPurchasePriceMinor,
    int? salePriceMinor,
    int? defaultSalePriceMinor,
    this.minSalePriceMinor = 0,
    this.reorderLevelScaled = 0,
    this.primaryBarcode,
    this.additionalBarcodes = const [],
  })  : purchasePriceMinor =
            purchasePriceMinor ?? defaultPurchasePriceMinor ?? 0,
        salePriceMinor = salePriceMinor ?? defaultSalePriceMinor ?? 0;
}

/// Deterministic, fixed-point unit conversion calculator.
abstract final class UnitConversionCalculator {
  /// Converts [unitQuantityScaled] (scaled by 10,000) into base units (scaled by 10,000)
  /// using [conversionFactorScaled] (scaled by 10,000).
  /// Example: 2 Boxes (`20000`) * 12 Pieces/Box (`120000`) / `10000` = 24 Pieces (`240000`).
  static int toBaseQuantityScaled({
    int? unitQuantityScaled,
    int? enteredQuantityScaled,
    required int conversionFactorScaled,
  }) {
    final resolvedQty = unitQuantityScaled ?? enteredQuantityScaled ?? 0;
    if (resolvedQty <= 0 || conversionFactorScaled <= 0) {
      throw ArgumentError('Quantities and conversion factors must be > 0.');
    }
    return (resolvedQty * conversionFactorScaled) ~/
        AppConstants.quantityScaleFactor;
  }

  /// Validates whether [conversionFactorScaled] is valid for the given [baseUnit].
  static bool isValidConversionFactor({
    required int conversionFactorScaled,
    required bool baseUnitAllowsDecimals,
  }) {
    if (conversionFactorScaled <= 0) {
      return false;
    }
    if (!baseUnitAllowsDecimals) {
      // For discrete base units (like Piece), packaging conversion factor must be a whole multiple >= 1
      return conversionFactorScaled >= AppConstants.quantityScaleFactor &&
          conversionFactorScaled % AppConstants.quantityScaleFactor == 0;
    }
    return true;
  }
}
