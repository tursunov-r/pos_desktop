// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ProductCacheTable extends ProductCache
    with TableInfo<$ProductCacheTable, ProductCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProductCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unitPriceMeta = const VerificationMeta(
    'unitPrice',
  );
  @override
  late final GeneratedColumn<double> unitPrice = GeneratedColumn<double>(
    'unit_price',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _currentStockMeta = const VerificationMeta(
    'currentStock',
  );
  @override
  late final GeneratedColumn<int> currentStock = GeneratedColumn<int>(
    'current_stock',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _taxMeta = const VerificationMeta('tax');
  @override
  late final GeneratedColumn<double> tax = GeneratedColumn<double>(
    'tax',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _taxModelMeta = const VerificationMeta(
    'taxModel',
  );
  @override
  late final GeneratedColumn<String> taxModel = GeneratedColumn<String>(
    'tax_model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _variationMeta = const VerificationMeta(
    'variation',
  );
  @override
  late final GeneratedColumn<String> variation = GeneratedColumn<String>(
    'variation',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    productId,
    code,
    name,
    unitPrice,
    currentStock,
    tax,
    taxModel,
    variation,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'product_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('unit_price')) {
      context.handle(
        _unitPriceMeta,
        unitPrice.isAcceptableOrUnknown(data['unit_price']!, _unitPriceMeta),
      );
    } else if (isInserting) {
      context.missing(_unitPriceMeta);
    }
    if (data.containsKey('current_stock')) {
      context.handle(
        _currentStockMeta,
        currentStock.isAcceptableOrUnknown(
          data['current_stock']!,
          _currentStockMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_currentStockMeta);
    }
    if (data.containsKey('tax')) {
      context.handle(
        _taxMeta,
        tax.isAcceptableOrUnknown(data['tax']!, _taxMeta),
      );
    } else if (isInserting) {
      context.missing(_taxMeta);
    }
    if (data.containsKey('tax_model')) {
      context.handle(
        _taxModelMeta,
        taxModel.isAcceptableOrUnknown(data['tax_model']!, _taxModelMeta),
      );
    } else if (isInserting) {
      context.missing(_taxModelMeta);
    }
    if (data.containsKey('variation')) {
      context.handle(
        _variationMeta,
        variation.isAcceptableOrUnknown(data['variation']!, _variationMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {productId};
  @override
  ProductCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductCacheData(
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      unitPrice: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}unit_price'],
      )!,
      currentStock: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}current_stock'],
      )!,
      tax: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}tax'],
      )!,
      taxModel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tax_model'],
      )!,
      variation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}variation'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ProductCacheTable createAlias(String alias) {
    return $ProductCacheTable(attachedDatabase, alias);
  }
}

