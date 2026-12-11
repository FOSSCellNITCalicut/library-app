import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:library_nitc/cache/cache_policy.dart';
import 'package:library_nitc/cache/cache_store.dart';
import 'package:library_nitc/cache/cached_http_client.dart';
import 'package:library_nitc/auth_provider.dart';
import 'package:library_nitc/globals.dart' show appCacheStore, kBackendBaseUrl;

const String _backendBaseUrl = kBackendBaseUrl;

/// Message shown on every screen once the backend has rejected both the
/// access token and the refresh token, i.e. there is no way back but a
/// fresh login.
const String sessionExpiredMessage = 'Session expired. Please log in again.';

/// Thrown by [UserProvider]'s authenticated requests when the session is
/// dead: the access token was rejected and the silent refresh failed too.
///
/// [toString] is the message to show to the user.
class SessionExpiredException implements Exception {
  const SessionExpiredException();

  @override
  String toString() => sessionExpiredMessage;
}

class CheckedOutBook {
  final int biblioId;
  final int issueId;
  final String title;
  final String author;
  final String dueDate;
  final int renewalsAllowed;
  final int renewalsRemaining;
  final String? coverUrl;

  CheckedOutBook({
    required this.biblioId,
    required this.issueId,
    required this.title,
    required this.author,
    required this.dueDate,
    required this.renewalsAllowed,
    required this.renewalsRemaining,
    this.coverUrl,
  });

  factory CheckedOutBook.fromJson(Map<String, dynamic> json) {
    return CheckedOutBook(
      biblioId: json['biblio_id'] as int,
      issueId: json['issue_id'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      author: json['author'] as String? ?? '',
      dueDate: json['due_date'] as String? ?? '',
      renewalsAllowed: json['renewals_allowed'] as int? ?? 0,
      renewalsRemaining: json['renewals_remaining'] as int? ?? 0,
      coverUrl: (json['cover_url'] ?? json['coverImage']) as String?,
    );
  }
}

class LoanSummary {
  final int loanCount;
  final int loanLimit;

  LoanSummary({required this.loanCount, required this.loanLimit});

  factory LoanSummary.fromJson(Map<String, dynamic> json) {
    return LoanSummary(
      loanCount: json['loan_count'] as int? ?? 0,
      loanLimit: json['loan_limit'] as int? ?? 0,
    );
  }
}

class UserProfile {
  final String rollNo;
  final String name;
  final String? email;
  final LoanSummary loanSummary;
  final List<CheckedOutBook> checkedOutBooks;

  UserProfile({
    required this.rollNo,
    required this.name,
    this.email,
    required this.loanSummary,
    required this.checkedOutBooks,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      rollNo: json['roll_no'] as String,
      name: json['name'] as String,
      email: json['email'] as String?,
      loanSummary: LoanSummary.fromJson(
        json['loan_summary'] as Map<String, dynamic>,
      ),
      checkedOutBooks:
          (json['checked_out_books'] as List<dynamic>? ?? [])
              .map((e) => CheckedOutBook.fromJson(e as Map<String, dynamic>))
              .toList(),
    );
  }
}

class FineHistoryItem {
  final double amount;
  final String date;
  final String status;

  FineHistoryItem({
    required this.amount,
    required this.date,
    required this.status,
  });

  factory FineHistoryItem.fromJson(Map<String, dynamic> json) {
    return FineHistoryItem(
      amount: (json['amount'] as num).toDouble(),
      date: json['date'] as String? ?? '',
      status: json['status'] as String? ?? '',
    );
  }
}

class PickupBranch {
  final String code;
  final String name;
  final bool isDefault;

  PickupBranch({
    required this.code,
    required this.name,
    required this.isDefault,
  });

  factory PickupBranch.fromJson(Map<String, dynamic> json) {
    return PickupBranch(
      code: json['code'] as String,
      name: json['name'] as String,
      isDefault: json['is_default'] as bool? ?? false,
    );
  }
}

class HoldForm {
  final bool holdable;
  final List<PickupBranch> branches;

  HoldForm({required this.holdable, required this.branches});

  factory HoldForm.fromJson(Map<String, dynamic> json) {
    return HoldForm(
      holdable: json['holdable'] as bool? ?? false,
      branches:
          (json['branches'] as List<dynamic>? ?? [])
              .map((e) => PickupBranch.fromJson(e as Map<String, dynamic>))
              .toList(),
    );
  }
}

class HoldItem {
  final String reserveId;
  final int biblioId;
  final String title;
  final String branch;
  final String status;

  HoldItem({
    required this.reserveId,
    required this.biblioId,
    required this.title,
    required this.branch,
    required this.status,
  });

