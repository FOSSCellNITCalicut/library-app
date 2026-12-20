import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:library_nitc/globals.dart' show kBackendBaseUrl;
import 'package:library_nitc/models/checkout_session.dart';

class CheckoutException implements Exception {
  final String message;
  const CheckoutException(this.message);
  @override
  String toString() => message;
}

class CheckoutService {
  final String baseUrl;
  final http.Client _client;
  CheckoutService({this.baseUrl = kBackendBaseUrl, http.Client? client}) : _client = client ?? http.Client();

  Future<CheckoutSession> createSession(String payload, String accessToken) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/api/v1/checkout/sessions'),
      headers: {'Authorization': 'Bearer $accessToken', 'Content-Type': 'application/json'},
      body: jsonEncode({'qr_payload': payload}),
    ).timeout(const Duration(seconds: 20));
    dynamic body;
    try { body = jsonDecode(response.body); } catch (_) { body = null; }
    if (response.statusCode >= 200 && response.statusCode < 300 && body is Map<String, dynamic>) {
      try { return CheckoutSession.fromJson(body); } on FormatException {
        throw const CheckoutException('The server returned an incomplete checkout session. Please try again.');
      }
    }
    final detail = body is Map ? body['detail'] : null;
    final code = detail is Map ? detail['code']?.toString().toLowerCase() : null;
    if (response.statusCode == 401) throw const CheckoutException('Your sign-in has expired. Please sign in again.');
    if (response.statusCode == 409 || code?.contains('used') == true) throw const CheckoutException('This kiosk code has already been used. Scan the current code on the kiosk.');
    if (response.statusCode == 410 || code?.contains('expir') == true) throw const CheckoutException('This kiosk code has expired. Scan the current code on the kiosk.');
    if (response.statusCode == 403 || code?.contains('limit') == true) throw const CheckoutException('You have reached your checkout limit.');
    if (response.statusCode == 400 || response.statusCode == 422) throw const CheckoutException('This kiosk code could not be verified. Scan the current code on the kiosk.');
    throw const CheckoutException('Could not connect to checkout. Check your connection and try again.');
  }
}
