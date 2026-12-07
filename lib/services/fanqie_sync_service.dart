import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/fanqie_library_import.dart';
import '../models/media_item.dart';
import 'api_client.dart';
import 'app_log.dart';
import 'fanqie_sync_api.dart';
import 'library_store.dart';
import 'platform_channel.dart';
import 'shelf_store.dart';

/// Status shown on the 番茄账号同步 page.
@immutable
class FanqieSyncStatus {
  const FanqieSyncStatus({
    this.loggedIn,
    this.needsLogin = false,
    this.busy = false,
    this.pendingProgress = 0,
    this.pendingShelf = 0,
    this.lastUpload,
    this.lastPull,
    this.lastPullApplied = 0,
    this.lastShelfAdded = 0,
    this.lastShelfRemoved = 0,
    this.lastError,
  });

  /// Null while not checked yet.
  final bool? loggedIn;
  final bool needsLogin;
  final bool busy;
  final int pendingProgress;
  final int pendingShelf;
  final DateTime? lastUpload;
  final DateTime? lastPull;
  final int lastPullApplied;
  final int lastShelfAdded;
  final int lastShelfRemoved;
  final String? lastError;

  FanqieSyncStatus copyWith({
    bool? loggedIn,
    bool? needsLogin,
    bool? busy,
    int? pendingProgress,
    int? pendingShelf,
    DateTime? lastUpload,
    DateTime? lastPull,
    int? lastPullApplied,
    int? lastShelfAdded,
    int? lastShelfRemoved,
    String? lastError,
    bool clearError = false,
  }) => FanqieSyncStatus(
    loggedIn: loggedIn ?? this.loggedIn,
    needsLogin: needsLogin ?? this.needsLogin,
    busy: busy ?? this.busy,
    pendingProgress: pendingProgress ?? this.pendingProgress,
    pendingShelf: pendingShelf ?? this.pendingShelf,
    lastUpload: lastUpload ?? this.lastUpload,
    lastPull: lastPull ?? this.lastPull,
    lastPullApplied: lastPullApplied ?? this.lastPullApplied,
    lastShelfAdded: lastShelfAdded ?? this.lastShelfAdded,
    lastShelfRemoved: lastShelfRemoved ?? this.lastShelfRemoved,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );
}

/// One reader position waiting to be uploaded.
@immutable
class FanqiePendingProgress {
  const FanqiePendingProgress({
    required this.bookId,
    required this.itemId,
    required this.index,
    required this.chapterProgress,
    required this.timeMs,
  });

  final String bookId;
  final String itemId;
  final int index;
  final double chapterProgress;
  final int timeMs;

  Map<String, dynamic> toJson() => {
    'bookId': bookId,
    'itemId': itemId,
    'index': index,
    'progress': chapterProgress,
    'time': timeMs,
  };

  static FanqiePendingProgress? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final bookId = raw['bookId']?.toString() ?? '';
    final itemId = raw['itemId']?.toString() ?? '';
    if (!FanqieSyncApi.isValidId(bookId) || !FanqieSyncApi.isValidId(itemId)) {
      return null;
    }
    return FanqiePendingProgress(
      bookId: bookId,
      itemId: itemId,
      index: (raw['index'] as num?)?.toInt() ?? 0,
      chapterProgress: (raw['progress'] as num?)?.toDouble() ?? 0,
      timeMs: (raw['time'] as num?)?.toInt() ?? 0,
    );
  }
}

/// What one pull changed locally.
@immutable
class FanqiePullResult {
  const FanqiePullResult({
    this.shelfAdded = 0,
    this.shelfRemoved = 0,
    this.progressUpdated = 0,
  });

  final int shelfAdded;
  final int shelfRemoved;
  final int progressUpdated;

  bool get isEmpty =>
      shelfAdded == 0 && shelfRemoved == 0 && progressUpdated == 0;
}