  factory HoldItem.fromJson(Map<String, dynamic> json) {
    return HoldItem(
      reserveId: json['reserve_id'] as String,
      biblioId: json['biblio_id'] as int,
      title: json['title'] as String? ?? '',
      branch: json['branch'] as String? ?? '',
      status: json['status'] as String? ?? '',
    );
  }
}

class CancelHoldResult {
  final bool success;
  final String message;

  CancelHoldResult({required this.success, required this.message});
}

class RenewResult {
  final bool success;
  final String message;

  RenewResult({required this.success, required this.message});
}

class BookStatus {
  final bool borrowedByCurrentUser;
  final int issueId;
  final int renewalsAllowed;
  final int renewalsRemaining;

  BookStatus({
    required this.borrowedByCurrentUser,
    required this.issueId,
    required this.renewalsAllowed,
    required this.renewalsRemaining,
  });

  factory BookStatus.fromJson(Map<String, dynamic> json) {
    return BookStatus(
      borrowedByCurrentUser: json['borrowed_by_current_user'] as bool? ?? false,
      issueId: json['issue_id'] as int? ?? 0,
      renewalsAllowed: json['renewals_allowed'] as int? ?? 0,
      renewalsRemaining: json['renewals_remaining'] as int? ?? 0,
    );
  }
}

class PlaceHoldResult {
  final bool success;
  final String message;

  PlaceHoldResult({required this.success, required this.message});
}

/// Fetches the data behind the Profile and Fines pages.
///
/// The three fetches (profile / fines / fines history) are independent --
/// each backs a different screen with its own loading state, so a failure in
/// one shouldn't block the others from showing.
class UserProvider extends ChangeNotifier {
  UserProfile? profile;
  bool profileLoading = false;
  String? profileError;
  // P3 — session-level cache: fetch once at login, then only re-fetch if
  // more than [_profileStaleDuration] has passed (e.g. on app foreground).
  DateTime? _profileFetchedAt;
  static const _profileStaleDuration = Duration(hours: 1);

  double? outstandingFine;
  bool finesLoading = false;
  String? finesError;

  List<FineHistoryItem>? fineHistory;
  bool historyLoading = false;
  String? historyError;

  List<HoldItem>? holds;
  bool holdsLoading = false;
  String? holdsError;

  late final CachedHttpClient _finesClient;
  late final CachedHttpClient _holdsClient;
  late final CachedHttpClient _bookStatusClient;
  late final CachedHttpClient _holdFormClient;

  /// The app's [AuthProvider], wired up in `main`. Optional so tests can
  /// build a provider on its own; when present it lets any authenticated
  /// request attempt a silent token refresh after a 401.
  final AuthProvider? _auth;

  UserProvider({AuthProvider? auth, http.Client? httpClient, CacheStore? cacheStore})
      : _auth = auth {
    final store = cacheStore ?? appCacheStore;
    _finesClient = CachedHttpClient(
      namespace: 'user_fines',
      policy: CachePolicy.userFines,
      httpClient: httpClient,
      cacheStore: store,
    );
    _holdsClient = CachedHttpClient(
      namespace: 'user_holds',
      policy: CachePolicy.userHolds,
      httpClient: httpClient,
      cacheStore: store,
    );
    _bookStatusClient = CachedHttpClient(
      namespace: 'book_status',
      policy: CachePolicy.bookStatus,
      httpClient: httpClient,
      cacheStore: store,
    );
    _holdFormClient = CachedHttpClient(
      namespace: 'hold_form',
      policy: CachePolicy.holdForm,
      httpClient: httpClient,
      cacheStore: store,
    );
  }

  /// True once the backend has rejected both tokens; the profile and home
  /// screens key off this to offer the LOGIN button.
  bool get sessionExpired => profileError == sessionExpiredMessage;

  /// Records a dead session.
  ///
  /// The cached profile is dropped first: a screen that already holds profile
  /// data (`profile != null`) never reaches the session-expired branch, so
  /// without this an expired session stays invisible until some action fails
  /// with a generic "Server error (401)".
  void markSessionExpired() {
    profile = null;
    _profileFetchedAt = null;
    profileLoading = false;
    profileError = sessionExpiredMessage;
    notifyListeners();
  }