class ProductCacheData extends DataClass
    implements Insertable<ProductCacheData> {
  final int productId;
  final String code;
  final String name;
  final double unitPrice;
  final int currentStock;
  final double tax;
  final String taxModel;
  final String? variation;
  final DateTime updatedAt;
  const ProductCacheData({
    required this.productId,
    required this.code,
    required this.name,
    required this.unitPrice,
    required this.currentStock,
    required this.tax,
    required this.taxModel,
    this.variation,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['product_id'] = Variable<int>(productId);
    map['code'] = Variable<String>(code);
    map['name'] = Variable<String>(name);
    map['unit_price'] = Variable<double>(unitPrice);
    map['current_stock'] = Variable<int>(currentStock);
    map['tax'] = Variable<double>(tax);
    map['tax_model'] = Variable<String>(taxModel);
    if (!nullToAbsent || variation != null) {
      map['variation'] = Variable<String>(variation);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  ProductCacheCompanion toCompanion(bool nullToAbsent) {
    return ProductCacheCompanion(
      productId: Value(productId),
      code: Value(code),
      name: Value(name),
      unitPrice: Value(unitPrice),
      currentStock: Value(currentStock),
      tax: Value(tax),
      taxModel: Value(taxModel),
      variation: variation == null && nullToAbsent
          ? const Value.absent()
          : Value(variation),
      updatedAt: Value(updatedAt),
    );
  }

  factory ProductCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductCacheData(
      productId: serializer.fromJson<int>(json['productId']),
      code: serializer.fromJson<String>(json['code']),
      name: serializer.fromJson<String>(json['name']),
      unitPrice: serializer.fromJson<double>(json['unitPrice']),
      currentStock: serializer.fromJson<int>(json['currentStock']),
      tax: serializer.fromJson<double>(json['tax']),
      taxModel: serializer.fromJson<String>(json['taxModel']),
      variation: serializer.fromJson<String?>(json['variation']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'productId': serializer.toJson<int>(productId),
      'code': serializer.toJson<String>(code),
      'name': serializer.toJson<String>(name),
      'unitPrice': serializer.toJson<double>(unitPrice),
      'currentStock': serializer.toJson<int>(currentStock),
      'tax': serializer.toJson<double>(tax),
      'taxModel': serializer.toJson<String>(taxModel),
      'variation': serializer.toJson<String?>(variation),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  ProductCacheData copyWith({
    int? productId,
    String? code,
    String? name,
    double? unitPrice,
    int? currentStock,
    double? tax,
    String? taxModel,
    Value<String?> variation = const Value.absent(),
    DateTime? updatedAt,
  }) => ProductCacheData(
    productId: productId ?? this.productId,
    code: code ?? this.code,
    name: name ?? this.name,
    unitPrice: unitPrice ?? this.unitPrice,
    currentStock: currentStock ?? this.currentStock,
    tax: tax ?? this.tax,
    taxModel: taxModel ?? this.taxModel,
    variation: variation.present ? variation.value : this.variation,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ProductCacheData copyWithCompanion(ProductCacheCompanion data) {
    return ProductCacheData(
      productId: data.productId.present ? data.productId.value : this.productId,
      code: data.code.present ? data.code.value : this.code,
      name: data.name.present ? data.name.value : this.name,
      unitPrice: data.unitPrice.present ? data.unitPrice.value : this.unitPrice,
      currentStock: data.currentStock.present
          ? data.currentStock.value
          : this.currentStock,
      tax: data.tax.present ? data.tax.value : this.tax,
      taxModel: data.taxModel.present ? data.taxModel.value : this.taxModel,
      variation: data.variation.present ? data.variation.value : this.variation,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductCacheData(')
          ..write('productId: $productId, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('unitPrice: $unitPrice, ')
          ..write('currentStock: $currentStock, ')
          ..write('tax: $tax, ')
          ..write('taxModel: $taxModel, ')
          ..write('variation: $variation, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    productId,
    code,
    name,
    unitPrice,
    currentStock,
    tax,
    taxModel,
    variation,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductCacheData &&
          other.productId == this.productId &&
          other.code == this.code &&
          other.name == this.name &&
          other.unitPrice == this.unitPrice &&
          other.currentStock == this.currentStock &&
          other.tax == this.tax &&
          other.taxModel == this.taxModel &&
          other.variation == this.variation &&
          other.updatedAt == this.updatedAt);
}

class ProductCacheCompanion extends UpdateCompanion<ProductCacheData> {
  final Value<int> productId;
  final Value<String> code;
  final Value<String> name;
  final Value<double> unitPrice;
  final Value<int> currentStock;
  final Value<double> tax;
  final Value<String> taxModel;
  final Value<String?> variation;
  final Value<DateTime> updatedAt;
  const ProductCacheCompanion({
    this.productId = const Value.absent(),
    this.code = const Value.absent(),
    this.name = const Value.absent(),
    this.unitPrice = const Value.absent(),
    this.currentStock = const Value.absent(),
    this.tax = const Value.absent(),
    this.taxModel = const Value.absent(),
    this.variation = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  ProductCacheCompanion.insert({
    this.productId = const Value.absent(),
    required String code,
    required String name,
    required double unitPrice,
    required int currentStock,
    required double tax,
    required String taxModel,
    this.variation = const Value.absent(),
    required DateTime updatedAt,
  }) : code = Value(code),
       name = Value(name),
       unitPrice = Value(unitPrice),
       currentStock = Value(currentStock),
       tax = Value(tax),
       taxModel = Value(taxModel),
       updatedAt = Value(updatedAt);
  static Insertable<ProductCacheData> custom({
    Expression<int>? productId,
    Expression<String>? code,
    Expression<String>? name,
    Expression<double>? unitPrice,
    Expression<int>? currentStock,
    Expression<double>? tax,
    Expression<String>? taxModel,
    Expression<String>? variation,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (productId != null) 'product_id': productId,
      if (code != null) 'code': code,
      if (name != null) 'name': name,
      if (unitPrice != null) 'unit_price': unitPrice,
      if (currentStock != null) 'current_stock': currentStock,
      if (tax != null) 'tax': tax,
      if (taxModel != null) 'tax_model': taxModel,
      if (variation != null) 'variation': variation,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  ProductCacheCompanion copyWith({
    Value<int>? productId,
    Value<String>? code,
    Value<String>? name,
    Value<double>? unitPrice,
    Value<int>? currentStock,
    Value<double>? tax,
    Value<String>? taxModel,
    Value<String?>? variation,
    Value<DateTime>? updatedAt,
  }) {
    return ProductCacheCompanion(
      productId: productId ?? this.productId,
      code: code ?? this.code,
      name: name ?? this.name,
      unitPrice: unitPrice ?? this.unitPrice,
      currentStock: currentStock ?? this.currentStock,
      tax: tax ?? this.tax,
      taxModel: taxModel ?? this.taxModel,
      variation: variation ?? this.variation,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (unitPrice.present) {
      map['unit_price'] = Variable<double>(unitPrice.value);
    }
    if (currentStock.present) {
      map['current_stock'] = Variable<int>(currentStock.value);
    }
    if (tax.present) {
      map['tax'] = Variable<double>(tax.value);
    }
    if (taxModel.present) {
      map['tax_model'] = Variable<String>(taxModel.value);
    }
    if (variation.present) {
      map['variation'] = Variable<String>(variation.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductCacheCompanion(')
          ..write('productId: $productId, ')
          ..write('code: $code, ')
          ..write('name: $name, ')
          ..write('unitPrice: $unitPrice, ')
          ..write('currentStock: $currentStock, ')
          ..write('tax: $tax, ')
          ..write('taxModel: $taxModel, ')
          ..write('variation: $variation, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $WarehouseStockCacheTable extends WarehouseStockCache
    with TableInfo<$WarehouseStockCacheTable, WarehouseStockCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WarehouseStockCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _warehouseIdMeta = const VerificationMeta(
    'warehouseId',
  );
  @override
  late final GeneratedColumn<int> warehouseId = GeneratedColumn<int>(
    'warehouse_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<int> productId = GeneratedColumn<int>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _variantMeta = const VerificationMeta(
    'variant',
  );
  @override
  late final GeneratedColumn<String> variant = GeneratedColumn<String>(
    'variant',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _systemQtyMeta = const VerificationMeta(
    'systemQty',
  );
  @override
  late final GeneratedColumn<int> systemQty = GeneratedColumn<int>(
    'system_qty',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productNameMeta = const VerificationMeta(
    'productName',
  );
  @override
  late final GeneratedColumn<String> productName = GeneratedColumn<String>(
    'product_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productCodeMeta = const VerificationMeta(
    'productCode',
  );
  @override
  late final GeneratedColumn<String> productCode = GeneratedColumn<String>(
    'product_code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    warehouseId,
    productId,
    variant,
    systemQty,
    productName,
    productCode,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'warehouse_stock_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<WarehouseStockCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('warehouse_id')) {
      context.handle(
        _warehouseIdMeta,
        warehouseId.isAcceptableOrUnknown(
          data['warehouse_id']!,
          _warehouseIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_warehouseIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('variant')) {
      context.handle(
        _variantMeta,
        variant.isAcceptableOrUnknown(data['variant']!, _variantMeta),
      );
    } else if (isInserting) {
      context.missing(_variantMeta);
    }
    if (data.containsKey('system_qty')) {
      context.handle(
        _systemQtyMeta,
        systemQty.isAcceptableOrUnknown(data['system_qty']!, _systemQtyMeta),
      );
    } else if (isInserting) {
      context.missing(_systemQtyMeta);
    }
    if (data.containsKey('product_name')) {
      context.handle(
        _productNameMeta,
        productName.isAcceptableOrUnknown(
          data['product_name']!,
          _productNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_productNameMeta);
    }
    if (data.containsKey('product_code')) {
      context.handle(
        _productCodeMeta,
        productCode.isAcceptableOrUnknown(
          data['product_code']!,
          _productCodeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_productCodeMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {warehouseId, productId, variant};
  @override
  WarehouseStockCacheData map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WarehouseStockCacheData(
      warehouseId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}warehouse_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}product_id'],
      )!,
      variant: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}variant'],
      )!,
      systemQty: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}system_qty'],
      )!,
      productName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_name'],
      )!,
      productCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_code'],
      )!,
    );
  }

  @override
  $WarehouseStockCacheTable createAlias(String alias) {
    return $WarehouseStockCacheTable(attachedDatabase, alias);
  }
}

class WarehouseStockCacheData extends DataClass
    implements Insertable<WarehouseStockCacheData> {
  final int warehouseId;
  final int productId;
  final String variant;
  final int systemQty;
  final String productName;
  final String productCode;
  const WarehouseStockCacheData({
    required this.warehouseId,
    required this.productId,
    required this.variant,
    required this.systemQty,
    required this.productName,
    required this.productCode,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['warehouse_id'] = Variable<int>(warehouseId);
    map['product_id'] = Variable<int>(productId);
    map['variant'] = Variable<String>(variant);
    map['system_qty'] = Variable<int>(systemQty);
    map['product_name'] = Variable<String>(productName);
    map['product_code'] = Variable<String>(productCode);
    return map;
  }

  WarehouseStockCacheCompanion toCompanion(bool nullToAbsent) {
    return WarehouseStockCacheCompanion(
      warehouseId: Value(warehouseId),
      productId: Value(productId),
      variant: Value(variant),
      systemQty: Value(systemQty),
      productName: Value(productName),
      productCode: Value(productCode),
    );
  }

  factory WarehouseStockCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WarehouseStockCacheData(
      warehouseId: serializer.fromJson<int>(json['warehouseId']),
      productId: serializer.fromJson<int>(json['productId']),
      variant: serializer.fromJson<String>(json['variant']),
      systemQty: serializer.fromJson<int>(json['systemQty']),
      productName: serializer.fromJson<String>(json['productName']),
      productCode: serializer.fromJson<String>(json['productCode']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'warehouseId': serializer.toJson<int>(warehouseId),
      'productId': serializer.toJson<int>(productId),
      'variant': serializer.toJson<String>(variant),
      'systemQty': serializer.toJson<int>(systemQty),
      'productName': serializer.toJson<String>(productName),
      'productCode': serializer.toJson<String>(productCode),
    };
  }

  WarehouseStockCacheData copyWith({
    int? warehouseId,
    int? productId,
    String? variant,
    int? systemQty,
    String? productName,
    String? productCode,
  }) => WarehouseStockCacheData(
    warehouseId: warehouseId ?? this.warehouseId,
    productId: productId ?? this.productId,
    variant: variant ?? this.variant,
    systemQty: systemQty ?? this.systemQty,
    productName: productName ?? this.productName,
    productCode: productCode ?? this.productCode,
  );
  WarehouseStockCacheData copyWithCompanion(WarehouseStockCacheCompanion data) {
    return WarehouseStockCacheData(
      warehouseId: data.warehouseId.present
          ? data.warehouseId.value
          : this.warehouseId,
      productId: data.productId.present ? data.productId.value : this.productId,
      variant: data.variant.present ? data.variant.value : this.variant,
      systemQty: data.systemQty.present ? data.systemQty.value : this.systemQty,
      productName: data.productName.present
          ? data.productName.value
          : this.productName,
      productCode: data.productCode.present
          ? data.productCode.value
          : this.productCode,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WarehouseStockCacheData(')
          ..write('warehouseId: $warehouseId, ')
          ..write('productId: $productId, ')
          ..write('variant: $variant, ')
          ..write('systemQty: $systemQty, ')
          ..write('productName: $productName, ')
          ..write('productCode: $productCode')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    warehouseId,
    productId,
    variant,
    systemQty,
    productName,
    productCode,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WarehouseStockCacheData &&
          other.warehouseId == this.warehouseId &&
          other.productId == this.productId &&
          other.variant == this.variant &&
          other.systemQty == this.systemQty &&
          other.productName == this.productName &&
          other.productCode == this.productCode);
}

class WarehouseStockCacheCompanion
    extends UpdateCompanion<WarehouseStockCacheData> {
  final Value<int> warehouseId;
  final Value<int> productId;
  final Value<String> variant;
  final Value<int> systemQty;
  final Value<String> productName;
  final Value<String> productCode;
  final Value<int> rowid;
  const WarehouseStockCacheCompanion({
    this.warehouseId = const Value.absent(),
    this.productId = const Value.absent(),
    this.variant = const Value.absent(),
    this.systemQty = const Value.absent(),
    this.productName = const Value.absent(),
    this.productCode = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WarehouseStockCacheCompanion.insert({
    required int warehouseId,
    required int productId,
    required String variant,
    required int systemQty,
    required String productName,
    required String productCode,
    this.rowid = const Value.absent(),
  }) : warehouseId = Value(warehouseId),
       productId = Value(productId),
       variant = Value(variant),
       systemQty = Value(systemQty),
       productName = Value(productName),
       productCode = Value(productCode);
  static Insertable<WarehouseStockCacheData> custom({
    Expression<int>? warehouseId,
    Expression<int>? productId,
    Expression<String>? variant,
    Expression<int>? systemQty,
    Expression<String>? productName,
    Expression<String>? productCode,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (warehouseId != null) 'warehouse_id': warehouseId,
      if (productId != null) 'product_id': productId,
      if (variant != null) 'variant': variant,
      if (systemQty != null) 'system_qty': systemQty,
      if (productName != null) 'product_name': productName,
      if (productCode != null) 'product_code': productCode,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WarehouseStockCacheCompanion copyWith({
    Value<int>? warehouseId,
    Value<int>? productId,
    Value<String>? variant,
    Value<int>? systemQty,
    Value<String>? productName,
    Value<String>? productCode,
    Value<int>? rowid,
  }) {
    return WarehouseStockCacheCompanion(
      warehouseId: warehouseId ?? this.warehouseId,
      productId: productId ?? this.productId,
      variant: variant ?? this.variant,
      systemQty: systemQty ?? this.systemQty,
      productName: productName ?? this.productName,
      productCode: productCode ?? this.productCode,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (warehouseId.present) {
      map['warehouse_id'] = Variable<int>(warehouseId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<int>(productId.value);
    }
    if (variant.present) {
      map['variant'] = Variable<String>(variant.value);
    }
    if (systemQty.present) {
      map['system_qty'] = Variable<int>(systemQty.value);
    }
    if (productName.present) {
      map['product_name'] = Variable<String>(productName.value);
    }
    if (productCode.present) {
      map['product_code'] = Variable<String>(productCode.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WarehouseStockCacheCompanion(')
          ..write('warehouseId: $warehouseId, ')
          ..write('productId: $productId, ')
          ..write('variant: $variant, ')
          ..write('systemQty: $systemQty, ')
          ..write('productName: $productName, ')
          ..write('productCode: $productCode, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxSaleTable extends OutboxSale
    with TableInfo<$OutboxSaleTable, OutboxSaleData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxSaleTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _clientActionIdMeta = const VerificationMeta(
    'clientActionId',
  );
  @override
  late final GeneratedColumn<String> clientActionId = GeneratedColumn<String>(
    'client_action_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _orderIdMeta = const VerificationMeta(
    'orderId',
  );
  @override
  late final GeneratedColumn<int> orderId = GeneratedColumn<int>(
    'order_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _needsAttentionMeta = const VerificationMeta(
    'needsAttention',
  );
  @override
  late final GeneratedColumn<bool> needsAttention = GeneratedColumn<bool>(
    'needs_attention',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("needs_attention" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _adminIdMeta = const VerificationMeta(
    'adminId',
  );
  @override
  late final GeneratedColumn<int> adminId = GeneratedColumn<int>(
    'admin_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    clientActionId,
    payloadJson,
    createdAt,
    syncedAt,
    orderId,
    needsAttention,
    adminId,
    lastError,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox_sale';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxSaleData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('client_action_id')) {
      context.handle(
        _clientActionIdMeta,
        clientActionId.isAcceptableOrUnknown(
          data['client_action_id']!,
          _clientActionIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientActionIdMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('order_id')) {
      context.handle(
        _orderIdMeta,
        orderId.isAcceptableOrUnknown(data['order_id']!, _orderIdMeta),
      );
    }
    if (data.containsKey('needs_attention')) {
      context.handle(
        _needsAttentionMeta,
        needsAttention.isAcceptableOrUnknown(
          data['needs_attention']!,
          _needsAttentionMeta,
        ),
      );
    }
    if (data.containsKey('admin_id')) {
      context.handle(
        _adminIdMeta,
        adminId.isAcceptableOrUnknown(data['admin_id']!, _adminIdMeta),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {clientActionId};
  @override
  OutboxSaleData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxSaleData(
      clientActionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_action_id'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}synced_at'],
      ),
      orderId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}order_id'],
      ),
      needsAttention: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}needs_attention'],
      )!,
      adminId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}admin_id'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
    );
  }

  @override
  $OutboxSaleTable createAlias(String alias) {
    return $OutboxSaleTable(attachedDatabase, alias);
  }
}

class OutboxSaleData extends DataClass implements Insertable<OutboxSaleData> {
  final String clientActionId;
  final String payloadJson;
  final DateTime createdAt;
  final DateTime? syncedAt;
  final int? orderId;
  final bool needsAttention;

  /// Who made the sale - it's replayed with THAT admin's session, so it is
  /// attributed (and lands in the cash register of their shift) correctly
  /// even if another employee is logged in when the sync happens. Null for
  /// rows queued before schema v2 (synced as whoever is logged in).
  final int? adminId;

  /// Last server/network error for this row, shown in the sync status.
  final String? lastError;
  const OutboxSaleData({
    required this.clientActionId,
    required this.payloadJson,
    required this.createdAt,
    this.syncedAt,
    this.orderId,
    required this.needsAttention,
    this.adminId,
    this.lastError,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['client_action_id'] = Variable<String>(clientActionId);
    map['payload_json'] = Variable<String>(payloadJson);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    if (!nullToAbsent || orderId != null) {
      map['order_id'] = Variable<int>(orderId);
    }
    map['needs_attention'] = Variable<bool>(needsAttention);
    if (!nullToAbsent || adminId != null) {
      map['admin_id'] = Variable<int>(adminId);
    }
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    return map;
  }

  OutboxSaleCompanion toCompanion(bool nullToAbsent) {
    return OutboxSaleCompanion(
      clientActionId: Value(clientActionId),
      payloadJson: Value(payloadJson),
      createdAt: Value(createdAt),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      orderId: orderId == null && nullToAbsent
          ? const Value.absent()
          : Value(orderId),
      needsAttention: Value(needsAttention),
      adminId: adminId == null && nullToAbsent
          ? const Value.absent()
          : Value(adminId),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
    );
  }

  factory OutboxSaleData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxSaleData(
      clientActionId: serializer.fromJson<String>(json['clientActionId']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
      orderId: serializer.fromJson<int?>(json['orderId']),
      needsAttention: serializer.fromJson<bool>(json['needsAttention']),
      adminId: serializer.fromJson<int?>(json['adminId']),
      lastError: serializer.fromJson<String?>(json['lastError']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'clientActionId': serializer.toJson<String>(clientActionId),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
      'orderId': serializer.toJson<int?>(orderId),
      'needsAttention': serializer.toJson<bool>(needsAttention),
      'adminId': serializer.toJson<int?>(adminId),
      'lastError': serializer.toJson<String?>(lastError),
    };
  }

  OutboxSaleData copyWith({
    String? clientActionId,
    String? payloadJson,
    DateTime? createdAt,
    Value<DateTime?> syncedAt = const Value.absent(),
    Value<int?> orderId = const Value.absent(),
    bool? needsAttention,
    Value<int?> adminId = const Value.absent(),
    Value<String?> lastError = const Value.absent(),
  }) => OutboxSaleData(
    clientActionId: clientActionId ?? this.clientActionId,
    payloadJson: payloadJson ?? this.payloadJson,
    createdAt: createdAt ?? this.createdAt,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    orderId: orderId.present ? orderId.value : this.orderId,
    needsAttention: needsAttention ?? this.needsAttention,
    adminId: adminId.present ? adminId.value : this.adminId,
    lastError: lastError.present ? lastError.value : this.lastError,
  );
  OutboxSaleData copyWithCompanion(OutboxSaleCompanion data) {
    return OutboxSaleData(
      clientActionId: data.clientActionId.present
          ? data.clientActionId.value
          : this.clientActionId,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      orderId: data.orderId.present ? data.orderId.value : this.orderId,
      needsAttention: data.needsAttention.present
          ? data.needsAttention.value
          : this.needsAttention,
      adminId: data.adminId.present ? data.adminId.value : this.adminId,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxSaleData(')
          ..write('clientActionId: $clientActionId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('orderId: $orderId, ')
          ..write('needsAttention: $needsAttention, ')
          ..write('adminId: $adminId, ')
          ..write('lastError: $lastError')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    clientActionId,
    payloadJson,
    createdAt,
    syncedAt,
    orderId,
    needsAttention,
    adminId,
    lastError,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxSaleData &&
          other.clientActionId == this.clientActionId &&
          other.payloadJson == this.payloadJson &&
          other.createdAt == this.createdAt &&
          other.syncedAt == this.syncedAt &&
          other.orderId == this.orderId &&
          other.needsAttention == this.needsAttention &&
          other.adminId == this.adminId &&
          other.lastError == this.lastError);
}

class OutboxSaleCompanion extends UpdateCompanion<OutboxSaleData> {
  final Value<String> clientActionId;
  final Value<String> payloadJson;
  final Value<DateTime> createdAt;
  final Value<DateTime?> syncedAt;
  final Value<int?> orderId;
  final Value<bool> needsAttention;
  final Value<int?> adminId;
  final Value<String?> lastError;
  final Value<int> rowid;
  const OutboxSaleCompanion({
    this.clientActionId = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.orderId = const Value.absent(),
    this.needsAttention = const Value.absent(),
    this.adminId = const Value.absent(),
    this.lastError = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxSaleCompanion.insert({
    required String clientActionId,
    required String payloadJson,
    required DateTime createdAt,
    this.syncedAt = const Value.absent(),
    this.orderId = const Value.absent(),
    this.needsAttention = const Value.absent(),
    this.adminId = const Value.absent(),
    this.lastError = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : clientActionId = Value(clientActionId),
       payloadJson = Value(payloadJson),
       createdAt = Value(createdAt);
  static Insertable<OutboxSaleData> custom({
    Expression<String>? clientActionId,
    Expression<String>? payloadJson,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? syncedAt,
    Expression<int>? orderId,
    Expression<bool>? needsAttention,
    Expression<int>? adminId,
    Expression<String>? lastError,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (clientActionId != null) 'client_action_id': clientActionId,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (createdAt != null) 'created_at': createdAt,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (orderId != null) 'order_id': orderId,
      if (needsAttention != null) 'needs_attention': needsAttention,
      if (adminId != null) 'admin_id': adminId,
      if (lastError != null) 'last_error': lastError,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxSaleCompanion copyWith({
    Value<String>? clientActionId,
    Value<String>? payloadJson,
    Value<DateTime>? createdAt,
    Value<DateTime?>? syncedAt,
    Value<int?>? orderId,
    Value<bool>? needsAttention,
    Value<int?>? adminId,
    Value<String?>? lastError,
    Value<int>? rowid,
  }) {
    return OutboxSaleCompanion(
      clientActionId: clientActionId ?? this.clientActionId,
      payloadJson: payloadJson ?? this.payloadJson,
      createdAt: createdAt ?? this.createdAt,
      syncedAt: syncedAt ?? this.syncedAt,
      orderId: orderId ?? this.orderId,
      needsAttention: needsAttention ?? this.needsAttention,
      adminId: adminId ?? this.adminId,
      lastError: lastError ?? this.lastError,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (clientActionId.present) {
      map['client_action_id'] = Variable<String>(clientActionId.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (orderId.present) {
      map['order_id'] = Variable<int>(orderId.value);
    }
    if (needsAttention.present) {
      map['needs_attention'] = Variable<bool>(needsAttention.value);
    }
    if (adminId.present) {
      map['admin_id'] = Variable<int>(adminId.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxSaleCompanion(')
          ..write('clientActionId: $clientActionId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('orderId: $orderId, ')
          ..write('needsAttention: $needsAttention, ')
          ..write('adminId: $adminId, ')
          ..write('lastError: $lastError, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxRevisionItemTable extends OutboxRevisionItem
    with TableInfo<$OutboxRevisionItemTable, OutboxRevisionItemData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxRevisionItemTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _clientActionIdMeta = const VerificationMeta(
    'clientActionId',
  );
  @override
  late final GeneratedColumn<String> clientActionId = GeneratedColumn<String>(
    'client_action_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _warehouseIdMeta = const VerificationMeta(
    'warehouseId',
  );
  @override
  late final GeneratedColumn<int> warehouseId = GeneratedColumn<int>(
    'warehouse_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionIdMeta = const VerificationMeta(
    'revisionId',
  );
  @override
  late final GeneratedColumn<int> revisionId = GeneratedColumn<int>(
    'revision_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    clientActionId,
    warehouseId,
    revisionId,
    payloadJson,
    createdAt,
    syncedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox_revision_item';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxRevisionItemData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('client_action_id')) {
      context.handle(
        _clientActionIdMeta,
        clientActionId.isAcceptableOrUnknown(
          data['client_action_id']!,
          _clientActionIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientActionIdMeta);
    }
    if (data.containsKey('warehouse_id')) {
      context.handle(
        _warehouseIdMeta,
        warehouseId.isAcceptableOrUnknown(
          data['warehouse_id']!,
          _warehouseIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_warehouseIdMeta);
    }
    if (data.containsKey('revision_id')) {
      context.handle(
        _revisionIdMeta,
        revisionId.isAcceptableOrUnknown(data['revision_id']!, _revisionIdMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionIdMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {clientActionId};
  @override
  OutboxRevisionItemData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxRevisionItemData(
      clientActionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_action_id'],
      )!,
      warehouseId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}warehouse_id'],
      )!,
      revisionId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision_id'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}synced_at'],
      ),
    );
  }

  @override
  $OutboxRevisionItemTable createAlias(String alias) {
    return $OutboxRevisionItemTable(attachedDatabase, alias);
  }
}

class OutboxRevisionItemData extends DataClass
    implements Insertable<OutboxRevisionItemData> {
  final String clientActionId;
  final int warehouseId;
  final int revisionId;
  final String payloadJson;
  final DateTime createdAt;
  final DateTime? syncedAt;
  const OutboxRevisionItemData({
    required this.clientActionId,
    required this.warehouseId,
    required this.revisionId,
    required this.payloadJson,
    required this.createdAt,
    this.syncedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['client_action_id'] = Variable<String>(clientActionId);
    map['warehouse_id'] = Variable<int>(warehouseId);
    map['revision_id'] = Variable<int>(revisionId);
    map['payload_json'] = Variable<String>(payloadJson);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    return map;
  }

  OutboxRevisionItemCompanion toCompanion(bool nullToAbsent) {
    return OutboxRevisionItemCompanion(
      clientActionId: Value(clientActionId),
      warehouseId: Value(warehouseId),
      revisionId: Value(revisionId),
      payloadJson: Value(payloadJson),
      createdAt: Value(createdAt),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
    );
  }

  factory OutboxRevisionItemData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxRevisionItemData(
      clientActionId: serializer.fromJson<String>(json['clientActionId']),
      warehouseId: serializer.fromJson<int>(json['warehouseId']),
      revisionId: serializer.fromJson<int>(json['revisionId']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'clientActionId': serializer.toJson<String>(clientActionId),
      'warehouseId': serializer.toJson<int>(warehouseId),
      'revisionId': serializer.toJson<int>(revisionId),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
    };
  }

  OutboxRevisionItemData copyWith({
    String? clientActionId,
    int? warehouseId,
    int? revisionId,
    String? payloadJson,
    DateTime? createdAt,
    Value<DateTime?> syncedAt = const Value.absent(),
  }) => OutboxRevisionItemData(
    clientActionId: clientActionId ?? this.clientActionId,
    warehouseId: warehouseId ?? this.warehouseId,
    revisionId: revisionId ?? this.revisionId,
    payloadJson: payloadJson ?? this.payloadJson,
    createdAt: createdAt ?? this.createdAt,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
  );
  OutboxRevisionItemData copyWithCompanion(OutboxRevisionItemCompanion data) {
    return OutboxRevisionItemData(
      clientActionId: data.clientActionId.present
          ? data.clientActionId.value
          : this.clientActionId,
      warehouseId: data.warehouseId.present
          ? data.warehouseId.value
          : this.warehouseId,
      revisionId: data.revisionId.present
          ? data.revisionId.value
          : this.revisionId,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxRevisionItemData(')
          ..write('clientActionId: $clientActionId, ')
          ..write('warehouseId: $warehouseId, ')
          ..write('revisionId: $revisionId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('syncedAt: $syncedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    clientActionId,
    warehouseId,
    revisionId,
    payloadJson,
    createdAt,
    syncedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxRevisionItemData &&
          other.clientActionId == this.clientActionId &&
          other.warehouseId == this.warehouseId &&
          other.revisionId == this.revisionId &&
          other.payloadJson == this.payloadJson &&
          other.createdAt == this.createdAt &&
          other.syncedAt == this.syncedAt);
}

class OutboxRevisionItemCompanion
    extends UpdateCompanion<OutboxRevisionItemData> {
  final Value<String> clientActionId;
  final Value<int> warehouseId;
  final Value<int> revisionId;
  final Value<String> payloadJson;
  final Value<DateTime> createdAt;
  final Value<DateTime?> syncedAt;
  final Value<int> rowid;
  const OutboxRevisionItemCompanion({
    this.clientActionId = const Value.absent(),
    this.warehouseId = const Value.absent(),
    this.revisionId = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxRevisionItemCompanion.insert({
    required String clientActionId,
    required int warehouseId,
    required int revisionId,
    required String payloadJson,
    required DateTime createdAt,
    this.syncedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : clientActionId = Value(clientActionId),
       warehouseId = Value(warehouseId),
       revisionId = Value(revisionId),
       payloadJson = Value(payloadJson),
       createdAt = Value(createdAt);
  static Insertable<OutboxRevisionItemData> custom({
    Expression<String>? clientActionId,
    Expression<int>? warehouseId,
    Expression<int>? revisionId,
    Expression<String>? payloadJson,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? syncedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (clientActionId != null) 'client_action_id': clientActionId,
      if (warehouseId != null) 'warehouse_id': warehouseId,
      if (revisionId != null) 'revision_id': revisionId,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (createdAt != null) 'created_at': createdAt,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxRevisionItemCompanion copyWith({
    Value<String>? clientActionId,
    Value<int>? warehouseId,
    Value<int>? revisionId,
    Value<String>? payloadJson,
    Value<DateTime>? createdAt,
    Value<DateTime?>? syncedAt,
    Value<int>? rowid,
  }) {
    return OutboxRevisionItemCompanion(
      clientActionId: clientActionId ?? this.clientActionId,
      warehouseId: warehouseId ?? this.warehouseId,
      revisionId: revisionId ?? this.revisionId,
      payloadJson: payloadJson ?? this.payloadJson,
      createdAt: createdAt ?? this.createdAt,
      syncedAt: syncedAt ?? this.syncedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (clientActionId.present) {
      map['client_action_id'] = Variable<String>(clientActionId.value);
    }
    if (warehouseId.present) {
      map['warehouse_id'] = Variable<int>(warehouseId.value);
    }
    if (revisionId.present) {
      map['revision_id'] = Variable<int>(revisionId.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxRevisionItemCompanion(')
          ..write('clientActionId: $clientActionId, ')
          ..write('warehouseId: $warehouseId, ')
          ..write('revisionId: $revisionId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxShiftEventTable extends OutboxShiftEvent
    with TableInfo<$OutboxShiftEventTable, OutboxShiftEventData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxShiftEventTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _clientActionIdMeta = const VerificationMeta(
    'clientActionId',
  );
  @override
  late final GeneratedColumn<String> clientActionId = GeneratedColumn<String>(
    'client_action_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _adminIdMeta = const VerificationMeta(
    'adminId',
  );
  @override
  late final GeneratedColumn<int> adminId = GeneratedColumn<int>(
    'admin_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _warehouseIdMeta = const VerificationMeta(
    'warehouseId',
  );
  @override
  late final GeneratedColumn<int> warehouseId = GeneratedColumn<int>(
    'warehouse_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<DateTime> occurredAt = GeneratedColumn<DateTime>(
    'occurred_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<DateTime> syncedAt = GeneratedColumn<DateTime>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    clientActionId,
    adminId,
    type,
    warehouseId,
    occurredAt,
    syncedAt,
    lastError,
    payloadJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox_shift_event';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxShiftEventData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('client_action_id')) {
      context.handle(
        _clientActionIdMeta,
        clientActionId.isAcceptableOrUnknown(
          data['client_action_id']!,
          _clientActionIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_clientActionIdMeta);
    }
    if (data.containsKey('admin_id')) {
      context.handle(
        _adminIdMeta,
        adminId.isAcceptableOrUnknown(data['admin_id']!, _adminIdMeta),
      );
    } else if (isInserting) {
      context.missing(_adminIdMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('warehouse_id')) {
      context.handle(
        _warehouseIdMeta,
        warehouseId.isAcceptableOrUnknown(
          data['warehouse_id']!,
          _warehouseIdMeta,
        ),
      );
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_occurredAtMeta);
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {clientActionId};
  @override
  OutboxShiftEventData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxShiftEventData(
      clientActionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_action_id'],
      )!,
      adminId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}admin_id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      warehouseId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}warehouse_id'],
      ),
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}occurred_at'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}synced_at'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      ),
    );
  }

  @override
  $OutboxShiftEventTable createAlias(String alias) {
    return $OutboxShiftEventTable(attachedDatabase, alias);
  }
}

class OutboxShiftEventData extends DataClass
    implements Insertable<OutboxShiftEventData> {
  final String clientActionId;
  final int adminId;

  /// 'start' | 'end' | 'finish' (payout: `finish-work` with the offline
  /// estimate in [payloadJson])
  final String type;
  final int? warehouseId;

  /// When it really happened on the terminal (sent as `occurred_at`).
  final DateTime occurredAt;
  final DateTime? syncedAt;
  final String? lastError;

  /// Extra data of the event (the offline payout estimate of a 'finish').
  final String? payloadJson;
  const OutboxShiftEventData({
    required this.clientActionId,
    required this.adminId,
    required this.type,
    this.warehouseId,
    required this.occurredAt,
    this.syncedAt,
    this.lastError,
    this.payloadJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['client_action_id'] = Variable<String>(clientActionId);
    map['admin_id'] = Variable<int>(adminId);
    map['type'] = Variable<String>(type);
    if (!nullToAbsent || warehouseId != null) {
      map['warehouse_id'] = Variable<int>(warehouseId);
    }
    map['occurred_at'] = Variable<DateTime>(occurredAt);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<DateTime>(syncedAt);
    }
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    if (!nullToAbsent || payloadJson != null) {
      map['payload_json'] = Variable<String>(payloadJson);
    }
    return map;
  }

  OutboxShiftEventCompanion toCompanion(bool nullToAbsent) {
    return OutboxShiftEventCompanion(
      clientActionId: Value(clientActionId),
      adminId: Value(adminId),
      type: Value(type),
      warehouseId: warehouseId == null && nullToAbsent
          ? const Value.absent()
          : Value(warehouseId),
      occurredAt: Value(occurredAt),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      payloadJson: payloadJson == null && nullToAbsent
          ? const Value.absent()
          : Value(payloadJson),
    );
  }

  factory OutboxShiftEventData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxShiftEventData(
      clientActionId: serializer.fromJson<String>(json['clientActionId']),
      adminId: serializer.fromJson<int>(json['adminId']),
      type: serializer.fromJson<String>(json['type']),
      warehouseId: serializer.fromJson<int?>(json['warehouseId']),
      occurredAt: serializer.fromJson<DateTime>(json['occurredAt']),
      syncedAt: serializer.fromJson<DateTime?>(json['syncedAt']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      payloadJson: serializer.fromJson<String?>(json['payloadJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'clientActionId': serializer.toJson<String>(clientActionId),
      'adminId': serializer.toJson<int>(adminId),
      'type': serializer.toJson<String>(type),
      'warehouseId': serializer.toJson<int?>(warehouseId),
      'occurredAt': serializer.toJson<DateTime>(occurredAt),
      'syncedAt': serializer.toJson<DateTime?>(syncedAt),
      'lastError': serializer.toJson<String?>(lastError),
      'payloadJson': serializer.toJson<String?>(payloadJson),
    };
  }

  OutboxShiftEventData copyWith({
    String? clientActionId,
    int? adminId,
    String? type,
    Value<int?> warehouseId = const Value.absent(),
    DateTime? occurredAt,
    Value<DateTime?> syncedAt = const Value.absent(),
    Value<String?> lastError = const Value.absent(),
    Value<String?> payloadJson = const Value.absent(),
  }) => OutboxShiftEventData(
    clientActionId: clientActionId ?? this.clientActionId,
    adminId: adminId ?? this.adminId,
    type: type ?? this.type,
    warehouseId: warehouseId.present ? warehouseId.value : this.warehouseId,
    occurredAt: occurredAt ?? this.occurredAt,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    lastError: lastError.present ? lastError.value : this.lastError,
    payloadJson: payloadJson.present ? payloadJson.value : this.payloadJson,
  );
  OutboxShiftEventData copyWithCompanion(OutboxShiftEventCompanion data) {
    return OutboxShiftEventData(
      clientActionId: data.clientActionId.present
          ? data.clientActionId.value
          : this.clientActionId,
      adminId: data.adminId.present ? data.adminId.value : this.adminId,
      type: data.type.present ? data.type.value : this.type,
      warehouseId: data.warehouseId.present
          ? data.warehouseId.value
          : this.warehouseId,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxShiftEventData(')
          ..write('clientActionId: $clientActionId, ')
          ..write('adminId: $adminId, ')
          ..write('type: $type, ')
          ..write('warehouseId: $warehouseId, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('lastError: $lastError, ')
          ..write('payloadJson: $payloadJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    clientActionId,
    adminId,
    type,
    warehouseId,
    occurredAt,
    syncedAt,
    lastError,
    payloadJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxShiftEventData &&
          other.clientActionId == this.clientActionId &&
          other.adminId == this.adminId &&
          other.type == this.type &&
          other.warehouseId == this.warehouseId &&
          other.occurredAt == this.occurredAt &&
          other.syncedAt == this.syncedAt &&
          other.lastError == this.lastError &&
          other.payloadJson == this.payloadJson);
}

class OutboxShiftEventCompanion extends UpdateCompanion<OutboxShiftEventData> {
  final Value<String> clientActionId;
  final Value<int> adminId;
  final Value<String> type;
  final Value<int?> warehouseId;
  final Value<DateTime> occurredAt;
  final Value<DateTime?> syncedAt;
  final Value<String?> lastError;
  final Value<String?> payloadJson;
  final Value<int> rowid;
  const OutboxShiftEventCompanion({
    this.clientActionId = const Value.absent(),
    this.adminId = const Value.absent(),
    this.type = const Value.absent(),
    this.warehouseId = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.lastError = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxShiftEventCompanion.insert({
    required String clientActionId,
    required int adminId,
    required String type,
    this.warehouseId = const Value.absent(),
    required DateTime occurredAt,
    this.syncedAt = const Value.absent(),
    this.lastError = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : clientActionId = Value(clientActionId),
       adminId = Value(adminId),
       type = Value(type),
       occurredAt = Value(occurredAt);
  static Insertable<OutboxShiftEventData> custom({
    Expression<String>? clientActionId,
    Expression<int>? adminId,
    Expression<String>? type,
    Expression<int>? warehouseId,
    Expression<DateTime>? occurredAt,
    Expression<DateTime>? syncedAt,
    Expression<String>? lastError,
    Expression<String>? payloadJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (clientActionId != null) 'client_action_id': clientActionId,
      if (adminId != null) 'admin_id': adminId,
      if (type != null) 'type': type,
      if (warehouseId != null) 'warehouse_id': warehouseId,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (lastError != null) 'last_error': lastError,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxShiftEventCompanion copyWith({
    Value<String>? clientActionId,
    Value<int>? adminId,
    Value<String>? type,
    Value<int?>? warehouseId,
    Value<DateTime>? occurredAt,
    Value<DateTime?>? syncedAt,
    Value<String?>? lastError,
    Value<String?>? payloadJson,
    Value<int>? rowid,
  }) {
    return OutboxShiftEventCompanion(
      clientActionId: clientActionId ?? this.clientActionId,
      adminId: adminId ?? this.adminId,
      type: type ?? this.type,
      warehouseId: warehouseId ?? this.warehouseId,
      occurredAt: occurredAt ?? this.occurredAt,
      syncedAt: syncedAt ?? this.syncedAt,
      lastError: lastError ?? this.lastError,
      payloadJson: payloadJson ?? this.payloadJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (clientActionId.present) {
      map['client_action_id'] = Variable<String>(clientActionId.value);
    }
    if (adminId.present) {
      map['admin_id'] = Variable<int>(adminId.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (warehouseId.present) {
      map['warehouse_id'] = Variable<int>(warehouseId.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<DateTime>(occurredAt.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<DateTime>(syncedAt.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxShiftEventCompanion(')
          ..write('clientActionId: $clientActionId, ')
          ..write('adminId: $adminId, ')
          ..write('type: $type, ')
          ..write('warehouseId: $warehouseId, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('lastError: $lastError, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalKvTable extends LocalKv with TableInfo<$LocalKvTable, LocalKvData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalKvTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_kv';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalKvData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  LocalKvData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalKvData(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $LocalKvTable createAlias(String alias) {
    return $LocalKvTable(attachedDatabase, alias);
  }
}

class LocalKvData extends DataClass implements Insertable<LocalKvData> {
  final String key;
  final String value;
  const LocalKvData({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  LocalKvCompanion toCompanion(bool nullToAbsent) {
    return LocalKvCompanion(key: Value(key), value: Value(value));
  }

  factory LocalKvData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalKvData(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  LocalKvData copyWith({String? key, String? value}) =>
      LocalKvData(key: key ?? this.key, value: value ?? this.value);
  LocalKvData copyWithCompanion(LocalKvCompanion data) {
    return LocalKvData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalKvData(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalKvData &&
          other.key == this.key &&
          other.value == this.value);
}

class LocalKvCompanion extends UpdateCompanion<LocalKvData> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const LocalKvCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalKvCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<LocalKvData> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalKvCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return LocalKvCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalKvCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ProductCacheTable productCache = $ProductCacheTable(this);
  late final $WarehouseStockCacheTable warehouseStockCache =
      $WarehouseStockCacheTable(this);
  late final $OutboxSaleTable outboxSale = $OutboxSaleTable(this);
  late final $OutboxRevisionItemTable outboxRevisionItem =
      $OutboxRevisionItemTable(this);
  late final $OutboxShiftEventTable outboxShiftEvent = $OutboxShiftEventTable(
    this,
  );
  late final $LocalKvTable localKv = $LocalKvTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    productCache,
    warehouseStockCache,
    outboxSale,
    outboxRevisionItem,
    outboxShiftEvent,
    localKv,
  ];
}

typedef $$ProductCacheTableCreateCompanionBuilder =
    ProductCacheCompanion Function({
      Value<int> productId,
      required String code,
      required String name,
      required double unitPrice,
      required int currentStock,
      required double tax,
      required String taxModel,
      Value<String?> variation,
      required DateTime updatedAt,
    });
typedef $$ProductCacheTableUpdateCompanionBuilder =
    ProductCacheCompanion Function({
      Value<int> productId,
      Value<String> code,
      Value<String> name,
      Value<double> unitPrice,
      Value<int> currentStock,
      Value<double> tax,
      Value<String> taxModel,
      Value<String?> variation,
      Value<DateTime> updatedAt,
    });

class $$ProductCacheTableFilterComposer
    extends Composer<_$AppDatabase, $ProductCacheTable> {
  $$ProductCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get unitPrice => $composableBuilder(
    column: $table.unitPrice,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get currentStock => $composableBuilder(
    column: $table.currentStock,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get tax => $composableBuilder(
    column: $table.tax,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get taxModel => $composableBuilder(
    column: $table.taxModel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get variation => $composableBuilder(
    column: $table.variation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProductCacheTableOrderingComposer
    extends Composer<_$AppDatabase, $ProductCacheTable> {
  $$ProductCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get unitPrice => $composableBuilder(
    column: $table.unitPrice,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get currentStock => $composableBuilder(
    column: $table.currentStock,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get tax => $composableBuilder(
    column: $table.tax,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get taxModel => $composableBuilder(
    column: $table.taxModel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get variation => $composableBuilder(
    column: $table.variation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProductCacheTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProductCacheTable> {
  $$ProductCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<double> get unitPrice =>
      $composableBuilder(column: $table.unitPrice, builder: (column) => column);

  GeneratedColumn<int> get currentStock => $composableBuilder(
    column: $table.currentStock,
    builder: (column) => column,
  );

  GeneratedColumn<double> get tax =>
      $composableBuilder(column: $table.tax, builder: (column) => column);

  GeneratedColumn<String> get taxModel =>
      $composableBuilder(column: $table.taxModel, builder: (column) => column);

  GeneratedColumn<String> get variation =>
      $composableBuilder(column: $table.variation, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$ProductCacheTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProductCacheTable,
          ProductCacheData,
          $$ProductCacheTableFilterComposer,
          $$ProductCacheTableOrderingComposer,
          $$ProductCacheTableAnnotationComposer,
          $$ProductCacheTableCreateCompanionBuilder,
          $$ProductCacheTableUpdateCompanionBuilder,
          (
            ProductCacheData,
            BaseReferences<_$AppDatabase, $ProductCacheTable, ProductCacheData>,
          ),
          ProductCacheData,
          PrefetchHooks Function()
        > {
  $$ProductCacheTableTableManager(_$AppDatabase db, $ProductCacheTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProductCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProductCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProductCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> productId = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<double> unitPrice = const Value.absent(),
                Value<int> currentStock = const Value.absent(),
                Value<double> tax = const Value.absent(),
                Value<String> taxModel = const Value.absent(),
                Value<String?> variation = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => ProductCacheCompanion(
                productId: productId,
                code: code,
                name: name,
                unitPrice: unitPrice,
                currentStock: currentStock,
                tax: tax,
                taxModel: taxModel,
                variation: variation,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> productId = const Value.absent(),
                required String code,
                required String name,
                required double unitPrice,
                required int currentStock,
                required double tax,
                required String taxModel,
                Value<String?> variation = const Value.absent(),
                required DateTime updatedAt,
              }) => ProductCacheCompanion.insert(
                productId: productId,
                code: code,
                name: name,
                unitPrice: unitPrice,
                currentStock: currentStock,
                tax: tax,
                taxModel: taxModel,
                variation: variation,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProductCacheTable, ProductCacheData>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ProductCacheTable,
                    ProductCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ProductCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProductCacheTable,
      ProductCacheData,
      $$ProductCacheTableFilterComposer,
      $$ProductCacheTableOrderingComposer,
      $$ProductCacheTableAnnotationComposer,
      $$ProductCacheTableCreateCompanionBuilder,
      $$ProductCacheTableUpdateCompanionBuilder,
      (
        ProductCacheData,
        BaseReferences<_$AppDatabase, $ProductCacheTable, ProductCacheData>,
      ),
      ProductCacheData,
      PrefetchHooks Function()
    >;
typedef $$WarehouseStockCacheTableCreateCompanionBuilder =
    WarehouseStockCacheCompanion Function({
      required int warehouseId,
      required int productId,
      required String variant,
      required int systemQty,
      required String productName,
      required String productCode,
      Value<int> rowid,
    });
typedef $$WarehouseStockCacheTableUpdateCompanionBuilder =
    WarehouseStockCacheCompanion Function({
      Value<int> warehouseId,
      Value<int> productId,
      Value<String> variant,
      Value<int> systemQty,
      Value<String> productName,
      Value<String> productCode,
      Value<int> rowid,
    });

class $$WarehouseStockCacheTableFilterComposer
    extends Composer<_$AppDatabase, $WarehouseStockCacheTable> {
  $$WarehouseStockCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get variant => $composableBuilder(
    column: $table.variant,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get systemQty => $composableBuilder(
    column: $table.systemQty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productName => $composableBuilder(
    column: $table.productName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productCode => $composableBuilder(
    column: $table.productCode,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WarehouseStockCacheTableOrderingComposer
    extends Composer<_$AppDatabase, $WarehouseStockCacheTable> {
  $$WarehouseStockCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get variant => $composableBuilder(
    column: $table.variant,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get systemQty => $composableBuilder(
    column: $table.systemQty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productName => $composableBuilder(
    column: $table.productName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productCode => $composableBuilder(
    column: $table.productCode,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WarehouseStockCacheTableAnnotationComposer
    extends Composer<_$AppDatabase, $WarehouseStockCacheTable> {
  $$WarehouseStockCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get variant =>
      $composableBuilder(column: $table.variant, builder: (column) => column);

  GeneratedColumn<int> get systemQty =>
      $composableBuilder(column: $table.systemQty, builder: (column) => column);

  GeneratedColumn<String> get productName => $composableBuilder(
    column: $table.productName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get productCode => $composableBuilder(
    column: $table.productCode,
    builder: (column) => column,
  );
}

class $$WarehouseStockCacheTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WarehouseStockCacheTable,
          WarehouseStockCacheData,
          $$WarehouseStockCacheTableFilterComposer,
          $$WarehouseStockCacheTableOrderingComposer,
          $$WarehouseStockCacheTableAnnotationComposer,
          $$WarehouseStockCacheTableCreateCompanionBuilder,
          $$WarehouseStockCacheTableUpdateCompanionBuilder,
          (
            WarehouseStockCacheData,
            BaseReferences<
              _$AppDatabase,
              $WarehouseStockCacheTable,
              WarehouseStockCacheData
            >,
          ),
          WarehouseStockCacheData,
          PrefetchHooks Function()
        > {
  $$WarehouseStockCacheTableTableManager(
    _$AppDatabase db,
    $WarehouseStockCacheTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WarehouseStockCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WarehouseStockCacheTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$WarehouseStockCacheTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> warehouseId = const Value.absent(),
                Value<int> productId = const Value.absent(),
                Value<String> variant = const Value.absent(),
                Value<int> systemQty = const Value.absent(),
                Value<String> productName = const Value.absent(),
                Value<String> productCode = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WarehouseStockCacheCompanion(
                warehouseId: warehouseId,
                productId: productId,
                variant: variant,
                systemQty: systemQty,
                productName: productName,
                productCode: productCode,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int warehouseId,
                required int productId,
                required String variant,
                required int systemQty,
                required String productName,
                required String productCode,
                Value<int> rowid = const Value.absent(),
              }) => WarehouseStockCacheCompanion.insert(
                warehouseId: warehouseId,
                productId: productId,
                variant: variant,
                systemQty: systemQty,
                productName: productName,
                productCode: productCode,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $WarehouseStockCacheTable,
                    WarehouseStockCacheData
                  >(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WarehouseStockCacheTable,
                    WarehouseStockCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WarehouseStockCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WarehouseStockCacheTable,
      WarehouseStockCacheData,
      $$WarehouseStockCacheTableFilterComposer,
      $$WarehouseStockCacheTableOrderingComposer,
      $$WarehouseStockCacheTableAnnotationComposer,
      $$WarehouseStockCacheTableCreateCompanionBuilder,
      $$WarehouseStockCacheTableUpdateCompanionBuilder,
      (
        WarehouseStockCacheData,
        BaseReferences<
          _$AppDatabase,
          $WarehouseStockCacheTable,
          WarehouseStockCacheData
        >,
      ),
      WarehouseStockCacheData,
      PrefetchHooks Function()
    >;
typedef $$OutboxSaleTableCreateCompanionBuilder = OutboxSaleCompanion Function({
  required String clientActionId,
  required String payloadJson,
  required DateTime createdAt,
  Value<DateTime?> syncedAt,
  Value<int?> orderId,
  Value<bool> needsAttention,
  Value<int?> adminId,
  Value<String?> lastError,
  Value<int> rowid,
});
typedef $$OutboxSaleTableUpdateCompanionBuilder = OutboxSaleCompanion Function({
  Value<String> clientActionId,
  Value<String> payloadJson,
  Value<DateTime> createdAt,
  Value<DateTime?> syncedAt,
  Value<int?> orderId,
  Value<bool> needsAttention,
  Value<int?> adminId,
  Value<String?> lastError,
  Value<int> rowid,
});

class $$OutboxSaleTableFilterComposer
    extends Composer<_$AppDatabase, $OutboxSaleTable> {
  $$OutboxSaleTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get needsAttention => $composableBuilder(
    column: $table.needsAttention,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get adminId => $composableBuilder(
    column: $table.adminId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxSaleTableOrderingComposer
    extends Composer<_$AppDatabase, $OutboxSaleTable> {
  $$OutboxSaleTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get needsAttention => $composableBuilder(
    column: $table.needsAttention,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get adminId => $composableBuilder(
    column: $table.adminId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxSaleTableAnnotationComposer
    extends Composer<_$AppDatabase, $OutboxSaleTable> {
  $$OutboxSaleTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<int> get orderId =>
      $composableBuilder(column: $table.orderId, builder: (column) => column);

  GeneratedColumn<bool> get needsAttention => $composableBuilder(
    column: $table.needsAttention,
    builder: (column) => column,
  );

  GeneratedColumn<int> get adminId =>
      $composableBuilder(column: $table.adminId, builder: (column) => column);

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);
}

class $$OutboxSaleTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OutboxSaleTable,
          OutboxSaleData,
          $$OutboxSaleTableFilterComposer,
          $$OutboxSaleTableOrderingComposer,
          $$OutboxSaleTableAnnotationComposer,
          $$OutboxSaleTableCreateCompanionBuilder,
          $$OutboxSaleTableUpdateCompanionBuilder,
          (
            OutboxSaleData,
            BaseReferences<_$AppDatabase, $OutboxSaleTable, OutboxSaleData>,
          ),
          OutboxSaleData,
          PrefetchHooks Function()
        > {
  $$OutboxSaleTableTableManager(_$AppDatabase db, $OutboxSaleTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxSaleTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxSaleTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxSaleTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> clientActionId = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> syncedAt = const Value.absent(),
                Value<int?> orderId = const Value.absent(),
                Value<bool> needsAttention = const Value.absent(),
                Value<int?> adminId = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxSaleCompanion(
                clientActionId: clientActionId,
                payloadJson: payloadJson,
                createdAt: createdAt,
                syncedAt: syncedAt,
                orderId: orderId,
                needsAttention: needsAttention,
                adminId: adminId,
                lastError: lastError,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String clientActionId,
                required String payloadJson,
                required DateTime createdAt,
                Value<DateTime?> syncedAt = const Value.absent(),
                Value<int?> orderId = const Value.absent(),
                Value<bool> needsAttention = const Value.absent(),
                Value<int?> adminId = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxSaleCompanion.insert(
                clientActionId: clientActionId,
                payloadJson: payloadJson,
                createdAt: createdAt,
                syncedAt: syncedAt,
                orderId: orderId,
                needsAttention: needsAttention,
                adminId: adminId,
                lastError: lastError,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxSaleTable, OutboxSaleData>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $OutboxSaleTable,
                    OutboxSaleData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxSaleTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OutboxSaleTable,
      OutboxSaleData,
      $$OutboxSaleTableFilterComposer,
      $$OutboxSaleTableOrderingComposer,
      $$OutboxSaleTableAnnotationComposer,
      $$OutboxSaleTableCreateCompanionBuilder,
      $$OutboxSaleTableUpdateCompanionBuilder,
      (
        OutboxSaleData,
        BaseReferences<_$AppDatabase, $OutboxSaleTable, OutboxSaleData>,
      ),
      OutboxSaleData,
      PrefetchHooks Function()
    >;
typedef $$OutboxRevisionItemTableCreateCompanionBuilder =
    OutboxRevisionItemCompanion Function({
      required String clientActionId,
      required int warehouseId,
      required int revisionId,
      required String payloadJson,
      required DateTime createdAt,
      Value<DateTime?> syncedAt,
      Value<int> rowid,
    });
typedef $$OutboxRevisionItemTableUpdateCompanionBuilder =
    OutboxRevisionItemCompanion Function({
      Value<String> clientActionId,
      Value<int> warehouseId,
      Value<int> revisionId,
      Value<String> payloadJson,
      Value<DateTime> createdAt,
      Value<DateTime?> syncedAt,
      Value<int> rowid,
    });

class $$OutboxRevisionItemTableFilterComposer
    extends Composer<_$AppDatabase, $OutboxRevisionItemTable> {
  $$OutboxRevisionItemTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revisionId => $composableBuilder(
    column: $table.revisionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxRevisionItemTableOrderingComposer
    extends Composer<_$AppDatabase, $OutboxRevisionItemTable> {
  $$OutboxRevisionItemTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revisionId => $composableBuilder(
    column: $table.revisionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxRevisionItemTableAnnotationComposer
    extends Composer<_$AppDatabase, $OutboxRevisionItemTable> {
  $$OutboxRevisionItemTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get revisionId => $composableBuilder(
    column: $table.revisionId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);
}

class $$OutboxRevisionItemTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OutboxRevisionItemTable,
          OutboxRevisionItemData,
          $$OutboxRevisionItemTableFilterComposer,
          $$OutboxRevisionItemTableOrderingComposer,
          $$OutboxRevisionItemTableAnnotationComposer,
          $$OutboxRevisionItemTableCreateCompanionBuilder,
          $$OutboxRevisionItemTableUpdateCompanionBuilder,
          (
            OutboxRevisionItemData,
            BaseReferences<
              _$AppDatabase,
              $OutboxRevisionItemTable,
              OutboxRevisionItemData
            >,
          ),
          OutboxRevisionItemData,
          PrefetchHooks Function()
        > {
  $$OutboxRevisionItemTableTableManager(
    _$AppDatabase db,
    $OutboxRevisionItemTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxRevisionItemTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxRevisionItemTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxRevisionItemTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> clientActionId = const Value.absent(),
                Value<int> warehouseId = const Value.absent(),
                Value<int> revisionId = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> syncedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxRevisionItemCompanion(
                clientActionId: clientActionId,
                warehouseId: warehouseId,
                revisionId: revisionId,
                payloadJson: payloadJson,
                createdAt: createdAt,
                syncedAt: syncedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String clientActionId,
                required int warehouseId,
                required int revisionId,
                required String payloadJson,
                required DateTime createdAt,
                Value<DateTime?> syncedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxRevisionItemCompanion.insert(
                clientActionId: clientActionId,
                warehouseId: warehouseId,
                revisionId: revisionId,
                payloadJson: payloadJson,
                createdAt: createdAt,
                syncedAt: syncedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxRevisionItemTable, OutboxRevisionItemData>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $OutboxRevisionItemTable,
                    OutboxRevisionItemData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxRevisionItemTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OutboxRevisionItemTable,
      OutboxRevisionItemData,
      $$OutboxRevisionItemTableFilterComposer,
      $$OutboxRevisionItemTableOrderingComposer,
      $$OutboxRevisionItemTableAnnotationComposer,
      $$OutboxRevisionItemTableCreateCompanionBuilder,
      $$OutboxRevisionItemTableUpdateCompanionBuilder,
      (
        OutboxRevisionItemData,
        BaseReferences<
          _$AppDatabase,
          $OutboxRevisionItemTable,
          OutboxRevisionItemData
        >,
      ),
      OutboxRevisionItemData,
      PrefetchHooks Function()
    >;
typedef $$OutboxShiftEventTableCreateCompanionBuilder =
    OutboxShiftEventCompanion Function({
      required String clientActionId,
      required int adminId,
      required String type,
      Value<int?> warehouseId,
      required DateTime occurredAt,
      Value<DateTime?> syncedAt,
      Value<String?> lastError,
      Value<String?> payloadJson,
      Value<int> rowid,
    });
typedef $$OutboxShiftEventTableUpdateCompanionBuilder =
    OutboxShiftEventCompanion Function({
      Value<String> clientActionId,
      Value<int> adminId,
      Value<String> type,
      Value<int?> warehouseId,
      Value<DateTime> occurredAt,
      Value<DateTime?> syncedAt,
      Value<String?> lastError,
      Value<String?> payloadJson,
      Value<int> rowid,
    });

class $$OutboxShiftEventTableFilterComposer
    extends Composer<_$AppDatabase, $OutboxShiftEventTable> {
  $$OutboxShiftEventTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get adminId => $composableBuilder(
    column: $table.adminId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxShiftEventTableOrderingComposer
    extends Composer<_$AppDatabase, $OutboxShiftEventTable> {
  $$OutboxShiftEventTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get adminId => $composableBuilder(
    column: $table.adminId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxShiftEventTableAnnotationComposer
    extends Composer<_$AppDatabase, $OutboxShiftEventTable> {
  $$OutboxShiftEventTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get clientActionId => $composableBuilder(
    column: $table.clientActionId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get adminId =>
      $composableBuilder(column: $table.adminId, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<int> get warehouseId => $composableBuilder(
    column: $table.warehouseId,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );
}

class $$OutboxShiftEventTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OutboxShiftEventTable,
          OutboxShiftEventData,
          $$OutboxShiftEventTableFilterComposer,
          $$OutboxShiftEventTableOrderingComposer,
          $$OutboxShiftEventTableAnnotationComposer,
          $$OutboxShiftEventTableCreateCompanionBuilder,
          $$OutboxShiftEventTableUpdateCompanionBuilder,
          (
            OutboxShiftEventData,
            BaseReferences<
              _$AppDatabase,
              $OutboxShiftEventTable,
              OutboxShiftEventData
            >,
          ),
          OutboxShiftEventData,
          PrefetchHooks Function()
        > {
  $$OutboxShiftEventTableTableManager(
    _$AppDatabase db,
    $OutboxShiftEventTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxShiftEventTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxShiftEventTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxShiftEventTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> clientActionId = const Value.absent(),
                Value<int> adminId = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<int?> warehouseId = const Value.absent(),
                Value<DateTime> occurredAt = const Value.absent(),
                Value<DateTime?> syncedAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<String?> payloadJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxShiftEventCompanion(
                clientActionId: clientActionId,
                adminId: adminId,
                type: type,
                warehouseId: warehouseId,
                occurredAt: occurredAt,
                syncedAt: syncedAt,
                lastError: lastError,
                payloadJson: payloadJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String clientActionId,
                required int adminId,
                required String type,
                Value<int?> warehouseId = const Value.absent(),
                required DateTime occurredAt,
                Value<DateTime?> syncedAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<String?> payloadJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxShiftEventCompanion.insert(
                clientActionId: clientActionId,
                adminId: adminId,
                type: type,
                warehouseId: warehouseId,
                occurredAt: occurredAt,
                syncedAt: syncedAt,
                lastError: lastError,
                payloadJson: payloadJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxShiftEventTable, OutboxShiftEventData>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $OutboxShiftEventTable,
                    OutboxShiftEventData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxShiftEventTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OutboxShiftEventTable,
      OutboxShiftEventData,
      $$OutboxShiftEventTableFilterComposer,
      $$OutboxShiftEventTableOrderingComposer,
      $$OutboxShiftEventTableAnnotationComposer,
      $$OutboxShiftEventTableCreateCompanionBuilder,
      $$OutboxShiftEventTableUpdateCompanionBuilder,
      (
        OutboxShiftEventData,
        BaseReferences<
          _$AppDatabase,
          $OutboxShiftEventTable,
          OutboxShiftEventData
        >,
      ),
      OutboxShiftEventData,
      PrefetchHooks Function()
    >;
typedef $$LocalKvTableCreateCompanionBuilder = LocalKvCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$LocalKvTableUpdateCompanionBuilder = LocalKvCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$LocalKvTableFilterComposer
    extends Composer<_$AppDatabase, $LocalKvTable> {
  $$LocalKvTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalKvTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalKvTable> {
  $$LocalKvTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalKvTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalKvTable> {
  $$LocalKvTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$LocalKvTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalKvTable,
          LocalKvData,
          $$LocalKvTableFilterComposer,
          $$LocalKvTableOrderingComposer,
          $$LocalKvTableAnnotationComposer,
          $$LocalKvTableCreateCompanionBuilder,
          $$LocalKvTableUpdateCompanionBuilder,
          (
            LocalKvData,
            BaseReferences<_$AppDatabase, $LocalKvTable, LocalKvData>,
          ),
          LocalKvData,
          PrefetchHooks Function()
        > {
  $$LocalKvTableTableManager(_$AppDatabase db, $LocalKvTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalKvTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalKvTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalKvTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => LocalKvCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => LocalKvCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalKvTable, LocalKvData>(table),
                  BaseReferences<_$AppDatabase, $LocalKvTable, LocalKvData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalKvTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalKvTable,
      LocalKvData,
      $$LocalKvTableFilterComposer,
      $$LocalKvTableOrderingComposer,
      $$LocalKvTableAnnotationComposer,
      $$LocalKvTableCreateCompanionBuilder,
      $$LocalKvTableUpdateCompanionBuilder,
      (LocalKvData, BaseReferences<_$AppDatabase, $LocalKvTable, LocalKvData>),
      LocalKvData,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ProductCacheTableTableManager get productCache =>
      $$ProductCacheTableTableManager(_db, _db.productCache);
  $$WarehouseStockCacheTableTableManager get warehouseStockCache =>
      $$WarehouseStockCacheTableTableManager(_db, _db.warehouseStockCache);
  $$OutboxSaleTableTableManager get outboxSale =>
      $$OutboxSaleTableTableManager(_db, _db.outboxSale);
  $$OutboxRevisionItemTableTableManager get outboxRevisionItem =>
      $$OutboxRevisionItemTableTableManager(_db, _db.outboxRevisionItem);
  $$OutboxShiftEventTableTableManager get outboxShiftEvent =>
      $$OutboxShiftEventTableTableManager(_db, _db.outboxShiftEvent);
  $$LocalKvTableTableManager get localKv =>
      $$LocalKvTableTableManager(_db, _db.localKv);
}
