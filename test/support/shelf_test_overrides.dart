import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:fqapp/services/book_updates.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/connectivity_status.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/ui/features/shelf/shelf.dart';

/// Builds Riverpod [Override]s for testing [LibraryPage] and [LibraryCachedView]
/// without constructor injection seams.
List<Override> shelfTestOverrides({
  ChapterCache? cacheStore,
  CachedLibrary? cachedLibrary,
  ReaderStore? readerStore,
  Future<ConnectivityView> Function()? connectivity,
  BookDirectoryLoader? directoryLoader,
  BookChapterCountLoader? chapterCountLoader,
  Duration? updateCheckInterval,
  ShelfViewModel? viewModel,
}) => [
  if (cacheStore != null)
    shelfChapterCacheProvider.overrideWithValue(cacheStore),
  if (cachedLibrary != null)
    cachedLibraryProvider.overrideWithValue(cachedLibrary),
  if (readerStore != null)
    shelfReaderStoreProvider.overrideWithValue(readerStore),
  if (connectivity != null)
    shelfConnectivityProvider.overrideWithValue(connectivity),
  if (directoryLoader != null)
    shelfDirectoryLoaderProvider.overrideWithValue(directoryLoader),
  if (chapterCountLoader != null)
    shelfChapterCountLoaderProvider.overrideWithValue(chapterCountLoader),
  if (updateCheckInterval != null)
    shelfUpdateCheckIntervalProvider.overrideWithValue(updateCheckInterval),
  if (viewModel != null) shelfViewModelProvider.overrideWithValue(viewModel),
];
