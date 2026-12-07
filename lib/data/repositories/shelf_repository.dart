import 'package:flutter/foundation.dart';

import '../../models/media_item.dart';
import '../../services/classic_shelf_layout.dart';
import '../../services/imported_book_store.dart';
import '../../services/shelf_group_store.dart';
import '../../services/shelf_store.dart';

/// Pure-data bookshelf layout mode, decoupled from UI widgets/icons.
///
/// Order matches the persisted integer index of [ClassicShelfLayout]
/// (`0 = grid`, `1 = doubleColumn`, `2 = list`).
enum ShelfLayoutMode { grid, doubleColumn, list }

/// Single source of truth for bookshelf entries, custom groups, shelf layout,
/// and locally imported TXT/EPUB books.
abstract interface class ShelfRepository {
  bool get isReady;
  bool get isGroupsReady;

  ValueListenable<int> get shelfListenable;
  ValueListenable<int> get groupsListenable;
  Listenable get layoutListenable;

  Future<void> init();

  // --- Shelf records --------------------------------------------------------

  List<ShelfRecord> records();

  bool contains(String kind, String id, {String source = 'fanqie'});

  bool containsItem(MediaItem item);

  Future<bool> toggle(MediaItem item);

  /// Optimistically adds or removes [item] on the in-memory shelf without
  /// waiting for disk persistence. [persisted] completes once written or
  /// throws after rolling back.
  ({bool onShelf, Future<void> persisted}) toggleNow(MediaItem item);

  Future<void> add(MediaItem item);

  Future<void> removeKeys(Iterable<String> keys);

  Future<void> restoreAll(Iterable<ShelfRecord> records);

  Future<void> clear();

  Future<int> mergeBackup(Iterable<ShelfRecord> records);

  Future<int> mergeFanqie(Iterable<ShelfRecord> records);

  // --- Shelf groups ---------------------------------------------------------

  Map<String, String> get groups;

  String groupOf(MediaItem item);

  String groupOfKey(String contentKey);

  String groupNameOf(String category);

  bool matchesCategory(MediaItem item, String category);

  String? resolveCategory(String category);

  Future<String> addGroup(String name);

  Future<void> renameGroup(String id, String name);

  Future<void> removeGroup(String id);

  Future<void> assignMany(Iterable<MediaItem> items, String group);

  Future<void> assignKeys(Iterable<String> contentKeys, String group);

  Future<void> unassignMany(Iterable<MediaItem> items);

  Future<void> removeAssignments(Iterable<String> contentKeys);

  Map<String, dynamic> backupGroupOrganization();

  Future<ShelfGroupMerge> mergeGroupBackup(Object? organization);

  // --- Classic shelf layout -------------------------------------------------

  ShelfLayoutMode get layoutMode;

  Future<void> loadLayout();

  Future<void> setLayoutMode(ShelfLayoutMode mode);

  // --- Locally imported books -----------------------------------------------

  Future<ImportedBook?> pickAndImportBook();

  Future<ImportedBook> importBookBytes({
    required String fileName,
    required Uint8List bytes,
    String? decodedText,
    int? sourceByteLength,
  });

  Future<ImportedBook?> importedBook(String id);

  Future<List<ImportedBook>> importedBooks();

  Future<bool> deleteImportedBook(String id);

  Future<String> importedChapterText(String bookId, String chapterId);
}

/// Default [ShelfRepository] backed by [ShelfStore], [ShelfGroupStore],
/// [ClassicShelfLayout], and [ImportedBookStore].
class HiveShelfRepository implements ShelfRepository {
  HiveShelfRepository({
    ShelfStore? shelfStore,
    ShelfGroupStore? shelfGroupStore,
    ClassicShelfLayout? classicShelfLayout,
    ImportedBookStore? importedBookStore,
  }) : _shelfStore = shelfStore ?? ShelfStore.instance,
       _shelfGroupStore = shelfGroupStore ?? ShelfGroupStore.instance,
       _classicShelfLayout = classicShelfLayout ?? ClassicShelfLayout.instance,
       _importedBookStore = importedBookStore ?? ImportedBookStore.instance;

  final ShelfStore _shelfStore;
  final ShelfGroupStore _shelfGroupStore;
  final ClassicShelfLayout _classicShelfLayout;
  final ImportedBookStore _importedBookStore;

  @override
  bool get isReady => _shelfStore.isReady;

  @override
  bool get isGroupsReady => _shelfGroupStore.isReady;

  @override
  ValueListenable<int> get shelfListenable => _shelfStore.listenable;

  @override
  ValueListenable<int> get groupsListenable => _shelfGroupStore.listenable;