/// Two-way sync between this app and the user's own 番茄 account.
///
/// * Reader positions are pushed to `update_progress` only after the reader
///   is left: page turns and chapter changes just update a per-book pending
///   entry (one request per book per reading session). A position that could
///   not be sent (killed app, no network) is retried on the next exit or the
///   next start.
/// * Shelf changes are pushed only from explicit user actions (toggle, multi
///   remove, undo). Imports, backup restores, WebDAV sync and「清空」never reach
///   the account, so a local wipe cannot delete the remote shelf.
/// * The account shelf is read directly on start/resume (throttled) and on
///  「立即同步」: novels on the 番茄 shelf appear on the local shelf, and books
///   removed there leave it — but only books an earlier pull saw on the
///   account, so a local-only addition is never deleted.
/// * Remote positions are applied newer-than-local only, and never for the
///   chapter the reader is already in (that would discard the in-chapter
///   offset). Books new to this device get a chapter anchor without a
///   directory request; the reader resolves it on open.
///
/// The credential is the web-login cookie kept by the native 番茄登录 WebView
/// (Android, iOS, macOS, Windows). It is read on demand through the `session`
/// channel method and never persisted by Dart. Hosts without that method fall
/// back to the cookie returned by an explicit login for the current process.
///
/// Both switches default to on, but nothing is queued or pulled until this
/// device is linked to an account (a login, or a saved session seen by
/// [refreshLoginState]). Local shelf edits made before linking therefore never
/// replay onto the account, and logging out drops the queues and the remote
/// shelf memory so another account starts clean.
class FanqieSync with WidgetsBindingObserver {
  FanqieSync({
    FanqieSyncApi? api,
    Future<String?> Function()? sessionCookie,
    Future<Map<String, dynamic>?> Function(String id)? historyEntry,
    Future<int> Function(List<Map<String, dynamic>> records)? mergeHistory,
    Future<List<Chapter>> Function(String bookId)? directory,
    FanqieLocalShelf? shelf,
    DateTime Function()? clock,
  }) : _api = api ?? FanqieSyncApi(),
       _ownsApi = api == null,
       _shelf = shelf ?? const FanqieLocalShelf(),
       _sessionCookieOverride = sessionCookie,
       _historyEntry = historyEntry ?? LibraryStore.instance.historyEntry,
       _mergeHistory = mergeHistory ?? LibraryStore.instance.mergeFanqie,
       _directory = directory ?? _defaultDirectory,
       _clock = clock ?? DateTime.now;

  static final FanqieSync instance = FanqieSync();

  static const _account = AppMethodChannel('fqapp/fanqie_account');
  static const progressEnabledKey = 'fanqie_sync_progress';
  static const shelfEnabledKey = 'fanqie_sync_shelf';
  static const linkedKey = 'fanqie_sync_linked';
  static const _pendingProgressKey = 'fanqie_sync_pending_progress';
  static const _pendingShelfKey = 'fanqie_sync_pending_shelf';
  static const _lastUploadedKey = 'fanqie_sync_last_uploaded';
  static const _remoteShelfKey = 'fanqie_sync_remote_shelf';
  static const _maxDirectoryLookups = 10;
  static const _pullThrottle = Duration(minutes: 10);

  final FanqieSyncApi _api;
  final bool _ownsApi;
  final Future<String?> Function()? _sessionCookieOverride;
  final Future<Map<String, dynamic>?> Function(String id) _historyEntry;
  final Future<int> Function(List<Map<String, dynamic>> records) _mergeHistory;
  final Future<List<Chapter>> Function(String bookId) _directory;
  final FanqieLocalShelf _shelf;
  final DateTime Function() _clock;

  final ValueNotifier<FanqieSyncStatus> status = ValueNotifier(
    const FanqieSyncStatus(),
  );

  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _observing = false;
  bool progressEnabled = true;
  bool shelfEnabled = true;

  /// True once this device has seen a 番茄 session; cleared by [logout].
  bool linked = false;

  final Map<String, FanqiePendingProgress> _pending = {};
  final Map<String, bool> _pendingShelf = {};

  /// bookId → last item id this device uploaded, to ignore our own echo.
  final Map<String, String> _lastUploaded = {};

  /// Shelf actions sent recently, honoured over a possibly lagging snapshot.
  final Map<String, (bool, DateTime)> _recentShelf = {};

  /// Book ids the last successful pull saw on the account shelf.
  final Set<String> _remoteShelf = {};
  String? _memoryCookie;
  Future<void> _queue = Future.value();
  DateTime? _lastPullAttempt;
  Timer? _startupPullTimer;
  Timer? _startupFlushTimer;
  Timer? _flushSoonTimer;

  bool get enabled => progressEnabled || shelfEnabled;

  /// Linked to an account and at least one switch on.
  bool get active => linked && enabled;

