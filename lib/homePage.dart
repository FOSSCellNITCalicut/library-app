import 'dart:async';
import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:library_nitc/aboutPage.dart';
import 'package:library_nitc/bookPage.dart';
import 'package:library_nitc/bookSharingCornerPage.dart';
import 'package:library_nitc/auth_provider.dart';
import 'package:library_nitc/authScreen.dart';
import 'package:library_nitc/models/book_summary.dart';
import 'package:library_nitc/models/daily_quote.dart';
import 'package:library_nitc/models/new_arrival.dart';
import 'package:library_nitc/notifPage.dart';
import 'package:library_nitc/services/book_service.dart';
import 'package:library_nitc/services/opac_home_service.dart';
import 'package:library_nitc/theme/app_colors.dart';
import 'package:library_nitc/theme/theme_provider.dart';
import 'package:library_nitc/user_provider.dart';
import 'package:persistent_bottom_nav_bar_v2/persistent_bottom_nav_bar_v2.dart';
import 'package:provider/provider.dart';
import 'package:library_nitc/browsePage.dart';
import 'package:library_nitc/bookCoverImage.dart';
import 'package:library_nitc/curriculumPage.dart';
import 'package:library_nitc/globals.dart';


class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<StatefulWidget> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _opacService = OpacHomeService();
  OpacHomeData? _opacData;
  bool _opacLoading = true;
  String? _opacError;

  /// Token the profile was last fetched with.
  ///
  /// The profile tab watches [AuthProvider] for a new token as well, but the
  /// tabs are built lazily, so this screen may be the only one mounted when a
  /// re-login happens -- the refetch has to happen here too.
  String? _profileToken;

  @override
  void initState() {
    super.initState();
    _fetchOpacData();
  }

  Future<void> _fetchOpacData() async {
    setState(() {
      _opacLoading = true;
      _opacError = null;
    });
    try {
      final data = await _opacService.fetchHomeData();
      setState(() {
        _opacData = data;
        _opacLoading = false;
      });
    } catch (e) {
      setState(() {
        _opacError = e.toString();
        _opacLoading = false;
      });
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text("OPAC is unreachable")),
            );
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final userProvider = context.watch<UserProvider>();
    final loggedIn = auth.isLoggedIn;

    final token = auth.accessToken;
    if (loggedIn && token != null) {
      final firstObservation = _profileToken == null;
      final renewedSession = !firstObservation && token != _profileToken;
      _profileToken = token;
      // First time this screen sees the session: load the profile, unless an
      // earlier attempt already failed or the session is known dead -- a
      // retry would only repeat the 401 that got us here.
      final firstLoad = firstObservation &&
          userProvider.profile == null &&
          !userProvider.profileLoading &&
          userProvider.profileError == null;
      // A different token means the user signed in again: always reload, it
      // is what clears the session-expired state.
      if (renewedSession || firstLoad) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          context.read<UserProvider>().fetchProfile(token, authProvider: auth);
        });
      }
    }

    return Scaffold(
      backgroundColor: context.cs.surface,
      body: SingleChildScrollView(
        child: SafeArea(top: false, child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.all(12.0), child: HomeHeader()),
            if (loggedIn && userProvider.sessionExpired)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: _SessionExpiredCard(),
              ),
            _buildTopOpacSections(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Card(
                color: context.cs.surfaceContainerLow,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 1,
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const ProgrammeSelectionPage(),
                    )),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: context.cs.primary,
                            child: Icon(Icons.school, color: context.cs.surface),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Academic Curriculum",
                                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  "Browse courses by programme",
                                  style: TextStyle(fontSize: 14, color: context.cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, color: context.cs.primary),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(padding: EdgeInsets.all(12.0), child: BookSharingCard()),
            Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                "New Arrivals",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                textAlign: TextAlign.start,
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: 12, bottom: 12),
              child: SizedBox(height: 250, child: OpacNewArrivals(data: _opacData?.newArrivals ?? [], loading: _opacLoading)),
            ),
            // The profile-based sections are hidden while the session is
            // dead: the profile is gone and the numbers would be blank.
            if (loggedIn && !userProvider.sessionExpired) ...[
              Padding(
                padding: EdgeInsets.all(12),
                child: StatWidget(
                  loanSummary: userProvider.profile?.loanSummary,
                  checkedOutBooks: userProvider.profile?.checkedOutBooks,
                ),
              ),
              Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  "Your Items",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                  textAlign: TextAlign.start,
                ),
              ),
              Padding(
                padding: EdgeInsets.only(top: 12, bottom: 12),
                child: SizedBox(
                  height: 250,
                  child: HorizontalBookScroll(
                    checkedOutBooks: userProvider.profile?.checkedOutBooks,
                  ),
                ),
              ),
            ],

          ],
        )),
      ),
    );
  }

  Widget _buildTopOpacSections() {
    if (_opacLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            _buildSkeletonCard(120),
            SizedBox(height: 12),
            _buildSkeletonCard(100),
            SizedBox(height: 12),
            _buildSkeletonCard(160),
          ],
        ),
      );
    }

    if (_opacError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Card(
          color: context.cs.surfaceContainerLow,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(child: Text('Could not load library info', style: TextStyle(color: context.cs.onSurfaceVariant))),
                TextButton(
                  onPressed: _fetchOpacData,
                  child: Text('Retry', style: TextStyle(color: context.cs.primary)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final data = _opacData!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (data.quote != null)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _QuoteCard(quote: data.quote!)),
        SizedBox(height: 8),
      ],
    );
  }

  Widget _buildSkeletonCard(double height) {
    return Card(
      color: context.cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        height: height,
        width: double.infinity,
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(height: 14, width: 120, decoration: BoxDecoration(color: context.cs.surfaceContainerLow, borderRadius: BorderRadius.circular(4))),
            SizedBox(height: 12),
            Container(height: 12, width: double.infinity, decoration: BoxDecoration(color: context.cs.surfaceContainerLow, borderRadius: BorderRadius.circular(4))),
            SizedBox(height: 8),
            Container(height: 12, width: 180, decoration: BoxDecoration(color: context.cs.surfaceContainerLow, borderRadius: BorderRadius.circular(4))),
          ],
        ),
      ),
    );
  }
}

