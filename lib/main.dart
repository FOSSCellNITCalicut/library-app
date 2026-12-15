import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:library_nitc/cache/cache_store.dart';
import 'package:library_nitc/cache/sqlite_cache_store.dart';
import 'package:library_nitc/generated/intl/messages_all.dart';
import 'package:library_nitc/homePage.dart';
import 'package:library_nitc/loadingScreen.dart';
import 'package:library_nitc/notifPage.dart';
import 'package:library_nitc/profilePage.dart';
import 'package:library_nitc/qrScannerPage.dart';
import 'package:library_nitc/theme/app_colors.dart';
import 'package:library_nitc/theme/app_theme.dart';
import 'package:library_nitc/theme/theme_provider.dart';
import 'package:persistent_bottom_nav_bar_v2/persistent_bottom_nav_bar_v2.dart';

import 'package:intl/intl_standalone.dart' if (dart.library.html) 'package:intl/intl_browser.dart';
import 'package:provider/provider.dart';

import 'auth_provider.dart';
import 'curriculum_provider.dart';
import 'globals.dart';
import 'user_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  await findSystemLocale();
  await initializeMessages('en');
  await initializeDateFormatting('en', null);

  // Initialise persistent cache store. Falls back to the in-memory HttpCache
  // singleton if SQLite cannot be opened (e.g. permission error on first run).
  CacheStore? persistentStore;
  try {
    persistentStore = await SqliteCacheStore.open();
    appCacheStore = persistentStore;
  } on CacheStoreInitException catch (e) {
    debugPrint('[CACHE INIT] SqliteCacheStore failed, falling back to in-memory: $e');
  } catch (e) {
    debugPrint('[CACHE INIT] Unexpected error opening SqliteCacheStore, falling back to in-memory: $e');
  }

  runApp(MyApp(cacheStore: persistentStore));
}



class MyApp extends StatelessWidget {
  final CacheStore? cacheStore;

  const MyApp({super.key, this.cacheStore});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(
          // The AuthProvider is handed over so any authenticated request can
          // attempt a silent token refresh when the backend answers 401.
          create: (context) => UserProvider(
            auth: context.read<AuthProvider>(),
            cacheStore: cacheStore,
          ),
        ),
        ChangeNotifierProvider(create: (_) => CurriculumProvider(cacheStore: cacheStore)),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: 'Flutter Demo',
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: theme.mode,
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: AppTheme.systemOverlayStyle(Theme.of(context).brightness),
            child: child!,
          ),
          home: LoadingScreen(),
        ),
      ),
    );
  }
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<StatefulWidget> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  @override
  Widget build(BuildContext context) {
    final cs = context.cs;

    ItemConfig navItem(IconData icon, String title) => ItemConfig(
          icon: Icon(icon),
          title: title,
          activeForegroundColor: cs.primary,
          inactiveForegroundColor: cs.onSurfaceVariant,
        );

    return PersistentTabView(
      controller: persistentTabController,
      // Also fills the strip behind the status bar, so it must follow the theme.
      backgroundColor: cs.surface,
      // Screens extend behind the floating bar. They receive its height as
      // bottom MediaQuery padding and use that to keep content clear of it.
      navBarOverlap: const NavBarOverlap.full(),
      margin: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      tabs: [
        PersistentTabConfig(
          screen: const SafeArea(bottom: false, child: HomePage()),
          item: navItem(Icons.home_outlined, "HOME"),
        ),
        // Opens above the tabs instead of being one, so that the camera only
        // runs while the scanner is on screen.
        PersistentTabConfig.noScreen(
          item: navItem(Icons.qr_code_scanner, "SCAN"),
          onPressed: (context) => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute(builder: (_) => const QrScannerPage()),
          ),
        ),
        PersistentTabConfig(
          screen: SafeArea(bottom: false, child: ProfilePage()),
          item: navItem(Icons.account_circle_rounded, "PROFILE"),
        ),
      ],
      navBarBuilder: (navBarConfig) => Style7BottomNavBar(
        navBarConfig: navBarConfig,
        navBarDecoration: NavBarDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
      ),
    );
  }
}