  @override
  Listenable get layoutListenable => _classicShelfLayout;

  @override
  Future<void> init() async {
    await _shelfStore.init();
    await _shelfGroupStore.init();
    await _classicShelfLayout.load();
  }

  @override
  List<ShelfRecord> records() => _shelfStore.records();

  @override
  bool contains(String kind, String id, {String source = 'fanqie'}) =>
      _shelfStore.contains(kind, id, source: source);

  @override
  bool containsItem(MediaItem item) => _shelfStore.containsItem(item);

  @override
  Future<bool> toggle(MediaItem item) => _shelfStore.toggle(item);

  @override
  ({bool onShelf, Future<void> persisted}) toggleNow(MediaItem item) =>
      _shelfStore.toggleNow(item);

  @override
  Future<void> add(MediaItem item) => _shelfStore.add(item);

  @override
  Future<void> removeKeys(Iterable<String> keys) =>
      _shelfStore.removeKeys(keys);

  @override
  Future<void> restoreAll(Iterable<ShelfRecord> records) =>
      _shelfStore.restoreAll(records);

  @override
  Future<void> clear() => _shelfStore.clear();

  @override
  Future<int> mergeBackup(Iterable<ShelfRecord> records) =>
      _shelfStore.mergeBackup(records);

  @override
  Future<int> mergeFanqie(Iterable<ShelfRecord> records) =>
      _shelfStore.mergeFanqie(records);

  @override
  Map<String, String> get groups => _shelfGroupStore.groups;

  @override
  String groupOf(MediaItem item) => _shelfGroupStore.groupOf(item);

  @override
  String groupOfKey(String contentKey) =>
      _shelfGroupStore.groupOfKey(contentKey);

  @override
  String groupNameOf(String category) => _shelfGroupStore.nameOf(category);

  @override
  bool matchesCategory(MediaItem item, String category) =>
      _shelfGroupStore.matches(item, category);

  @override
  String? resolveCategory(String category) =>
      _shelfGroupStore.resolveCategory(category);

  @override
  Future<String> addGroup(String name) => _shelfGroupStore.addGroup(name);

  @override
  Future<void> renameGroup(String id, String name) =>
      _shelfGroupStore.renameGroup(id, name);

  @override
  Future<void> removeGroup(String id) => _shelfGroupStore.removeGroup(id);

  @override
  Future<void> assignMany(Iterable<MediaItem> items, String group) =>
      _shelfGroupStore.assignMany(items, group);

  @override
  Future<void> assignKeys(Iterable<String> contentKeys, String group) =>
      _shelfGroupStore.assignKeys(contentKeys, group);

  @override
  Future<void> unassignMany(Iterable<MediaItem> items) =>
      _shelfGroupStore.unassignMany(items);

  @override
  Future<void> removeAssignments(Iterable<String> contentKeys) =>
      _shelfGroupStore.removeAssignments(contentKeys);

  @override
  Map<String, dynamic> backupGroupOrganization() =>
      _shelfGroupStore.backupOrganization();

  @override
  Future<ShelfGroupMerge> mergeGroupBackup(Object? organization) =>
      _shelfGroupStore.mergeBackup(organization);

  @override
  ShelfLayoutMode get layoutMode {
    final index = _classicShelfLayout.layoutIndex;
    return index >= 0 && index < ShelfLayoutMode.values.length
        ? ShelfLayoutMode.values[index]
        : ShelfLayoutMode.grid;
  }

  @override
  Future<void> loadLayout() => _classicShelfLayout.load();

  @override
  Future<void> setLayoutMode(ShelfLayoutMode mode) =>
      _classicShelfLayout.setLayoutIndex(mode.index);

  @override
  Future<ImportedBook?> pickAndImportBook() =>
      _importedBookStore.pickAndImport();

  @override
  Future<ImportedBook> importBookBytes({
    required String fileName,
    required Uint8List bytes,
    String? decodedText,
    int? sourceByteLength,
  }) => _importedBookStore.importBytes(
    fileName: fileName,
    bytes: bytes,
    decodedText: decodedText,
    sourceByteLength: sourceByteLength,
  );

  @override
  Future<ImportedBook?> importedBook(String id) => _importedBookStore.book(id);

  @override
  Future<List<ImportedBook>> importedBooks() => _importedBookStore.books();

  @override
  Future<bool> deleteImportedBook(String id) =>
      _importedBookStore.deleteBook(id);

  @override
  Future<String> importedChapterText(String bookId, String chapterId) =>
      _importedBookStore.chapterText(bookId, chapterId);
}