class BookSharingCard extends StatelessWidget {
  BookSharingCard({super.key});

  final BorderRadius _borderRadius = BorderRadius.circular(16);

  @override
  Widget build(BuildContext context) {
    return Card(
      color: context.cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: _borderRadius),
      elevation: 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: _borderRadius,
        child: InkWell(
          borderRadius: _borderRadius,
          onTap: () => pushScreenWithNavBar(context, BookSharingCornerPage()),
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Text(
                        "Book sharing center",
                        style: TextStyle(fontSize: 20),
                      ),
                      SizedBox(height: 8),
                      Text("Explore now", style: TextStyle(fontSize: 16)),
                    ],
                  ),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/book_sharing.jpg',
                    height: 80,
                    width: 80,
                    fit: BoxFit.fitHeight,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown instead of the profile sections when the backend has rejected both
/// tokens. Offers the same LOGIN button as the profile tab, so a dead session
/// can be recovered from the home screen too -- the profile tab may never
/// have been opened.
class _SessionExpiredCard extends StatelessWidget {
  const _SessionExpiredCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      color: context.cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              size: 36,
              color: context.cs.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              sessionExpiredMessage,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: context.cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: 200,
              height: 48,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AuthScreen()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.cs.onSurface,
                  foregroundColor: context.cs.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'LOGIN',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                "NITC Library",
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: context.cs.primary,
                ),
              ),
            ),
            IconButton(
              onPressed: () {
                pushScreenWithNavBar(context, const Notifpage());
              },
              icon: const Icon(Icons.notifications_none_outlined, size: 28),
            ),
            const _HeaderMenu(),
          ],
        ),
        const SizedBox(height: 12),
        const MainSearchBar(),
      ],
    );
  }
}

enum _HeaderMenuAction { about, toggleTheme }

class _HeaderMenu extends StatelessWidget {
  const _HeaderMenu();

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    return PopupMenuButton<_HeaderMenuAction>(
      tooltip: "Menu",
      icon: const Icon(Icons.more_vert, size: 28),
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (action) {
        switch (action) {
          case _HeaderMenuAction.about:
            pushScreenWithNavBar(context, const AboutPage());
          case _HeaderMenuAction.toggleTheme:
            context.read<ThemeProvider>().toggle(brightness);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _HeaderMenuAction.about,
          child: Row(
            children: [
              Icon(Icons.info_outline),
              SizedBox(width: 12),
              Text("About"),
            ],
          ),
        ),
        PopupMenuItem(
          value: _HeaderMenuAction.toggleTheme,
          child: Row(
            children: [
              Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
              const SizedBox(width: 12),
              Text(isDark ? "Light Theme" : "Dark Theme"),
            ],
          ),
        ),
      ],
    );
  }
}

