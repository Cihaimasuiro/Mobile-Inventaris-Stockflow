/// Kategori produk terkelola per bisnis (PRD Fase 2, Section 13.8).
class ProductCategory {
  const ProductCategory({
    required this.id,
    required this.businessId,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String name;
  final DateTime createdAt;
  final DateTime updatedAt;

  ProductCategory copyWith({String? name, DateTime? updatedAt}) => ProductCategory(
    id: id,
    businessId: businessId,
    name: name ?? this.name,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
