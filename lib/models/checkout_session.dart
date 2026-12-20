/// A verified self-checkout session returned by the kiosk checkout API.
class CheckoutSession {
  final String id;
  final DateTime expiresAt;
  final int capacity;
  final List<CheckoutBook> books;

  const CheckoutSession({
    required this.id,
    required this.expiresAt,
    required this.capacity,
    required this.books,
  });

  factory CheckoutSession.fromJson(Map<String, dynamic> json) {
    final rawBooks = json['books'] ?? json['detected_books'] ?? json['items'];
    final rawExpiry = json['expires_at'] ?? json['expires_at_utc'] ?? json['expiration'];
    final rawCapacity = json['capacity'] ?? json['checkout_capacity'] ?? json['max_books'];
    final rawId = json['session_id'] ?? json['id'];
    if (rawId == null || rawExpiry == null || rawCapacity is! int || rawBooks is! List) {
      throw const FormatException('Incomplete checkout session response');
    }
    final expiry = rawExpiry is int
        ? DateTime.fromMillisecondsSinceEpoch(rawExpiry * (rawExpiry < 100000000000 ? 1000 : 1), isUtc: true)
        : DateTime.tryParse(rawExpiry.toString());
    if (expiry == null) throw const FormatException('Invalid session expiry');
    return CheckoutSession(
      id: rawId.toString(),
      expiresAt: expiry,
      capacity: rawCapacity < 0 ? 0 : rawCapacity,
      books: List.unmodifiable(rawBooks.map(CheckoutBook.fromJson)),
    );
  }
}

class CheckoutBook {
  final String barcode;
  final String title;
  final String? author;
  final String? callNumber;

  const CheckoutBook({required this.barcode, required this.title, this.author, this.callNumber});

  factory CheckoutBook.fromJson(dynamic value) {
    if (value is String || value is num) {
      return CheckoutBook(barcode: value.toString(), title: 'Book ${value.toString()}');
    }
    if (value is! Map<String, dynamic>) throw const FormatException('Invalid detected book');
    final barcode = value['barcode'] ?? value['item_id'] ?? value['book_id'] ?? value['id'];
    if (barcode == null) throw const FormatException('Book barcode is missing');
    return CheckoutBook(
      barcode: barcode.toString(),
      title: (value['title'] ?? value['name'] ?? 'Book $barcode').toString(),
      author: value['author']?.toString(),
      callNumber: (value['call_number'] ?? value['callNumber'])?.toString(),
    );
  }
}
