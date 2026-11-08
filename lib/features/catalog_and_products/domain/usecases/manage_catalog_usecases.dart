import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/repositories/i_catalog_repository.dart';

/// Domain UseCases for Product Catalog, Categories, Units of Measure,
/// Variants, and Barcode Management.
class ManageCatalogUseCases {
  final ICatalogRepository _repository;

  const ManageCatalogUseCases(this._repository);

  static final RegExp _validBarcodePattern = RegExp(r'^[A-Za-z0-9\-_./]{3,64}$');

  /// Validates a barcode string according to BizFlow business rules.
  static Either<Failure, String> validateBarcodeFormat(String rawBarcode) {
    final trimmed = rawBarcode.trim();
    if (trimmed.isEmpty || !_validBarcodePattern.hasMatch(trimmed)) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_BARCODE_FORMAT',
          messageAr:
              'صيغة الباركود غير صالحة (يجب أن يتكون من 3 إلى 64 حرفاً أو رقماً بدون مسافات).',
          messageEn:
              'Invalid barcode format (must be 3–64 alphanumeric/symbol characters without spaces).',
        ),
      );
    }
    return Right(trimmed);
  }

  Future<Either<Failure, CategoryEntity>> createCategory({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? parentId,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (code.trim().isEmpty || nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_CATEGORY',
          messageAr: 'رمز التصنيف واسم التصنيف بالعربية حقول إلزامية.',
          messageEn: 'Category code and Arabic name are required.',
        ),
      );
    }

    return _repository.createCategory(
      accessContext: accessContext,
      category: CategoryEntity(
        id: IdGenerator.newUuidV7(),
        companyId: companyId,
        parentId: parentId,
        code: code.trim().toUpperCase(),
        nameAr: nameAr.trim(),
        nameEn: nameEn?.trim(),
      ),
    );
  }

  Future<Either<Failure, UnitOfMeasureEntity>> createUnit({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    bool allowDecimalQty = false,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (code.trim().isEmpty || nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_UNIT',
          messageAr: 'رمز الوحدة واسم الوحدة بالعربية حقول إلزامية.',
          messageEn: 'Unit code and Arabic name are required.',
        ),
      );
    }

    return _repository.createUnit(
      accessContext: accessContext,
      unit: UnitOfMeasureEntity(
        id: IdGenerator.newUuidV7(),
        companyId: companyId,
        code: code.trim().toUpperCase(),
        nameAr: nameAr.trim(),
        nameEn: nameEn?.trim(),
        allowDecimalQty: allowDecimalQty,
      ),
    );
  }

  /// Creates a Product along with its default Variant and optional Primary Barcode.
  Future<Either<Failure, ProductAggregate>> createProduct({
    required AccessContext accessContext,
    required String companyId,
    String? categoryId,
    required String baseUnitId,
    required bool baseUnitAllowsDecimals,
    required String sku,
    required String nameAr,
    String? nameEn,
    String? description,
    bool trackInventory = true,
    bool hasVariants = false,
    bool trackExpiry = false,
    int taxRateBps = 1500,
    bool isTaxInclusive = true,
    required int purchasePriceMinor,
    required int salePriceMinor,
    int minSalePriceMinor = 0,
    int reorderLevelScaled = 0,
    String? primaryBarcode,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (sku.trim().isEmpty || nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_PRODUCT_INPUT',
          messageAr: 'الرمز الداخلي للصنف (SKU) واسم الصنف بالعربية حقول إلزامية.',
          messageEn: 'Internal product SKU and Arabic name are required.',
        ),
      );
    }

    if (purchasePriceMinor < 0 ||
        salePriceMinor < 0 ||
        minSalePriceMinor < 0 ||
        taxRateBps < 0 ||
        reorderLevelScaled < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_PRICE_OR_THRESHOLD',
          messageAr: 'لا يمكن أن تكون الأسعار أو حد إعادة الطلب أو الضريبة قيماً سالبة.',
          messageEn: 'Prices, tax rate, and reorder threshold cannot be negative.',
        ),
      );
    }

    if (minSalePriceMinor > salePriceMinor) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MIN_PRICE_EXCEEDS_SALE_PRICE',
          messageAr: 'الحد الأدنى لسعر البيع لا يمكن أن يتجاوز سعر البيع الأساسي.',
          messageEn: 'Minimum selling price cannot exceed the standard selling price.',
        ),
      );
    }

    String? normalizedBarcode;
    if (primaryBarcode != null && primaryBarcode.trim().isNotEmpty) {
      final barcodeCheck = validateBarcodeFormat(primaryBarcode);
      if (barcodeCheck.isLeft()) {
        return barcodeCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
      }
      normalizedBarcode = barcodeCheck.getRight().toNullable();
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final productId = IdGenerator.newUuidV7();
    final defaultVariantId = IdGenerator.newUuidV7();

    final product = ProductEntity(
      id: productId,
      companyId: companyId,
      categoryId: categoryId,
      baseUnitId: baseUnitId,
      sku: sku.trim().toUpperCase(),
      nameAr: nameAr.trim(),
      nameEn: nameEn?.trim(),
      description: description?.trim(),
      trackInventory: trackInventory,
      hasVariants: hasVariants,
      trackExpiry: trackExpiry,
      taxRateBps: taxRateBps,
      isTaxInclusive: isTaxInclusive,
      reorderLevelScaled: reorderLevelScaled,
      isActive: true,
      createdAt: now,
    );

    final defaultVariant = ProductVariantEntity(
      id: defaultVariantId,
      companyId: companyId,
      productId: productId,
      variantCode: 'DEFAULT',
      nameAr: nameAr.trim(),
      nameEn: nameEn?.trim(),
      purchasePriceMinor: purchasePriceMinor,
      salePriceMinor: salePriceMinor,
      minSalePriceMinor: minSalePriceMinor,
      reorderLevelScaled: reorderLevelScaled,
    );

    final barcodes = <ProductBarcodeEntity>[
      if (normalizedBarcode != null)
        ProductBarcodeEntity(
          id: IdGenerator.newUuidV7(),
          companyId: companyId,
          productId: productId,
          variantId: defaultVariantId,
          unitId: baseUnitId,
          barcode: normalizedBarcode,
          conversionFactorScaled: AppConstants.quantityScaleFactor, // 1.0000
          unitPurchasePriceMinor: purchasePriceMinor,
          unitSalePriceMinor: salePriceMinor,
          isPrimary: true,
        ),
    ];

    return _repository.createProductAggregate(
      accessContext: accessContext,
      product: product,
      variants: [defaultVariant],
      barcodes: barcodes,
    );
  }

  /// Updates product metadata without silently changing warehouse stock balances.
  Future<Either<Failure, ProductEntity>> updateProductMetadata({
    required AccessContext accessContext,
    required ProductEntity updatedProduct,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: updatedProduct.companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (updatedProduct.sku.trim().isEmpty ||
        updatedProduct.nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_PRODUCT_UPDATE',
          messageAr: 'رمز الصنف واسم الصنف بالعربية حقول إلزامية.',
          messageEn: 'Product SKU and Arabic name are required.',
        ),
      );
    }

    if (updatedProduct.reorderLevelScaled < 0 ||
        updatedProduct.taxRateBps < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_THRESHOLD',
          messageAr: 'حد إعادة الطلب ونسبة الضريبة لا يمكن أن تكون سالبة.',
          messageEn: 'Reorder threshold and tax rate cannot be negative.',
        ),
      );
    }

    return _repository.updateProductMetadata(
      accessContext: accessContext,
      product: updatedProduct,
    );
  }

  Future<Either<Failure, ProductEntity>> setProductActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String productId,
    required bool isActive,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    return _repository.setProductActiveStatus(
      accessContext: accessContext,
      companyId: companyId,
      productId: productId,
      isActive: isActive,
    );
  }

  /// Adds a new variant (such as clothing Size/Color) to a Product.
  Future<Either<Failure, ProductVariantEntity>> addVariant({
    required AccessContext accessContext,
    required String companyId,
    required String productId,
    required String variantCode,
    required String nameAr,
    String? nameEn,
    String? sizeLabel,
    String? colorLabel,
    required int purchasePriceMinor,
    required int salePriceMinor,
    int minSalePriceMinor = 0,
    int reorderLevelScaled = 0,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (variantCode.trim().isEmpty || nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_VARIANT_INPUT',
          messageAr: 'رمز المتغير واسم المتغير حقول إلزامية.',
          messageEn: 'Variant code and Arabic name are required.',
        ),
      );
    }

    if (purchasePriceMinor < 0 ||
        salePriceMinor < 0 ||
        minSalePriceMinor < 0 ||
        reorderLevelScaled < 0 ||
        minSalePriceMinor > salePriceMinor) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_VARIANT_PRICES',
          messageAr: 'أسعار المتغير أو حد إعادة الطلب غير صالحة.',
          messageEn: 'Invalid variant prices or reorder threshold.',
        ),
      );
    }

    final variant = ProductVariantEntity(
      id: IdGenerator.newUuidV7(),
      companyId: companyId,
      productId: productId,
      variantCode: variantCode.trim().toUpperCase(),
      nameAr: nameAr.trim(),
      nameEn: nameEn?.trim(),
      sizeLabel: sizeLabel?.trim(),
      colorLabel: colorLabel?.trim(),
      purchasePriceMinor: purchasePriceMinor,
      salePriceMinor: salePriceMinor,
      minSalePriceMinor: minSalePriceMinor,
      reorderLevelScaled: reorderLevelScaled,
    );

    return _repository.addVariant(
      accessContext: accessContext,
      variant: variant,
    );
  }

  /// Adds a barcode (base unit or multi-unit packaging barcode) with explicit conversion validation.
  Future<Either<Failure, ProductBarcodeEntity>> addBarcode({
    required AccessContext accessContext,
    required String companyId,
    required String productId,
    required String variantId,
    required String unitId,
    required bool baseUnitAllowsDecimals,
    required String rawBarcode,
    required int conversionFactorScaled,
    required int unitPurchasePriceMinor,
    required int unitSalePriceMinor,
    bool isPrimary = false,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.catalogManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    final barcodeCheck = validateBarcodeFormat(rawBarcode);
    if (barcodeCheck.isLeft()) {
      return barcodeCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (!UnitConversionCalculator.isValidConversionFactor(
      conversionFactorScaled: conversionFactorScaled,
      baseUnitAllowsDecimals: baseUnitAllowsDecimals,
    )) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_UNIT_CONVERSION',
          messageAr:
              'معامل تحويل الوحدة غير صالح (يجب أن يكون أكبر من الصفر، ومضاعفاً صحيحاً للوحدات غير الكسرية).',
          messageEn:
              'Invalid unit conversion factor (must be > 0 and an integer multiple for discrete base units).',
        ),
      );
    }

    if (unitPurchasePriceMinor < 0 || unitSalePriceMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_BARCODE_PRICE',
          messageAr: 'أسعار وحدة الباركود لا يمكن أن تكون سالبة.',
          messageEn: 'Barcode unit prices cannot be negative.',
        ),
      );
    }

    final barcodeEntity = ProductBarcodeEntity(
      id: IdGenerator.newUuidV7(),
      companyId: companyId,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      barcode: barcodeCheck.getRight().toNullable()!,
      conversionFactorScaled: conversionFactorScaled,
      unitPurchasePriceMinor: unitPurchasePriceMinor,
      unitSalePriceMinor: unitSalePriceMinor,
      isPrimary: isPrimary,
    );

    return _repository.addBarcode(
      accessContext: accessContext,
      barcode: barcodeEntity,
    );
  }
}