  Map<String, FanqiePendingProgress> get pendingProgress =>
      Map.unmodifiable(_pending);
  Map<String, bool> get pendingShelf => Map.unmodifiable(_pendingShelf);

  static Future<List<Chapter>> _defaultDirectory(String bookId) async =>
      (await ApiClient.instance.directoryChapters(
        bookId,
      )).expand((volume) => volume).toList();

  Future<void> init({bool observeLifecycle = true}) async {
    if (_initialized) return;
    _initialized = true;
    final prefs = _prefs = await SharedPreferences.getInstance();
    progressEnabled = prefs.getBool(progressEnabledKey) ?? true;
    shelfEnabled = prefs.getBool(shelfEnabledKey) ?? true;
    linked = prefs.getBool(linkedKey) ?? false;
    _restoreQueues(prefs);
    _publish();
    if (observeLifecycle) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
      // Let the local backend come up before resolving directories. An
      // unlinked device does not touch the session store at startup (on
      // Windows that would spin up WebView2); the 我的 card checks it.
      if (active) {
        _startupPullTimer?.cancel();
        _startupPullTimer = Timer(const Duration(seconds: 8), () {
          _startupPullTimer = null;
          unawaited(pull().catchError((_) => null));
        });
      }
      if (linked && (_pending.isNotEmpty || _pendingShelf.isNotEmpty)) {
        _startupFlushTimer?.cancel();
        _startupFlushTimer = Timer(const Duration(seconds: 10), () {
          _startupFlushTimer = null;
          unawaited(flush());
        });
      }
    }
  }

  void _restoreQueues(SharedPreferences prefs) {
    try {
      final progress = jsonDecode(prefs.getString(_pendingProgressKey) ?? '{}');
      if (progress is Map) {
        for (final raw in progress.values) {
          final entry = FanqiePendingProgress.fromJson(raw);
          if (entry != null) _pending[entry.bookId] = entry;
        }
      }
      final shelf = jsonDecode(prefs.getString(_pendingShelfKey) ?? '{}');
      if (shelf is Map) {
        for (final entry in shelf.entries) {
          final id = entry.key.toString();
          if (FanqieSyncApi.isValidId(id) && entry.value is bool) {
            _pendingShelf[id] = entry.value as bool;
          }
        }
      }
      final remote = jsonDecode(prefs.getString(_remoteShelfKey) ?? '[]');
      if (remote is List) {
        _remoteShelf.addAll(remote.map((id) => id.toString()));
      }
      final uploaded = jsonDecode(prefs.getString(_lastUploadedKey) ?? '{}');
      if (uploaded is Map) {
        for (final entry in uploaded.entries) {
          _lastUploaded[entry.key.toString()] = entry.value.toString();
        }
      }
    } on FormatException {
      // A corrupt queue only loses unsent work; it must not block startup.
    }
  }

  Future<void> _persistQueues() async {
    final prefs = _prefs;
    if (prefs == null) return;
    // Bound the echo map: it only matters for recently read books.
    while (_lastUploaded.length > 300) {
      _lastUploaded.remove(_lastUploaded.keys.first);
    }
    await prefs.setString(
      _pendingProgressKey,
      jsonEncode({for (final e in _pending.entries) e.key: e.value.toJson()}),
    );
    await prefs.setString(_pendingShelfKey, jsonEncode(_pendingShelf));
    await prefs.setString(_lastUploadedKey, jsonEncode(_lastUploaded));
    await prefs.setString(_remoteShelfKey, jsonEncode(_remoteShelf.toList()));
  }

  void _publish() {
    status.value = status.value.copyWith(
      pendingProgress: _pending.length,
      pendingShelf: _pendingShelf.length,
    );
  }

  // ---------------------------------------------------------------- settings

  Future<void> setProgressEnabled(bool value) async {
    progressEnabled = value;
    await _prefs?.setBool(progressEnabledKey, value);
    if (!value) {
      _pending.clear();
      await _persistQueues();
    }
    _publish();
  }

  Future<void> setShelfEnabled(bool value) async {
    shelfEnabled = value;
    await _prefs?.setBool(shelfEnabledKey, value);
    if (!value) {
      _pendingShelf.clear();
      // Re-enabling starts over: nothing is removed until a pull sees it.
      _remoteShelf.clear();
      await _persistQueues();
    }
    _publish();
  }

  // ------------------------------------------------------------- credentials

  Future<String?> _cookie() async {
    final override = _sessionCookieOverride;
    if (override != null) return override();
    try {
      final cookie = await _account.invokeMethod<String>('session');
      if (cookie != null && cookie.isNotEmpty) return cookie;
      if (cookie != null) return null;
    } on MissingPluginException {
      // Desktop hosts have no silent session getter.
    } on PlatformException {
      // Fall through to the process-local copy.
    } catch (_) {
      // Desktop dispatcher throws plain errors for unknown methods.
    }
    return _memoryCookie;
  }

  Future<void> _setLinked(bool value) async {
    linked = value;
    await _prefs?.setBool(linkedKey, value);
  }

  /// Opens the official login page; returns true when a session came back.
  /// A successful login links the device and starts the first sync.
  Future<bool> login({bool? dark, bool eink = false}) async {
    final cookie = await _account.invokeMethod<String>('login', {
      'dark': dark,
      'eink': eink,
    });
    if (cookie == null || cookie.isEmpty) return false;
    _memoryCookie = cookie;
    await _setLinked(true);
    status.value = status.value.copyWith(
      loggedIn: true,
      needsLogin: false,
      clearError: true,
    );
    unawaited(flush());
    unawaited(pull(force: true).catchError((_) => null));
    return true;
  }

  /// Clears the saved web login and unlinks this device. Unsent changes and
  /// the remote shelf memory belong to that account and are dropped.
  Future<void> logout() async {
    _cancelTimers();
    await _account.invokeMethod<void>('clearSession');
    _memoryCookie = null;
    await _setLinked(false);
    _pending.clear();
    _pendingShelf.clear();
    _remoteShelf.clear();
    _lastUploaded.clear();
    _recentShelf.clear();
    _lastPullAttempt = null;
    await _persistQueues();
    status.value = const FanqieSyncStatus(loggedIn: false);
    _publish();
  }

  /// Checks the saved session. A session found on an unlinked device (for
  /// example a login made from 导入番茄书架 before this card existed) links it and starts a sync.
  Future<bool> refreshLoginState() async {
    final cookie = await _cookie();
    final loggedIn = cookie != null && cookie.isNotEmpty;
    status.value = status.value.copyWith(
      loggedIn: loggedIn,
      needsLogin: loggedIn ? status.value.needsLogin : false,
    );
    if (loggedIn && !linked) {
      await _setLinked(true);
      unawaited(pull(force: true).catchError((_) => null));
    }
    return loggedIn;
  }

  // ---------------------------------------------------------------- progress

  /// Hands one reader history snapshot to the sync queue. Never uploads by
  /// itself: the reader calls [flushSoon] when it closes.
  ///
  /// Accepts only 番茄 novels: `kind == 'book'`, no other source, numeric book
  /// and chapter ids. Shuqi, imported TXT/EPUB, comics and audio are ignored.
  void recordProgress(Map<String, dynamic> entry) {
    if (!linked || !progressEnabled) return;
    final pending = progressFromHistory(entry);
    if (pending == null) return;
    _pending[pending.bookId] = pending;
    unawaited(_persistQueues());
    _publish();
  }

  /// Projects a reader history entry onto the upload shape, or null when the
  /// entry is not a 番茄 novel position.
  static FanqiePendingProgress? progressFromHistory(
    Map<String, dynamic> entry,
  ) {
    if (entry['kind'] != 'book') return null;
    final source = entry['source'];
    if (source != null && source != 'fanqie') return null;
    if (entry['contentId'] != null) return null;
    final bookId = (entry['bookId'] ?? entry['id'])?.toString() ?? '';
    final itemId = entry['chapterId']?.toString() ?? '';
    if (!FanqieSyncApi.isValidId(bookId) || !FanqieSyncApi.isValidId(itemId)) {
      return null;
    }
    final index = (entry['episode'] as num?)?.toInt() ?? 0;
    final count = (entry['chapterCount'] as num?)?.toInt() ?? 0;
    final whole = (entry['progress'] as num?)?.toDouble() ?? 0;
    // The reader stores a whole-book fraction: (index + inChapter) / count.
    final inChapter = count > 0 && whole.isFinite
        ? (whole * count - index).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final time = (entry['time'] as num?)?.toInt() ?? 0;
    return FanqiePendingProgress(
      bookId: bookId,
      itemId: itemId,
      index: index < 0 ? 0 : index,
      chapterProgress: inChapter,
      timeMs: time > 0 ? time : DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Uploads after [delay], giving an in-flight reader save time to land.
  void flushSoon([Duration delay = const Duration(seconds: 1)]) {
    if (!active) return;
    _flushSoonTimer?.cancel();
    _flushSoonTimer = Timer(delay, () {
      _flushSoonTimer = null;
      unawaited(flush());
    });
  }

  // ------------------------------------------------------------------- shelf

  /// Mirrors an explicit user shelf action to the account.
  void shelfChanged(MediaItem item, {required bool onShelf}) {
    if (!linked || !shelfEnabled) return;
    if (item.kind != 'book' || item.source != 'fanqie') return;
    if (!FanqieSyncApi.isValidId(item.id)) return;
    _pendingShelf[item.id] = onShelf;
    unawaited(_persistQueues());
    _publish();
    unawaited(flush());
  }

  // ------------------------------------------------------------------ upload

  /// Sends every queued shelf action and reader position. Serialized.
  Future<void> flush() => _serial(_flush);

  Future<void> _serial(Future<void> Function() task) {
    final next = _queue.then((_) => task()).catchError((Object error) {
      AppLog.w('fanqie-sync', '同步任务失败', error: error);
    });
    _queue = next;
    return next;
  }

  Future<void> _flush() async {
    if (_pending.isEmpty && _pendingShelf.isEmpty) return;
    final cookie = await _cookie();
    if (cookie == null || cookie.isEmpty) {
      status.value = status.value.copyWith(
        loggedIn: false,
        lastError: '未登录番茄账号，改动已排队',
      );
      return;
    }
    _setBusy(true);
    try {
      await _flushShelf(cookie);
      for (final item in _pending.values.toList()) {
        await _api.uploadProgress(
          cookie,
          bookId: item.bookId,
          itemId: item.itemId,
          index: item.index,
          chapterProgress: item.chapterProgress,
          readTimestampSeconds: item.timeMs ~/ 1000,
        );
        _lastUploaded[item.bookId] = item.itemId;
        // A newer position recorded during the request stays queued.
        if (identical(_pending[item.bookId], item)) {
          _pending.remove(item.bookId);
        }
      }
      status.value = status.value.copyWith(
        loggedIn: true,
        needsLogin: false,
        lastUpload: _clock(),
        clearError: true,
      );
    } on FanqieAuthExpired catch (error) {
      status.value = status.value.copyWith(
        loggedIn: false,
        needsLogin: true,
        lastError: error.message,
      );
    } on Object catch (error) {
      status.value = status.value.copyWith(lastError: '上传失败：$error');
    } finally {
      await _persistQueues();
      _setBusy(false);
      _publish();
    }
  }

  Future<void> _flushShelf(String cookie) async {
    for (final entry in _pendingShelf.entries.toList()) {
      if (entry.value) {
        await _api.shelfAdd(cookie, entry.key);
      } else {
        await _api.shelfRemove(cookie, entry.key);
      }
      _recentShelf[entry.key] = (entry.value, _clock());
      if (_pendingShelf[entry.key] == entry.value) {
        _pendingShelf.remove(entry.key);
      }
    }
  }

  void _setBusy(bool busy) {
    status.value = status.value.copyWith(busy: busy);
  }

  // -------------------------------------------------------------------- pull

  /// Reads the account shelf and positions into this device. Null when
  /// skipped (disabled, throttled or not logged in).
  Future<FanqiePullResult?> pull({bool force = false}) {
    if (!active) return Future.value(null);
    final now = _clock();
    final last = _lastPullAttempt;
    if (!force && last != null && now.difference(last) < _pullThrottle) {
      return Future.value(null);
    }
    _lastPullAttempt = now;
    final completer = Completer<FanqiePullResult?>();
    unawaited(
      _serial(() async {
        try {
          completer.complete(await _pull());
        } catch (error, stack) {
          completer.completeError(error, stack);
        }
      }),
    );
    return completer.future;
  }

  Future<FanqiePullResult?> _pull() async {
    final cookie = await _cookie();
    if (cookie == null || cookie.isEmpty) {
      status.value = status.value.copyWith(loggedIn: false);
      return null;
    }
    _setBusy(true);
    try {
      // Local shelf actions go up first so the snapshot below includes them.
      // Reader positions are not sent here: they wait for the reader to close.
      // Keep this pull's own actions authoritative even if the snapshot lags.
      final localIntent = Map<String, bool>.of(_pendingShelf);
      if (shelfEnabled) await _flushShelf(cookie);
      final remoteShelf = shelfEnabled && _shelf.isReady
          ? [
              for (final book in await _api.fetchShelf(cookie))
                if (book.isNovel) book,
            ]
          : null;
      final progress = <String, FanqieRemoteProgress>{
        if (progressEnabled)
          for (final item in await _api.fetchProgress(cookie))
            item.bookId: item,
      };

      var added = 0;
      var removed = 0;
      final titles = <String, FanqieBookDetail>{};
      final onRemoteShelf = <String>{};
      if (remoteShelf != null) {
        final result = await _applyShelf(
          cookie,
          remoteShelf,
          progress,
          localIntent,
        );
        added = result.added;
        removed = result.removed;
        titles.addAll(result.details);
        onRemoteShelf.addAll(remoteShelf.map((book) => book.bookId));
      }

      var updated = 0;
      if (progressEnabled) {
        final records = <Map<String, dynamic>>[];
        var lookups = 0;
        for (final item in progress.values) {
          final record = await _pullRecord(
            item,
            onRemoteShelf: onRemoteShelf,
            detail: titles[item.bookId],
            resolveDirectory: lookups < _maxDirectoryLookups,
          );
          if (record == null) continue;
          if (record.remove('_lookedUp') == true) lookups++;
          records.add(record);
        }
        if (records.isNotEmpty) updated = await _mergeHistory(records);
      }
      final result = FanqiePullResult(
        shelfAdded: added,
        shelfRemoved: removed,
        progressUpdated: updated,
      );
      status.value = status.value.copyWith(
        loggedIn: true,
        needsLogin: false,
        lastPull: _clock(),
        lastPullApplied: updated,
        lastShelfAdded: added,
        lastShelfRemoved: removed,
        clearError: true,
      );
      return result;
    } on FanqieAuthExpired catch (error) {
      status.value = status.value.copyWith(
        loggedIn: false,
        needsLogin: true,
        lastError: error.message,
      );
      rethrow;
    } on Object catch (error) {
      status.value = status.value.copyWith(lastError: '拉取失败：$error');
      rethrow;
    } finally {
      await _persistQueues();
      _setBusy(false);
      _publish();
    }
  }

  Future<({int added, int removed, Map<String, FanqieBookDetail> details})>
  _applyShelf(
    String cookie,
    List<FanqieShelfBook> remote,
    Map<String, FanqieRemoteProgress> progress,
    Map<String, bool> localIntent,
  ) async {
    final now = _clock();
    _recentShelf.removeWhere(
      (_, sent) => now.difference(sent.$2) > const Duration(minutes: 2),
    );
    bool? intent(String id) =>
        _pendingShelf[id] ?? localIntent[id] ?? _recentShelf[id]?.$1;
    final local = <String, ShelfRecord>{
      for (final record in _shelf.records())
        if (record.item.kind == 'book' &&
            record.item.source == 'fanqie' &&
            FanqieSyncApi.isValidId(record.item.id))
          record.item.id: record,
    };
    final remoteIds = {for (final book in remote) book.bookId};
    final toAdd = [
      for (final book in remote)
        // A local removal that has not reached the account yet wins.
        if (!local.containsKey(book.bookId) && intent(book.bookId) != false)
          book,
    ];
    final toRemove = [
      for (final id in local.keys)
        if (_remoteShelf.contains(id) &&
            !remoteIds.contains(id) &&
            intent(id) != true)
          id,
    ];
    final details = toAdd.isEmpty
        ? const <String, FanqieBookDetail>{}
        : await _api.fetchDetails(cookie, {
            for (final book in toAdd)
              book.bookId: progress[book.bookId]?.itemId ?? '0',
          });
    final nowMs = now.millisecondsSinceEpoch;
    if (toAdd.isNotEmpty) {
      await _shelf.add([
        for (final book in toAdd)
          ShelfRecord(
            item: MediaItem(
              id: book.bookId,
              title: details[book.bookId]?.title.isNotEmpty == true
                  ? details[book.bookId]!.title
                  : '未知作品',
              cover: details[book.bookId]?.cover ?? '',
              author: details[book.bookId]?.author ?? '',
              badge: '',
              ep: '',
              kind: 'book',
            ),
            addedAt: DateTime.fromMillisecondsSinceEpoch(
              book.addedAtMs > 0 ? book.addedAtMs : nowMs,
            ),
          ),
      ]);
    }
    if (toRemove.isNotEmpty) {
      await _shelf.remove([
        for (final id in toRemove) ShelfStore.keyOf(local[id]!.item),
      ]);
    }
    _remoteShelf
      ..clear()
      ..addAll(remoteIds);
    return (added: toAdd.length, removed: toRemove.length, details: details);
  }

  Future<Map<String, dynamic>?> _pullRecord(
    FanqieRemoteProgress item, {
    required Set<String> onRemoteShelf,
    required FanqieBookDetail? detail,
    required bool resolveDirectory,
  }) async {
    // An unsent local position is newer by definition.
    if (_pending.containsKey(item.bookId)) return null;
    // Our own upload coming back.
    if (_lastUploaded[item.bookId] == item.itemId) return null;
    final local = await _historyEntry(item.bookId);
    final remoteMs = item.readTimestampSeconds * 1000;
    if (local == null) {
      // A book new to this device: only shelf books get a reading record.
      if (!onRemoteShelf.contains(item.bookId)) return null;
      final shelfItem = _shelf
          .records()
          .where((r) => r.item.kind == 'book' && r.item.id == item.bookId)
          .firstOrNull
          ?.item;
      return {
        'id': item.bookId,
        'bookId': item.bookId,
        'kind': 'book',
        'title': shelfItem?.title ?? detail?.title ?? '',
        'cover': shelfItem?.cover ?? detail?.cover ?? '',
        'author': shelfItem?.author ?? detail?.author ?? '',
        'time': remoteMs,
        'chapterId': item.itemId,
      };
    }
    if (local['kind'] != 'book') return null;
    final source = local['source'];
    if (source != null && source != 'fanqie') return null;
    // Same chapter: keep the precise local in-chapter offset.
    if (local['chapterId']?.toString() == item.itemId) return null;
    final localTime = (local['time'] as num?)?.toInt() ?? 0;
    // A few seconds of slack absorbs clock skew between devices.
    if (remoteMs <= localTime + 5000) return null;
    final record = <String, dynamic>{
      'id': item.bookId,
      'bookId': item.bookId,
      'kind': 'book',
      'title': local['title'] ?? '',
      'cover': local['cover'] ?? '',
      'author': local['author'] ?? '',
      'time': remoteMs,
      // No 'fanqieImported': that flag is sticky and labels the book「番茄导入」.
      'chapterId': item.itemId,
    };
    if (resolveDirectory) {
      record['_lookedUp'] = true;
      try {
        final chapters = await _directory(item.bookId);
        if (chapters.isNotEmpty) {
          record['chapterCount'] = chapters.length;
          resolveFanqieChapter(record, chapters);
        }
      } catch (_) {
        // The reader resolves the chapter id against the directory on open.
      }
    }
    return record;
  }

  // --------------------------------------------------------------- lifecycle

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Backgrounding while a book is open is not leaving it: nothing is sent
    // then. Unsent positions go out on the next reader exit or app start.
    if (state == AppLifecycleState.resumed) {
      unawaited(pull().catchError((_) => null));
    }
  }

  void _cancelTimers() {
    _startupPullTimer?.cancel();
    _startupPullTimer = null;
    _startupFlushTimer?.cancel();
    _startupFlushTimer = null;
    _flushSoonTimer?.cancel();
    _flushSoonTimer = null;
  }

  @visibleForTesting
  void dispose() {
    _cancelTimers();
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    if (_ownsApi && !identical(this, instance)) {
      _api.close();
    }
  }
}

/// The local shelf operations a pull needs; a seam for tests.
class FanqieLocalShelf {
  const FanqieLocalShelf();

  bool get isReady => ShelfStore.instance.isReady;

  List<ShelfRecord> records() => ShelfStore.instance.records();

  /// Adds without touching the account (this is the account's own data).
  Future<void> add(List<ShelfRecord> records) =>
      ShelfStore.instance.mergeFanqie(records);

  Future<void> remove(List<String> keys) =>
      ShelfStore.instance.removeKeys(keys);
}
