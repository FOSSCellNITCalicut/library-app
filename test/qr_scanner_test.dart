import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_nitc/homePage.dart';
import 'package:library_nitc/models/kiosk_qr_payload.dart';
import 'package:library_nitc/qrScannerPage.dart';
import 'package:library_nitc/theme/app_theme.dart';
import 'package:library_nitc/theme/theme_provider.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> sample() => {
      'version': 1,
      'reader_id': 'kiosk-01',
      'items': ['54391', '09034', '23401'],
      'issued_at': 1796988255,
      'nonce': 'n8yRTO2lM2N-qm-t_LQWDA',
      'signature':
          'mhBi1-d96vzGID3prOIJz7zHBNFHEQfO0AWKhbDsJFbMrJc7175WR0tJSfJHfg4KfNejWFPeGEraGe8pY90wCg',
    };

void main() {
  group('KioskQrPayload.parse', () {
    test('decodes every field and keeps leading zeros in items', () {
      final payload = KioskQrPayload.parse(jsonEncode(sample()));

      expect(payload.items, ['54391', '09034', '23401']);
      expect(payload.toJson(), sample());
    });

    test('accepts an empty items list', () {
      final payload = KioskQrPayload.parse(jsonEncode(sample()..['items'] = []));
      expect(payload.items, isEmpty);
    });

    test('rejects codes that are not kiosk payloads', () {
      final invalid = [
        'https://nitc.ac.in',
        '12345',
        '[]',
        for (final key in sample().keys) jsonEncode(sample()..remove(key)),
        jsonEncode(sample()..['items'] = [54391]),
        jsonEncode(sample()..['issued_at'] = '1796988255'),
      ];
      for (final source in invalid) {
        expect(() => KioskQrPayload.parse(source), throwsFormatException, reason: source);
      }
    });
  });

  testWidgets('result panel shows the complete payload', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScanResultPanel(
          payload: KioskQrPayload.parse(jsonEncode(sample())),
          onScanAgain: () {},
          onDone: () {},
        ),
      ),
    ));

    expect(find.text('kiosk-01'), findsOneWidget);
    expect(find.text('n8yRTO2lM2N-qm-t_LQWDA'), findsOneWidget);
    expect(find.text(sample()['signature'] as String), findsOneWidget);
    expect(find.text('Items (3)'), findsOneWidget);
    for (final item in sample()['items'] as List) {
      expect(find.text(item as String), findsOneWidget);
    }
  });

  testWidgets('header menu offers the opposite theme and switches to it', (tester) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: Consumer<ThemeProvider>(
        builder: (_, theme, __) => MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: theme.mode,
          home: const Scaffold(body: HomeHeader()),
        ),
      ),
    ));

    Future<void> openMenu() async {
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await openMenu();
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Light Theme'), findsNothing);

    await tester.tap(find.text('Dark Theme'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(Theme.of(tester.element(find.byType(HomeHeader))).brightness, Brightness.dark);

    await openMenu();
    expect(find.text('Light Theme'), findsOneWidget);
    expect(find.text('Dark Theme'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
