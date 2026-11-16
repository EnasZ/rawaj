import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';

/// Repository contract for Product Catalog, Categories, Units, Variants,
/// Barcodes, and Catalog JSON Import/Export.
abstract interface class ICatalogRepository {
  Future<Either<Failure, List<CategoryEntity>>> getCategories({
    required AccessContext accessContext,
    required String companyId,
  });

  Future<Either<Failure, CategoryEntity>> createCategory({
    required AccessContext accessContext,
    required CategoryEntity category,
  });

  Future<Either<Failure, List<UnitOfMeasureEntity>>> getUnits({
    required AccessContext accessContext,
    required String companyId,
  });

  Future<Either<Failure, UnitOfMeasureEntity>> createUnit({
    required AccessContext accessContext,
    required UnitOfMeasureEntity unit,
  });

  Future<Either<Failure, List<ProductAggregate>>> searchProducts({
    required AccessContext accessContext,
    String? companyId,
    ProductFilterQuery filter = const ProductFilterQuery(),
  });

  Future<Either<Failure, ProductAggregate>> createProductAggregate({
    required AccessContext accessContext,
    required ProductEntity product,
    required List<ProductVariantEntity> variants,
    required List<ProductBarcodeEntity> barcodes,
  });

  /// Updates product metadata without altering stock balances or historical invoice lines.
  Future<Either<Failure, ProductEntity>> updateProductMetadata({
    required AccessContext accessContext,
    required ProductEntity product,
  });

  Future<Either<Failure, ProductEntity>> updateProduct({
    required AccessContext accessContext,
    required ProductEntity product,
    ProductVariantEntity? defaultVariantPriceUpdate,
  });

  Future<Either<Failure, ProductEntity>> setProductActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String productId,
    required bool isActive,
  });

  Future<Either<Failure, ProductVariantEntity>> addVariant({
    required AccessContext accessContext,
    required ProductVariantEntity variant,
  });

  Future<Either<Failure, ProductBarcodeEntity>> addBarcode({
    required AccessContext accessContext,
    required ProductBarcodeEntity barcode,
  });

  Future<Either<Failure, BarcodeResolutionResult?>> resolveBarcode({
    required AccessContext accessContext,
    required String companyId,
    String? scannedBarcode,
    String? barcode,
  });

  /// Exports the company's categories, units, products, variants, and barcodes to JSON.
  Future<Either<Failure, String>> exportCatalogJson({
    required AccessContext accessContext,
    required String companyId,
  });
}
