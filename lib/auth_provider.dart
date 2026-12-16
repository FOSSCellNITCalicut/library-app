import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:library_nitc/cache/http_cache.dart';
import 'package:library_nitc/globals.dart' show appCacheStore, kBackendBaseUrl;

const String _backendBaseUrl = kBackendBaseUrl;

const String _refreshTokenKey = 'refresh_token';

const _secureStorage = FlutterSecureStorage();

enum GoogleLoginChallenge { studentPassword, facultyCredentials }

class AuthProvider extends ChangeNotifier {
  String? _accessToken;
  String? _rollNo;
  String? _name;

  String? get accessToken => _accessToken;
  String? get rollNo => _rollNo;
  String? get name => _name;
  bool get isLoggedIn => _accessToken != null;

  /// POST /api/v1/login
  ///
  /// On success: stores the access token in memory and the refresh token in
  /// secure storage (OS Keychain/Keystore), then notifies listeners.
  ///
  /// [rememberMe] tells the backend to encrypt and store the password so it
  /// can silently re-authenticate with Koha if the CGISESSID session expires
  /// mid-action, instead of forcing the user to log in again. This is
  /// separate from the refresh token, which only keeps the app session
  /// alive -- it doesn't help once Koha's own session has gone stale.
  ///
  /// Throws a [String] error message on failure (wrong credentials, network
  /// error, etc.) so the UI can display it.
  Future<void> login(
    String rollNo,
    String password, {
    bool rememberMe = false,
  }) async {
    final response = await http.post(
      Uri.parse('$_backendBaseUrl/api/v1/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'roll_no': rollNo,
        'password': password,
        'remember_me': rememberMe,
      }),
    );

    if (response.statusCode == 401) {
      throw 'Invalid roll number or password.';
    }

    if (response.statusCode == 429) {
      throw _rateLimitMessage(response);
    }

    if (response.statusCode != 200) {
      throw 'Server error (${response.statusCode}). Please try again.';
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    await _acceptLoginResponse(data);
  }

  /// 429 from the login endpoints: include the backend's Retry-After window
  /// when present so the user knows exactly when to retry.
  String _rateLimitMessage(http.Response response) {
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    if (seconds != null && seconds > 0) {
      return 'Too many login attempts. Try again in $seconds '
          '${seconds == 1 ? 'second' : 'seconds'}.';
    }
    return 'Too many login attempts. Please wait a minute and try again.';
  }

  /// POST a verified Google ID token to the backend.
  ///
  /// Returns a challenge when the backend requires a Koha password, or null
  /// after a successful login. Student identity and faculty routing are decided
  /// by the backend from Google's verified email, never from client input.
  Future<GoogleLoginChallenge?> googleLogin(
    String idToken, {
    String? empId,
    String? password,
    bool rememberMe = false,
  }) async {
    final response = await http.post(
      Uri.parse('$_backendBaseUrl/api/v1/auth/google/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'id_token': idToken,
        if (empId != null && empId.isNotEmpty) 'emp_id': empId,
        if (password != null) 'password': password,
        'remember_me': rememberMe,
      }),
    );

    if (response.statusCode == 401 || response.statusCode == 428) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'];
      final code = detail is Map<String, dynamic> ? detail['code'] : null;
      if (code == 'password_required') {
        return GoogleLoginChallenge.studentPassword;
      }
      if (code == 'faculty_credentials_required') {
        return GoogleLoginChallenge.facultyCredentials;
      }
      if (code == 'invalid_credentials') {
        final userType =
            detail is Map<String, dynamic> ? detail['user_type'] : null;
        throw userType == 'student'
            ? 'The Koha password is incorrect.'
            : 'The employee ID or Koha password is incorrect.';
      }
      throw detail is String ? detail : 'Google sign-in was not accepted.';
    }

    if (response.statusCode == 429) {
      throw _rateLimitMessage(response);
    }

    if (response.statusCode != 200) {
      throw 'Google sign-in failed (${response.statusCode}). Please try again.';
    }

    await _acceptLoginResponse(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
    return null;
  }

  Future<void> _acceptLoginResponse(Map<String, dynamic> data) async {
    _accessToken = data['access_token'] as String;
    _rollNo = (data['user'] as Map<String, dynamic>)['roll_no'] as String;
    _name = (data['user'] as Map<String, dynamic>)['name'] as String;

    // Refresh token goes into secure storage -- it lives across app restarts.
    await _secureStorage.write(
      key: _refreshTokenKey,
      value: data['refresh_token'] as String,
    );

    // Wipe cached data from any previous user session.
    appCacheStore?.clear();
    HttpCache.instance.clear();
    notifyListeners();
  }

  /// POST /api/v1/auth/logout
  ///
  /// Clears in-memory state, deletes the stored refresh token, and wipes the
  /// entire HTTP cache so the next user doesn't see stale data from this one.
  Future<void> logout() async {
    if (_accessToken != null) {
      try {
        await http.post(
          Uri.parse('$_backendBaseUrl/api/v1/auth/logout'),
          headers: {'Authorization': 'Bearer $_accessToken'},
        );
      } catch (_) {
        // Best-effort. Clear local state regardless.
      }
    }
    _accessToken = null;
    _rollNo = null;
    _name = null;
    await _secureStorage.delete(key: _refreshTokenKey);
    // Wipe all cached HTTP responses — everything is user-specific.
    appCacheStore?.clear();
    HttpCache.instance.clear();
    notifyListeners();
  }

  /// The single in-flight refresh shared by all callers.
  ///
  /// Several screens can 401 at the same moment (profile + fines + holds all
  /// fire together when the access token dies). Without this, each one would
  /// POST /auth/refresh with the same refresh token: the first rotation wins
  /// and every other request presents a token that is already stale, which the
  /// backend flags as refresh-token reuse.
  Future<bool>? _refreshInFlight;

  /// POST /api/v1/auth/refresh
  ///
  /// Called on app startup (if a stored refresh token exists) or when the
  /// backend returns 401 on a protected request.
  ///
  /// Returns true if the refresh succeeded, false if the session has expired
  /// and the user must log in again.
  ///
  /// Concurrent callers share one rotation ([_refreshInFlight]) instead of
  /// racing each other with the same token.
  Future<bool> tryRefresh() {
    return _refreshInFlight ??= _performRefresh().whenComplete(() {
      _refreshInFlight = null;
    });
  }

  Future<bool> _performRefresh() async {
    final stored = await _secureStorage.read(key: _refreshTokenKey);
    if (stored == null) return false;

    try {
      final response = await http.post(
        Uri.parse('$_backendBaseUrl/api/v1/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': stored}),
      );

      if (response.statusCode != 200) {
        await _secureStorage.delete(key: _refreshTokenKey);
        return false;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      _accessToken = data['access_token'] as String;

      await _secureStorage.write(
        key: _refreshTokenKey,
        value: data['refresh_token'] as String,
      );

      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }
}