class MainSearchBar extends StatefulWidget {
  const MainSearchBar({super.key});

  @override
  State<MainSearchBar> createState() => _MainSearchBarState();
}

class _MainSearchBarState extends State<MainSearchBar> with SingleTickerProviderStateMixin {
  final FocusNode _focusNode = FocusNode();
  late AnimationController _hintAnimController;
  int _currentHintIndex = 0;
  Timer? _hintTimer;

  final List<String> _hints = [
    "Search Books, eBooks...",
    "Try 'Machine Learning'...",
    "Search by author...",
    "Search by ISBN...",
  ];

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() => setState(() {}));
    _hintAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _startHintCycling();
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _hintAnimController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _startHintCycling() {
    _hintTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      _hintAnimController.forward().then((_) {
        if (mounted) {
          setState(() {
            _currentHintIndex = (_currentHintIndex + 1) % _hints.length;
          });
          _hintAnimController.reverse();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        boxShadow: [
          BoxShadow(
            color: context.cs.onSurface.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        focusNode: _focusNode,
        readOnly: true,
        showCursor: false,
        onTap: () {
          Navigator.of(context, rootNavigator: true).push(slideRoute(const BrowsePage()));
        },
        style: TextStyle(
          fontSize: 16,
          color: Theme.of(context).colorScheme.onSurface,
        ),
        decoration: InputDecoration(
          hintText: _hints[_currentHintIndex],
          hintStyle: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 16,
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 12, right: 8),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(Icons.search, key: ValueKey('search_home'), color: context.cs.primary),
            ),
          ),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: () {
                  Navigator.of(context, rootNavigator: true).push(slideRoute(const BrowsePage()));
                },
                icon: Icon(
                  Icons.auto_awesome,
                  color: context.cs.primary,
                ),
              ),
            ],
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: 0.2,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide(
              color: context.cs.primary,
              width: 0.5,
            ),
          ),
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }
}

class StatWidget extends StatelessWidget {
  final LoanSummary? loanSummary;
  final List<CheckedOutBook>? checkedOutBooks;

  const StatWidget({super.key, this.loanSummary, this.checkedOutBooks});

