class Partner {
  final String id;
  final String shopId;
  final String type; // supplier / customer
  final String name;
  final String? contact;
  final String? phone;
  final String? address;
  final double balance;
  final double? lat;
  final double? lng;

  Partner({
    required this.id,
    required this.shopId,
    this.type = 'customer',
    required this.name,
    this.contact,
    this.phone,
    this.address,
    this.balance = 0,
    this.lat,
    this.lng,
  });

  factory Partner.fromMap(Map<String, dynamic> m) => Partner(
        id: m['id'] as String,
        shopId: m['shop_id'] as String,
        type: (m['type'] as String?) ?? 'customer',
        name: m['name'] as String,
        contact: m['contact'] as String?,
        phone: m['phone'] as String?,
        address: m['address'] as String?,
        balance: (m['balance'] as num?)?.toDouble() ?? 0,
        lat: (m['lat'] as num?)?.toDouble(),
        lng: (m['lng'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toInsert(String shopId) => {
        'shop_id': shopId,
        'type': type,
        'name': name,
        'contact': contact,
        'phone': phone,
        'address': address,
        'lat': lat,
        'lng': lng,
      };

  bool get isSupplier => type == 'supplier';

  bool get hasLocation => lat != null && lng != null;
}
