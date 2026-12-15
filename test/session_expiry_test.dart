import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:library_nitc/authScreen.dart';
import 'package:library_nitc/auth_provider.dart';
import 'package:library_nitc/cache/http_cache.dart';
import 'package:library_nitc/homePage.dart';
import 'package:library_nitc/theme/theme_provider.dart';
import 'package:library_nitc/user_provider.dart';
import 'package:provider/provider.dart';

/// Scripted backend for the session-expiry tests: login hands out an
/// already-expired access token first, refresh either rotates it or rejects
/// it, and every authenticated endpoint answers 401 unless the caller shows
/// up with the refreshed token.
class _Backend {
  _Backend({this.refreshWorks = true});

  /// False simulates a refresh token that has expired too.
  final bool refreshWorks;

  int _logins = 0;
  final List<String> log = <String>[];

  Future<http.StreamedResponse> handle(http.BaseRequest request) async {
    final path = request.url.path;
    final auth = request.headers['authorization'] ?? '';
    if (request.method != 'GET') {
      await request.finalize().bytesToString();
    }
    log.add('${request.method} $path $auth');

    if (path == '/api/v1/login' && request.method == 'POST') {
      _logins++;
      return _json(200, {
        'access_token': _logins == 1 ? 'expired-token' : 'fresh-token',
        'refresh_token': 'refresh-$_logins',
        'user': {'roll_no': 'B23CS001', 'name': 'Test User'},
      });
    }
    if (path == '/api/v1/auth/refresh') {
      return refreshWorks
          ? _json(200, {
              'access_token': 'fresh-token',
              'refresh_token': 'refresh-rotated',
            })
          : _json(401, {'detail': 'Refresh token expired'});
    }
    if (path == '/api/v1/opac/home') return _json(200, <String, dynamic>{});
    if (path == '/api/v1/user/me') {
      return _authorized(auth)
          ? _json(200, _profile)
          : _json(401, {'detail': 'Session expired'});
    }
    if (path == '/api/v1/user/fines') {
      return _authorized(auth)
          ? _json(200, {'outstanding_fine': 12.5})
          : _json(401, {'detail': 'Session expired'});
    }
    if (path.startsWith('/api/v1/user/renew/')) {
      return _authorized(auth)
          ? _json(200, {'success': true, 'message': 'Renewed.'})
          : _json(401, {'detail': 'Session expired'});
    }
    return _json(404, {'detail': 'not found'});
  }

  static bool _authorized(String header) => header.contains('fresh-token');

  static const Map<String, dynamic> _profile = <String, dynamic>{
    'roll_no': 'B23CS001',
    'name': 'Test User',
    'loan_summary': <String, dynamic>{'loan_count': 1, 'loan_limit': 5},
    'checked_out_books': <dynamic>[],
  };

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

  final _Backend backend;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      backend.handle(request);
}

UserProfile _someProfile() => UserProfile(
  rollNo: 'B23CS001',
  name: 'Test User',
  loanSummary: LoanSummary(loanCount: 1, loanLimit: 5),
  checkedOutBooks: const [],
);

/// Advances fake time in small steps; unlike [WidgetTester.pumpAndSettle]
/// this can't hang on the progress indicators and hint animations.
Future<void> _pumpFrames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() {
    // These tests share one process-wide HTTP cache.
    HttpCache.instance.clear();
  });

  test('markSessionExpired drops the cached profile so the expiry is visible', () {
    final user = UserProvider()..profile = _someProfile();
    var notified = false;
    user.addListener(() => notified = true);

    user.markSessionExpired();

    expect(user.sessionExpired, isTrue);
    expect(user.profileError, sessionExpiredMessage);
    expect(
      user.profile,
      isNull,
      reason: 'a still-loaded profile would keep rendering and hide the '
          'session-expired screen',
    );
    expect(notified, isTrue, reason: 'listeners must be notified to rebuild');
  });

  test('a 401 on an authenticated endpoint is recovered by a silent refresh', () async {
    final backend = _Backend();
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      <String, String>{},
    );

    await http.runWithClient(() async {
      final auth = AuthProvider();
      await auth.login('B23CS001', 'secret');
      final user = UserProvider(auth: auth);

      await user.fetchFines('expired-token');

      expect(user.outstandingFine, 12.5);
      expect(user.sessionExpired, isFalse);
      expect(
        auth.accessToken,
        'fresh-token',
        reason: 'the guard must refresh before declaring the session dead',
      );
      final finesCalls = backend.log
          .where((entry) => entry.startsWith('GET /api/v1/user/fines'))
          .toList();
      expect(finesCalls, hasLength(2), reason: 'one 401, then the retry');
      expect(finesCalls.first, contains('Bearer expired-token'));
      expect(finesCalls.last, contains('Bearer fresh-token'));
    }, () => _FakeClient(backend));
  });

  test('a dead refresh token marks the session expired and drops the profile', () async {
    final backend = _Backend(refreshWorks: false);
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      <String, String>{},
    );

    await http.runWithClient(() async {
      final auth = AuthProvider();
      await auth.login('B23CS001', 'secret');
      final user = UserProvider(auth: auth)..profile = _someProfile();

      await expectLater(
        user.renewBook('expired-token', 1),
        throwsA(isA<SessionExpiredException>()),
      );

      expect(user.sessionExpired, isTrue);
      expect(user.profileError, sessionExpiredMessage);
      expect(user.profile, isNull);
    }, () => _FakeClient(backend));
  });

  test('fines screen shows the session message instead of a generic error', () async {
    final backend = _Backend(refreshWorks: false);
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      <String, String>{},
    );

    await http.runWithClient(() async {
      final auth = AuthProvider();
      await auth.login('B23CS001', 'secret');
      final user = UserProvider(auth: auth)..profile = _someProfile();

      await user.fetchFines('expired-token');

      expect(user.finesError, sessionExpiredMessage);
      expect(user.sessionExpired, isTrue);
      expect(user.profile, isNull);
    }, () => _FakeClient(backend));
  });

  testWidgets('home offers LOGIN on session expiry and recovers after re-login', (
    tester,
  ) async {
    final backend = _Backend();
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      <String, String>{},
    );

    await http.runWithClient(() async {
      final auth = AuthProvider();
      final user = UserProvider(auth: auth);
      await auth.login('B23CS001', 'secret');
      // The profile had loaded earlier, then both tokens expired.
      user.markSessionExpired();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider.value(value: user),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ],
          child: MaterialApp(home: HomePage()),
        ),
      );
      await _pumpFrames(tester, 20);

      expect(find.text(sessionExpiredMessage), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'LOGIN'), findsOneWidget);
      expect(
        find.text('Your Items'),
        findsNothing,
        reason: 'profile sections must be hidden while the session is dead',
      );

      await tester.tap(find.widgetWithText(ElevatedButton, 'LOGIN'));
      await _pumpFrames(tester, 10);
      expect(find.byType(AuthScreen), findsOneWidget);

      await tester.tap(
        find.widgetWithText(
          TextButton,
          'Use Koha username and password instead',
        ),
      );
      await _pumpFrames(tester, 10);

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
      await _pumpFrames(tester, 40);

      expect(find.byType(AuthScreen), findsNothing);
      expect(
        user.profile?.name,
        'Test User',
        reason: 'the home tab must refetch the profile after a re-login even '
            'though the profile tab was never opened',
      );
      expect(user.sessionExpired, isFalse);
      expect(find.text(sessionExpiredMessage), findsNothing);
      expect(find.text('Your Items'), findsOneWidget);

      // Dispose the tree so MainSearchBar's periodic hint timer is cancelled.
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => _FakeClient(backend));
  });
}
