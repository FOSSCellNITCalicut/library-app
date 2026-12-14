import 'dart:convert';

import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:library_nitc/auth_provider.dart';

/// Backend that counts refresh calls and answers them slowly, so any
/// un-collapsed concurrent calls would actually reach the wire.
class _Backend {
  int refreshCalls = 0;

  Future<http.StreamedResponse> handle(http.BaseRequest request) async {
    final path = request.url.path;
    if (request.method != 'POST') {
      await request.finalize().bytesToString();
    }
    if (path == '/api/v1/auth/refresh') {
      refreshCalls++;
      // Give any racing callers time to fire their own request before the
      // first rotation completes.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return _json(200, {
        'access_token': 'fresh-token',
        'refresh_token': 'refresh-rotated',
      });
    }
    return _json(404, {'detail': 'not found'});
  }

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStoragePlatform.instance =
        TestFlutterSecureStoragePlatform(<String, String>{
          'refresh_token': 'refresh-1',
        });
  });

  test('concurrent tryRefresh calls share a single rotation', () async {
    final backend = _Backend();

    await http.runWithClient(() async {
      final auth = AuthProvider();

      // Exactly the shape of an access-token death: profile, fines and holds
      // all 401 at once and each tries to recover.
      final results = await Future.wait(
        List.generate(5, (_) => auth.tryRefresh()),
      );

      expect(results, everyElement(isTrue), reason: 'all callers recover');
      expect(
        backend.refreshCalls,
        1,
        reason: 'five concurrent callers must produce one POST /auth/refresh, '
            'not five -- the losers would present an already-rotated token '
            'and trip the backend reuse detection',
      );
      expect(auth.accessToken, 'fresh-token');
    }, () => _FakeClient(backend));
  });

  test('a later expiry starts a fresh refresh once the first has settled', () async {
    final backend = _Backend();

    await http.runWithClient(() async {
      final auth = AuthProvider();

      await auth.tryRefresh();
      await auth.tryRefresh();

      expect(
        backend.refreshCalls,
        2,
        reason: 'single-flight must not latch forever -- a new expiry after '
            'the previous rotation completed has to rotate again',
      );
    }, () => _FakeClient(backend));
  });
}