  @override
  Widget build(BuildContext context) {
    final count = loanSummary?.loanCount ?? 0;
    final limit = loanSummary?.loanLimit ?? 0;
    final progress = limit > 0 ? count / limit : 0.0;
    final firstBook = checkedOutBooks?.isNotEmpty == true ? checkedOutBooks!.first : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Your stats:",
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
        ),
        SizedBox(height: 16),
        Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "You have taken $count out of $limit books",
                style: TextStyle(fontSize: 14),
              ),
              SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: context.cs.surfaceContainerLow,
                  valueColor: AlwaysStoppedAnimation<Color>(context.cs.primary),
                ),
              ),
              SizedBox(height: 16),
              Text(
                firstBook != null ? "You have to return" : "No books checked out",
                style: TextStyle(color: context.cs.onSurfaceVariant),
              ),
              if (firstBook != null) ...[
                SizedBox(height: 4),
                Text(
                  firstBook.title,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                ),
                SizedBox(height: 8),
                Text(
                  firstBook.dueDate,
                  style: TextStyle(color: context.cs.onSurfaceVariant),
                ),
                SizedBox(height: 12),
                Align(
                  alignment: Alignment.bottomRight,
                  child: TextButton(
                    onPressed: () {
                      pushWithNavBar(
                        context,
                        slideRoute(BookPage(biblioId: firstBook.biblioId)),
                      );
                    },
                    child: Text("View", style: TextStyle(color: context.cs.primary)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class BookSearchDelegate extends SearchDelegate<String> {
  final List<String> searchList = [
    "abc",
    "def",
    "hij",
    "lmn",
  ]; // TODO: Replace this list with actual search terms

  @override
  List<Widget>? buildActions(BuildContext context) {
    // Clear Button
    return [
      IconButton(
        onPressed: () {
          query = '';
        },
        icon: Icon(Icons.clear),
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    // Back button
    return IconButton(
      onPressed: () => Navigator.of(context).pop(),
      icon: const Icon(Icons.arrow_back),
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.all(4), child: BookJournalToggle()),
          Expanded(child: SearchResults(query: query)),
        ],
      ),
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    // TODO: implement buildSuggestions
    final List<String> suggestionList =
        query.isEmpty
            ? []
            : searchList
                .where(
                  (item) => item.toLowerCase().contains(query.toLowerCase()),
                )
                .toList();

    return ListView.builder(
      itemCount: suggestionList.length,
      itemBuilder: (context, index) {
        return ListTile(
          title: Text(suggestionList[index]),
          onTap: () {
            query = suggestionList[index];
            // Show the search results based on the selected suggestion.
            close(context, query);
          },
        );
      },
    );
  }
}

class HorizontalBookScroll extends StatelessWidget {
  final List<CheckedOutBook>? checkedOutBooks;

  const HorizontalBookScroll({super.key, this.checkedOutBooks});

  @override
  Widget build(BuildContext context) {
    final books = checkedOutBooks ?? [];

    if (books.isEmpty) {
      return Center(
        child: Text(
          "No items checked out",
          style: TextStyle(color: context.cs.outline, fontSize: 14),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.zero,
      scrollDirection: Axis.horizontal,
      itemCount: books.length,
      itemBuilder: (BuildContext context, int index) {
        final book = books[index];
        return GestureDetector(
          onTap: () {
            pushWithNavBar(
              context,
              slideRoute(BookPage(biblioId: book.biblioId)),
            );
          },
          child: SizedBox(
            child: Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
              elevation: 0,
              color: Theme.of(context).canvasColor,
              child: Container(
                width: 145,
                padding: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Image.asset(
                        "assets/stats_book_temp.png",
                        width: 145,
                        height: 160,
                        fit: BoxFit.fill,
                      ),
                    ),
                    SizedBox(height: 8),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        book.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      book.dueDate,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: context.cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class BookJournalToggle extends StatefulWidget {
  const BookJournalToggle({super.key});

  @override
  _BookJournalToggleState createState() => _BookJournalToggleState();
}

class _BookJournalToggleState extends State<BookJournalToggle> {
  bool isBooksSelected = true;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      child: Container(
        padding: EdgeInsets.zero,
        decoration: BoxDecoration(
          border: Border.all(color: context.cs.outlineVariant, width: 2),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Books | eBooks
            GestureDetector(
              onTap: () => setState(() => isBooksSelected = true),
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                decoration: BoxDecoration(
                  color:
                      isBooksSelected ? context.cs.surfaceContainerLow : Colors.transparent,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30),
                    bottomLeft: Radius.circular(30),
                  ),
                ),
                child: Row(
                  children: [
                    if (isBooksSelected)
                      Icon(Icons.check, size: 16, color: context.cs.onSurface),
                    if (isBooksSelected) SizedBox(width: 4),
                    Text(
                      'Books | eBooks',
                      style: TextStyle(
                        color: context.cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // E-Journals
            GestureDetector(
              onTap: () => setState(() => isBooksSelected = false),
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                decoration: BoxDecoration(
                  color:
                      !isBooksSelected
                          ? context.cs.surfaceContainerLow
                          : Colors.transparent,
                  borderRadius: BorderRadius.only(
                    topRight: Radius.circular(30),
                    bottomRight: Radius.circular(30),
                  ),
                ),
                child: Row(
                  children: [
                    if (!isBooksSelected)
                      Icon(Icons.check, size: 16, color: context.cs.onSurface),
                    if (!isBooksSelected) SizedBox(width: 4),
                    Text(
                      'E-Journals',
                      style: TextStyle(
                        color: context.cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuoteCard extends StatelessWidget {
  final DailyQuote quote;
  const _QuoteCard({required this.quote});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: context.cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 1,
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 5, color: context.cs.primary),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(14, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.format_quote, color: context.cs.primary, size: 18),
                        SizedBox(width: 6),
                        Text(
                          "Quote of the day",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: context.cs.primary,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12),
                    Text(
                      "\u201C${quote.text}\u201D",
                      style: TextStyle(
                        fontSize: 16,
                        fontStyle: FontStyle.italic,
                        color: context.cs.onSurface,
                        height: 1.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    if (quote.source != null) ...[
                      SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 16,
                              height: 1,
                              color: context.cs.primary,
                            ),
                            SizedBox(width: 8),
                            Text(
                              quote.source!,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: context.cs.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OpacNewArrivals extends StatelessWidget {
  final List<NewArrival> data;
  final bool loading;

  const OpacNewArrivals({super.key, required this.data, required this.loading});

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        scrollDirection: Axis.horizontal,
        children: List.generate(6, (_) => const SkeletonCard()),
      );
    }
    if (data.isEmpty) {
      return const Center(child: Text('No new arrivals'));
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      scrollDirection: Axis.horizontal,
      itemCount: data.length,
      itemBuilder: (context, index) {
        final book = data[index];
        return GestureDetector(
          onTap: () => pushWithNavBar(
            context,
            slideRoute(BookPage(
              biblioId: book.biblioId,
              previewTitle: book.title,
              previewCoverUrl: book.coverUrl,
              previewAuthors: book.authors,
            )),
          ),
          child: SizedBox(
            width: 145,
            child: Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
              elevation: 0,
              color: Theme.of(context).canvasColor,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: BookCoverImage(
                      coverUrl: book.coverUrl,
                      width: 145,
                      height: 185,
                      fit: BoxFit.fill,
                    ),
                  ),
                  SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      book.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
                    ),
                  ),
                  SizedBox(height: 4),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 145,
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        elevation: 0,
        color: Theme.of(context).canvasColor,
        child: Opacity(
          opacity: 0.35,
          child: Image.asset(
            'assets/stats_book_temp.png',
            width: 145,
            height: 185,
            fit: BoxFit.fill,
          ),
        ),
      ),
    );
  }
}

class BrowseCatalog extends StatefulWidget {
  const BrowseCatalog({super.key});

  @override
  State<BrowseCatalog> createState() => _BrowseCatalogState();
}

class _BrowseCatalogState extends State<BrowseCatalog> {
  final _service = BookService();
  final _scrollController = ScrollController();
  final List<BookSummary> _books = [];
  int _currentPage = 1;
  bool _isLoading = false;
  bool _isFetchingMore = false;
  bool _hasMore = true;
  String? _error;
  static const _perPage = 20;

  @override
  void initState() {
    super.initState();
    _fetchPage(1);
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent * 0.7 &&
        !_isFetchingMore &&
        _hasMore &&
        _error == null) {
      _fetchPage(_currentPage + 1);
    }
  }

  Future<void> _fetchPage(int page) async {
    if (page == 1) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    } else {
      setState(() {
        _isFetchingMore = true;
        _error = null;
      });
    }
    try {
      final response = await _service.fetchBrowse(page, _perPage);
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final items =
          (decoded['items'] as List)
              .map((e) => BookSummary.fromJson(e as Map<String, dynamic>))
              .toList();
      setState(() {
        _books.addAll(items);
        _currentPage = page;
        if (items.length < _perPage) _hasMore = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      setState(() {
        _isLoading = false;
        _isFetchingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _books.isEmpty) {
      return ListView(
        scrollDirection: Axis.horizontal,
        children: List.generate(6, (_) => const SkeletonCard()),
      );
    }
    if (_books.isEmpty && !_isLoading && _error == null) {
      return const Center(child: Text('No books available'));
    }
    if (_error != null && _books.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Error: $_error'),
            TextButton(
              onPressed: () => _fetchPage(1),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    final itemCount =
        _books.length + (_isFetchingMore ? 1 : 0) + (_error != null ? 1 : 0);
    return ListView.builder(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index == _books.length && _isFetchingMore) {
          return const SizedBox(
            width: 80,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (index == _books.length && _error != null) {
          return SizedBox(
            width: 160,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Error', style: const TextStyle(fontSize: 12)),
                TextButton(
                  onPressed: () => _fetchPage(_currentPage + 1),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        final book = _books[index];
        return GestureDetector(
          onTap:
              () => pushWithNavBar(
                context,
                slideRoute(BookPage(biblioId: book.biblioId)),
              ),
          child: SizedBox(
            width: 145,
            child: Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
              elevation: 0,
              color: Theme.of(context).canvasColor,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(15),
                    ),
                    child: BookCoverImage(
                      coverUrl: book.coverUrl,
                      width: 145,
                      height: 185,
                      fit: BoxFit.fill,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      book.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class SearchResults extends StatefulWidget {
  final String query;
  final ScrollController? scrollController;
  const SearchResults({required this.query, this.scrollController, super.key});

  @override
  State<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<SearchResults> {
  final _service = BookService();
  late final ScrollController _scrollController;
  final List<BookSummary> _books = [];
  final List<String> _selectedCategories = [];
  final List<String> _availableCategories = [];
  final List<String> _tempSelectedCategories = [];
  final TextEditingController _categorySearchController = TextEditingController();
  int _currentPage = 1;
  int _total = 0;
  bool _isLoading = false;
  bool _isFetchingMore = false;
  bool _hasMore = true;

  String? _error;
  static const _perPage = 20;

  @override
  void initState() {
    super.initState();
    _scrollController = widget.scrollController ?? ScrollController();
    _scrollController.addListener(_onScroll);
    _fetchPage(1);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }
    _categorySearchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent * 0.7 &&
        !_isFetchingMore &&
        _hasMore &&
        _error == null) {
      _fetchPage(_currentPage + 1);
    }
  }



  void _openFilterDialog() {
    _tempSelectedCategories.clear();
    _tempSelectedCategories.addAll(_selectedCategories);
    _categorySearchController.clear();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => _CategoryFilterDialog(
        availableCategories: _availableCategories,
        selectedCategories: _tempSelectedCategories,
        searchController: _categorySearchController,
        onApply: () {
          setState(() {
            _selectedCategories.clear();
            _selectedCategories.addAll(_tempSelectedCategories);
            _currentPage = 1;
            _fetchPage(1);
          });
          Navigator.pop(context);
        },
        onClear: () {
          setState(() {
            _tempSelectedCategories.clear();
          });
        },
        onToggle: (category) {
          setState(() {
            if (_tempSelectedCategories.contains(category)) {
              _tempSelectedCategories.remove(category);
            } else {
              _tempSelectedCategories.add(category);
            }
          });
        },
      ),
    );
  }

  Future<void> _fetchPage(int page) async {
    if (page == 1) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    } else {
      setState(() {
        _isFetchingMore = true;
        _error = null;
      });
    }
    try {
      final response = await _service.fetchSearch(
        widget.query,
        page,
        _perPage,
        categories: _selectedCategories.isNotEmpty ? _selectedCategories : null,
      );
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final items =
          (decoded['items'] as List)
              .map((e) => BookSummary.fromJson(e as Map<String, dynamic>))
              .toList();
      final total = decoded['total'] as int? ?? _total;
      final availableCategories = (decoded['available_categories'] as List?)
          ?.cast<String>() ?? [];
      setState(() {
        if (page == 1) _books.clear();
        _books.addAll(items);
        _total = total;
        _currentPage = page;
        _availableCategories.clear();
        _availableCategories.addAll(availableCategories);
        if (items.length < _perPage) _hasMore = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      setState(() {
        _isLoading = false;
        _isFetchingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    if (_isLoading && _books.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_books.isEmpty && !_isLoading && _error == null) {
      return const Center(child: Text('No results found'));
    }

    if (_error != null && _books.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Error: $_error'),
            TextButton(
              onPressed: () => _fetchPage(1),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount:
          _books.length +
          1 +
          (_isFetchingMore ? 1 : 0) +
          (_error != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: isLandscape ? 4 : 12,
                ),
                child: Text(
                  'Searched $_total results',
                  style: TextStyle(
                    fontSize: isLandscape ? 16 : 22,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (_availableCategories.isNotEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: isLandscape ? 4 : 8,
                  ),
                  child: InkWell(
                    onTap: _openFilterDialog,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: isLandscape ? 8 : 12,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: context.cs.outlineVariant),
                        borderRadius: BorderRadius.circular(8),
                        color: _selectedCategories.isNotEmpty ? context.cs.surfaceContainerLow : context.cs.surface,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.filter_list,
                            size: isLandscape ? 16 : 20,
                            color: _selectedCategories.isNotEmpty ? context.cs.primary : context.cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Filter by Category',
                            style: TextStyle(
                              fontSize: isLandscape ? 14 : 16,
                              fontWeight: FontWeight.w500,
                              color: _selectedCategories.isNotEmpty ? context.cs.primary : context.cs.onSurfaceVariant,
                            ),
                          ),
                          if (_selectedCategories.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: context.cs.primary,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${_selectedCategories.length}',
                                style: TextStyle(
                                  color: context.cs.surface,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        int i = index - 1;

        if (i == _books.length && _isFetchingMore) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (i == _books.length && _error != null) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text('Error: $_error'),
                TextButton(
                  onPressed: () => _fetchPage(_currentPage + 1),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        final book = _books[i];
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            Navigator.of(context).push(
              slideRoute(BookPage(biblioId: book.biblioId)),
            );
          },
          child: SizedBox(
            height: 178,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: BookCoverImage(
                      coverUrl: book.coverUrl,
                      width: 108,
                      height: 162,
                      fit: BoxFit.fill,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w500,
                              fontSize: 18,
                            ),
                          ),
                          Text(book.authors.isNotEmpty ? book.authors[0] : ''),
                          const Expanded(child: SizedBox()),
                          Row(
                            children: [
                              Text(
                                book.availableCopies > 0
                                    ? 'Available'
                                    : 'Unavailable',
                                style: TextStyle(
                                  color: book.availableCopies > 0
                                      ? AppColors.available
                                      : AppColors.unavailable,
                                ),
                              ),
                              const Spacer(),
                              const Text('View More'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CategoryFilterDialog extends StatefulWidget {
  final List<String> availableCategories;
  final List<String> selectedCategories;
  final TextEditingController searchController;
  final VoidCallback onApply;
  final VoidCallback onClear;
  final ValueChanged<String> onToggle;

  const _CategoryFilterDialog({
    required this.availableCategories,
    required this.selectedCategories,
    required this.searchController,
    required this.onApply,
    required this.onClear,
    required this.onToggle,
  });

  @override
  State<_CategoryFilterDialog> createState() => _CategoryFilterDialogState();
}

class _CategoryFilterDialogState extends State<_CategoryFilterDialog> {
  List<String> _filtered = [];

  @override
  void initState() {
    super.initState();
    _filtered = List.from(widget.availableCategories);
    widget.searchController.addListener(_onSearch);
  }

  @override
  void dispose() {
    widget.searchController.removeListener(_onSearch);
    super.dispose();
  }

  void _onSearch() {
    final q = widget.searchController.text.toLowerCase();
    setState(() {
      _filtered = widget.availableCategories
          .where((c) => c.toLowerCase().contains(q))
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    return Container(
      constraints: BoxConstraints(maxHeight: screenHeight * 0.75),
      decoration: BoxDecoration(
        color: context.cs.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: context.cs.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),

          // Title row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text(
                  'Filter by Category',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    widget.onClear();
                    setState(() {});
                  },
                  child: const Text('Clear all'),
                ),
              ],
            ),
          ),

          // Search field
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: widget.searchController,
              decoration: InputDecoration(
                hintText: 'Search categories...',
                prefixIcon: const Icon(Icons.search, size: 20),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: context.cs.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: context.cs.outlineVariant),
                ),
              ),
            ),
          ),

          // Category list
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _filtered.length,
              itemBuilder: (context, index) {
                final category = _filtered[index];
                final isSelected = widget.selectedCategories.contains(category);
                return StatefulBuilder(
                  builder: (context, localSetState) {
                    return CheckboxListTile(
                      value: widget.selectedCategories.contains(category),
                      onChanged: (_) {
                        widget.onToggle(category);
                        localSetState(() {});
                        setState(() {});
                      },
                      title: Text(
                        category,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                          color: isSelected ? context.cs.primary : context.cs.onSurface,
                        ),
                      ),
                      activeColor: context.cs.primary,
                      checkColor: context.cs.surface,
                      controlAffinity: ListTileControlAffinity.trailing,
                      dense: true,
                    );
                  },
                );
              },
            ),
          ),

          // Apply button
          Padding(
            padding: EdgeInsets.fromLTRB(
                16, 12, 16, MediaQuery.of(context).viewInsets.bottom + 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: widget.onApply,
                style: FilledButton.styleFrom(
                  backgroundColor: context.cs.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  widget.selectedCategories.isEmpty
                      ? 'Show All Results'
                      : 'Apply (${widget.selectedCategories.length} selected)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: context.cs.surface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}