  /// Runs an authenticated request, recovering once from an expired access
  /// token: silent refresh, then a single retry with the new token.
  ///
  /// When the refresh token is dead too, records the session expiry (so the
  /// profile and home screens can offer the LOGIN button) and throws
  /// [SessionExpiredException] so the calling screen shows a real message
  /// instead of `Server error (401)`.
  ///
  /// [cacheClient] is invalidated for [uri] after a refresh, because
  /// [CachedHttpClient] caches a non-2xx response (401 included) for its
  /// failure TTL and would otherwise replay it on the retry.
  Future<http.Response> _guardSession(
    Uri uri,
    Future<http.Response> Function(String token) request,
    String accessToken, {
    AuthProvider? auth,
    CachedHttpClient? cacheClient,
  }) async {
    final authProvider = auth ?? _auth;
    var token = accessToken;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await request(token);
        if (response.statusCode != 401) return response;
      } catch (error) {
        // CachedHttpClient throws for non-2xx instead of returning them.
        if (!_isUnauthorized(error)) rethrow;
      }
      if (attempt == 1) break; // refreshed and retried, still unauthorized.
      if (authProvider == null || !await authProvider.tryRefresh()) break;
      cacheClient?.invalidate(uri);
      final refreshed = authProvider.accessToken;
      if (refreshed == null) break;
      token = refreshed;
    }
    markSessionExpired();
    throw const SessionExpiredException();
  }

  /// A 401 as seen through [CachedHttpClient], which throws
  /// `Exception('HTTP 401: ...')` for non-2xx responses instead of
  /// returning them.
  static bool _isUnauthorized(Object error) =>
      error.toString().contains('HTTP 401');

  Future<void> fetchProfile(
    String accessToken, {
    bool forceRefresh = false,
    AuthProvider? authProvider,
  }) async {
    // Return cached profile if it's still fresh, unless a force-refresh is requested.
    if (!forceRefresh &&
        profile != null &&
        _profileFetchedAt != null &&
        DateTime.now().difference(_profileFetchedAt!) < _profileStaleDuration) {
      return;
    }

    profileLoading = true;
    profileError = null;
    notifyListeners();
    try {
      final uri = Uri.parse('$_backendBaseUrl/api/v1/user/me');
      final response = await _guardSession(
        uri,
        (token) => http.get(uri, headers: {'Authorization': 'Bearer $token'}),
        accessToken,
        auth: authProvider,
      );
      profile = UserProfile.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
      _profileFetchedAt = DateTime.now();
    } on SessionExpiredException {
      // _guardSession already recorded it through markSessionExpired(); the
      // loading flag is reset in the finally below.
    } catch (e) {
      profileError ??= 'Could not load your profile.';
    } finally {
      profileLoading = false;
      notifyListeners();
    }
  }

  /// Clears all cached user data, call on logout.
  void clearUserData() {
    profile = null;
    _profileFetchedAt = null;
    profileLoading = false;
    profileError = null;

    outstandingFine = null;
    finesLoading = false;
    finesError = null;

    fineHistory = null;
    historyLoading = false;
    historyError = null;

    holds = null;
    holdsLoading = false;
    holdsError = null;

    notifyListeners();
  }

  Future<void> fetchFines(String accessToken) async {
    finesLoading = true;
    finesError = null;
    notifyListeners();
    try {
      final uri = Uri.parse('$_backendBaseUrl/api/v1/user/fines');
      final response = await _guardSession(
        uri,
        (token) => _finesClient.get(
          uri,
          headers: {'Authorization': 'Bearer $token'},
        ),
        accessToken,
        cacheClient: _finesClient,
      );
      if (response.statusCode != 200) {
        throw 'Server error (${response.statusCode})';
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      outstandingFine = (data['outstanding_fine'] as num).toDouble();
    } on SessionExpiredException {
      finesError = sessionExpiredMessage;
    } catch (e) {
      finesError = 'Could not load your fine information.';
    } finally {
      finesLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchFinesHistory(String accessToken) async {
    historyLoading = true;
    historyError = null;
    notifyListeners();
    try {
      final uri = Uri.parse('$_backendBaseUrl/api/v1/user/fines/history');
      final response = await _guardSession(
        uri,
        (token) => http.get(uri, headers: {'Authorization': 'Bearer $token'}),
        accessToken,
      );
      if (response.statusCode != 200) {
        throw 'Server error (${response.statusCode})';
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      fineHistory =
          (data['items'] as List<dynamic>? ?? [])
              .map((e) => FineHistoryItem.fromJson(e as Map<String, dynamic>))
              .toList();
    } on SessionExpiredException {
      historyError = sessionExpiredMessage;
    } catch (e) {
      historyError = 'Could not load your fine history.';
    } finally {
      historyLoading = false;
      notifyListeners();
    }
  }

  /// One-off lookup, not cached on the provider -- used by BookDetailCard to
  /// decide whether to show Renew or Place Hold, and to get issue_id and
  /// renewal counts for the in-app renew dialog.
  /// Throws on any failure; callers should treat that as "not borrowed".
  Future<BookStatus> fetchBookStatus(String accessToken, int biblioId) async {
    final uri = Uri.parse('$_backendBaseUrl/api/v1/user/book-status/$biblioId');
    final response = await _guardSession(
      uri,
      (token) => _bookStatusClient.get(uri, headers: {'Authorization': 'Bearer $token'}),
      accessToken,
      cacheClient: _bookStatusClient,
    );
    if (response.statusCode != 200) {
      throw 'Server error (${response.statusCode})';
    }
    return BookStatus.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// One-off lookup for PlaceHoldScreen: which pickup branches are offered
  /// and whether Koha will accept a hold on this book at all.
  /// Throws on any failure; callers should show a "try the OPAC website" state.
  Future<HoldForm> fetchHoldForm(String accessToken, int biblioId) async {
    final uri = Uri.parse('$_backendBaseUrl/api/v1/user/holds/$biblioId/form');
    final response = await _guardSession(
      uri,
      (token) => _holdFormClient.get(uri, headers: {'Authorization': 'Bearer $token'}),
      accessToken,
      cacheClient: _holdFormClient,
    );
    if (response.statusCode != 200) {
      throw 'Server error (${response.statusCode})';
    }
    return HoldForm.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// Submits the hold. Never throws on a Koha-side rejection -- that comes
  /// back as PlaceHoldResult(success: false, message: ...) so the caller can
  /// show Koha's actual reason instead of a generic error.
  Future<PlaceHoldResult> placeHold(
    String accessToken,
    int biblioId,
    String branchCode,
  ) async {
    final uri = Uri.parse('$_backendBaseUrl/api/v1/user/holds/$biblioId');
    final response = await _guardSession(
      uri,
      (token) => http.post(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'branch_code': branchCode}),
      ),
      accessToken,
    );
    if (response.statusCode != 200) {
      throw 'Server error (${response.statusCode})';
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final result = PlaceHoldResult(
      success: data['success'] as bool? ?? false,
      message: data['message'] as String? ?? 'Could not place hold.',
    );
    _holdsClient.invalidateAll();
    return result;
  }

  Future<void> fetchHolds(String accessToken) async {
    holdsLoading = true;
    holdsError = null;
    notifyListeners();
    try {
      final uri = Uri.parse('$_backendBaseUrl/api/v1/user/holds');
      final response = await _guardSession(
        uri,
        (token) => _holdsClient.get(uri, headers: {'Authorization': 'Bearer $token'}),
        accessToken,
        cacheClient: _holdsClient,
      );
      if (response.statusCode != 200) {
        throw 'Server error (${response.statusCode})';
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      holds =
          (data['items'] as List<dynamic>? ?? [])
              .map((e) => HoldItem.fromJson(e as Map<String, dynamic>))
              .toList();
    } on SessionExpiredException {
      holdsError = sessionExpiredMessage;
    } catch (e) {
      holdsError = 'Could not load your holds.';
    } finally {
      holdsLoading = false;
      notifyListeners();
    }
  }

  /// Renews a checked-out book. On success, re-fetches the profile so the
  /// updated due date and remaining renewal count are reflected immediately.
  /// Never throws on a Koha-side rejection -- that comes back as
  /// RenewResult(success: false, message: ...).
  Future<RenewResult> renewBook(String accessToken, int issueId) async {
    final uri = Uri.parse('$_backendBaseUrl/api/v1/user/renew/$issueId');
    final response = await _guardSession(
      uri,
      (token) => http.post(uri, headers: {'Authorization': 'Bearer $token'}),
      accessToken,
    );
    if (response.statusCode != 200) {
      throw 'Server error (${response.statusCode})';
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final result = RenewResult(
      success: data['success'] as bool? ?? false,
      message: data['message'] as String? ?? 'Could not renew.',
    );
    if (result.success) {
      _bookStatusClient.invalidateAll();
      // The guard may have rotated the token, so re-read it: the access
      // token passed in could already be rejected by the backend.
      await fetchProfile(
        _auth?.accessToken ?? accessToken,
        forceRefresh: true,
        authProvider: _auth,
      );
    }
    return result;
  }

  /// Never throws on a Koha-side rejection -- comes back as
  /// CancelHoldResult(success: false, message: ...) so the caller can show
  /// Koha's actual reason. On success, removes the hold from the cached list
  /// so the screen updates without a full re-fetch.
  Future<CancelHoldResult> cancelHold(
    String accessToken,
    String reserveId,
  ) async {
    final uri = Uri.parse('$_backendBaseUrl/api/v1/user/holds/$reserveId/cancel');
    final response = await _guardSession(
      uri,
      (token) => http.post(uri, headers: {'Authorization': 'Bearer $token'}),
      accessToken,
    );
    if (response.statusCode != 200) {
      throw 'Server error (${response.statusCode})';
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final result = CancelHoldResult(
      success: data['success'] as bool? ?? false,
      message: data['message'] as String? ?? 'Could not cancel hold.',
    );
    if (result.success) {
      _holdsClient.invalidateAll();
      holds = holds?.where((h) => h.reserveId != reserveId).toList();
      notifyListeners();
    }
    return result;
  }
}
