class CatalogItem {
  const CatalogItem({
    required this.id,
    required this.name,
    required this.category,
    required this.available,
    this.totalQuantity,
    this.icon = 'inventory_2',
    this.isRoom = false,
  });

  final String id;
  final String name;
  final String category;
  final int available;
  final int? totalQuantity;
  final String icon;
  final bool isRoom;

  CatalogItem copyWith({
    String? name,
    String? category,
    int? available,
    int? totalQuantity,
    String? icon,
    bool? isRoom,
  }) =>
      CatalogItem(
        id: id,
        name: name ?? this.name,
        category: category ?? this.category,
        available: available ?? this.available,
        totalQuantity: totalQuantity ?? this.totalQuantity,
        icon: icon ?? this.icon,
        isRoom: isRoom ?? this.isRoom,
      );

  factory CatalogItem.fromRow(Map<String, dynamic> row, {bool room = false}) {
    final available = ((row['available_qty'] ?? row['available'] ?? row['remaining_qty'] ?? 0) as num).toInt();
    final total = (row['total_qty'] as num?)?.toInt();
    return CatalogItem(
      id: row['id']?.toString() ?? '',
      name: (row['name'] ?? row['room_name'] ?? row['item_name'] ?? 'Sarpras').toString(),
      category: (row['category'] ?? row['location'] ?? (room ? 'Ruang' : 'Peralatan')).toString(),
      available: available,
      totalQuantity: total ?? available,
      icon: (row['icon'] ?? (room ? 'meeting_room' : 'inventory_2')).toString(),
      isRoom: room,
    );
  }
}
