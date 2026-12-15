import 'dart:convert';

/// The signed checkout payload shown as a QR code by the library kiosk
/// (https://github.com/FOSSCellNITCalicut/Library-Kiosk).
///
/// Parsing only checks the shape of the data. The signature, expiry and nonce
/// are verified by the backend.
class KioskQrPayload {
  final int version;
  final String readerId;

  /// Book IDs. Kept as strings because leading zeros matter ("09034").
  final List<String> items;

  /// Unix time in seconds.
  final int issuedAt;
  final String nonce;
  final String signature;

  const KioskQrPayload({
    required this.version,
    required this.readerId,
    required this.items,
    required this.issuedAt,
    required this.nonce,
    required this.signature,
  });

  /// Parses the text content of a scanned QR code.
  ///
  /// Throws a [FormatException] if it is not a kiosk payload.
  factory KioskQrPayload.parse(String source) {
    final json = jsonDecode(source);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object');
    }

    T field<T>(String key) {
      final value = json[key];
      if (value is! T) {
        throw FormatException('Missing or invalid "$key"');
      }
      return value;
    }

    final items = field<List<dynamic>>('items');
    if (items.any((item) => item is! String)) {
      throw const FormatException('"items" must only contain strings');
    }

    return KioskQrPayload(
      version: field<int>('version'),
      readerId: field<String>('reader_id'),
      items: List.unmodifiable(items.cast<String>()),
      issuedAt: field<int>('issued_at'),
      nonce: field<String>('nonce'),
      signature: field<String>('signature'),
    );
  }

  DateTime get issuedAtTime =>
      DateTime.fromMillisecondsSinceEpoch(issuedAt * 1000);

  Map<String, dynamic> toJson() => {
        'version': version,
        'reader_id': readerId,
        'items': items,
        'issued_at': issuedAt,
        'nonce': nonce,
        'signature': signature,
      };
}
