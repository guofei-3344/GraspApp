class Partner {
  final String id;
  final String shopId;
  final String type; // supplier / customer
  final String name;
  final String? contact;
  final String? phone;
  final String? address;
  final double balance;

  Partner({
    required this.id,
    required this.shopId,
    this.type = 'customer',
    required this.name,
    this.contact,
    this.phone,
    this.address,
    this.balance = 0,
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
      );

  Map<String, dynamic> toInsert(String shopId) => {
        'shop_id': shopId,
        'type': type,
        'name': name,
        'contact': contact,
        'phone': phone,
        'address': address,
      };

  bool get isSupplier => type == 'supplier';
}
