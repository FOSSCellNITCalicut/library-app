import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:library_nitc/authScreen.dart';
import 'package:library_nitc/auth_provider.dart';
import 'package:library_nitc/profilePage.dart';
import 'package:library_nitc/user_provider.dart';
import 'package:provider/provider.dart';

/// Walks the full "session expired -> LOGIN button -> sign in again ->
/// back on the profile" path against a scripted backend.
///
/// The backend hands out an already-expired access token on the first login
/// and a fresh one on the second, so the profile fetch that follows the
/// re-login must come back with the new token for the screen to recover.
class _FakeBackend {
  /// One entry per request: `METHOD path Authorization`.
  final List<String> log = <String>[];
  int _logins = 0;

  Future<http.StreamedResponse> handle(http.BaseRequest request) async {
    final path = request.url.path;
    final auth = request.headers['authorization'] ?? '';
    if (request.method != 'GET') {
      await request.finalize().bytesToString();
    }
    log.add('${request.method} $path $auth');

    if (path == '/api/v1/login' && request.method == 'POST') {
      _logins++;
      final token = _logins == 1 ? 'expired-token' : 'fresh-token';
      return _json(200, {
        'access_token': token,
        'refresh_token': 'refresh-$_logins',
        'user': {'roll_no': 'B23CS001', 'name': 'Test User'},
      });
    }
    if (path == '/api/v1/auth/refresh') {
      // The refresh token is dead too: the user must log in again.
      return _json(401, {'detail': 'Session expired'});
    }
    if (path == '/api/v1/user/me') {
      if (auth.contains('expired-token')) {
        return _json(401, {'detail': 'Session expired, please log in again'});
      }
      return _json(200, {
        'roll_no': 'B23CS001',
        'name': 'Test User',
        'loan_summary': {'loan_count': 1, 'loan_limit': 5},
        'checked_out_books': <dynamic>[],
      });
    }
    return _json(404, {'detail': 'not found'});
  }

  List<String> get profileFetches =>
      log.where((entry) => entry.startsWith('GET /api/v1/user/me')).toList();

  static http.StreamedResponse _json(int status, Object body) {
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
      status,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _FakeClient extends http.BaseClient {
  _FakeClient(this.backend);

  final _FakeBackend backend;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      backend.handle(request);
}

/// Advances fake time in small steps; unlike [WidgetTester.pumpAndSettle]
/// this can't hang on the progress indicators the profile page keeps alive.
Future<void> _pumpFrames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('re-login after a session expiry reloads the profile', (
    tester,
  ) async {
    final backend = _FakeBackend();
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      <String, String>{},
    );

    await http.runWithClient(() async {
      final auth = AuthProvider();
      final user = UserProvider();

      // Sign in once so the app holds an (already expired) session.
      await auth.login('B23CS001', 'secret');

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider.value(value: user),
          ],
          child: MaterialApp(home: ProfilePage()),
        ),
      );

      // Profile fetch -> 401 -> refresh rejected -> "Session expired".
      await _pumpFrames(tester, 20);

      expect(
        find.text('Session expired. Please log in again.'),
        findsOneWidget,
      );
      final loginButton = find.widgetWithText(ElevatedButton, 'LOGIN');
      expect(loginButton, findsOneWidget);

      await tester.tap(loginButton);
      await tester.pumpAndSettle();
      expect(find.byType(AuthScreen), findsOneWidget);

      await tester.tap(
        find.widgetWithText(TextButton, 'Use Koha username and password instead'),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.at(0), 'B23CS001');
      await tester.enterText(fields.at(1), 'secret');

      await tester.tap(
        find.descendant(
          of: find.byType(AuthScreen),
          matching: find.widgetWithText(ElevatedButton, 'LOGIN'),
        ),
      );
      await _pumpFrames(tester, 30);

      expect(
        find.byType(AuthScreen),
        findsNothing,
        reason: 'AuthScreen must pop back to the profile after signing in',
      );
      expect(
        find.text('Session expired. Please log in again.'),
        findsNothing,
        reason: 'the stale session-expired state must be replaced by the '
            'reloaded profile, not shown again after re-login',
      );
      expect(user.profileError, isNull);
      expect(user.profile?.name, 'Test User');

      final profileFetches = backend.profileFetches;
      expect(
        profileFetches,
        hasLength(2),
        reason: 'profile must be re-fetched once after the re-login',
      );
      expect(profileFetches.first, contains('Bearer expired-token'));
      expect(
        profileFetches.last,
        contains('Bearer fresh-token'),
        reason: 'the re-fetch must use the newly issued access token',
      );
    }, () => _FakeClient(backend));
  });
}
