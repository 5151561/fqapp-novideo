import '../../models/author_profile.dart';
import '../../models/book_comment.dart';
import '../../models/book_detail.dart';
import '../../models/category_front.dart';
import '../../models/chapter_ideas.dart';
import '../../models/chapter_media.dart';
import '../../models/chapter_summary.dart';
import '../../models/comment_reply.dart';
import '../../models/home_cell.dart';
import '../../models/media_item.dart';
import '../../models/rank.dart';
import '../../models/search_discovery.dart';
import '../../models/ugc_story.dart';
import '../../services/api_client.dart';
import '../../services/backend_transport.dart';
import '../../services/chapter_text_formatter.dart';
import '../../services/home_feed_cache.dart';
import '../../services/rank_cache.dart';
import '../services/api/api_services.dart';

/// Single source of truth for remote catalog discovery, book metadata,
/// chapter content, rankings, UGC short stories, and their feed/rank caches.
abstract interface class CatalogRepository {
  /// Binds backend calls executed within [body] to [request] for cancellation.
  Future<T> withCancellation<T>(
    BackendRequest request,
    Future<T> Function() body,
  );

  // --- Homepage & feed cache ------------------------------------------------

  Future<HomepagePage> fetchHomepagePage({
    int tabType = 2,
    int offset = 0,
    String? sessionId,
    int? tabIndex,
    int? lastTabIndex,
  });

  Future<void> warmUpHomeFeedCache();

  HomeFeedSnapshot? loadHomeFeedSnapshot(int tabIndex);

  Future<void> saveHomeFeedSnapshot(
    int tabIndex,
    List<MediaItem> items, {
    required bool hasMore,
    List<HomeCell> cells = const [],
  });

  // --- Search & discovery ---------------------------------------------------

  Future<List<SearchTab>> searchTabs(
    String query, {
    int page = 1,
    int? tabType,
    int? offset,
  });

  Future<Map<String, dynamic>> searchRaw(String query, {int page = 1});

  Future<MediaItem?> lookupMediaById(String input);

  Future<SearchCue> searchCue({int tabType = 2, String tabName = ''});

  Future<List<SearchSuggestion>> searchSuggestions(String query);

  Future<HotSearch> hotSearch();

  Future<CategoryFront> categoryFront({int tab = 1});

  // --- Book detail, directory & chapter content -----------------------------

  Future<BookDetail> bookDetail(String bookId);

  Future<Map<String, dynamic>> detailRaw(String bookId, {String tab = '小说'});

  Future<List<List<Chapter>>> directoryChapters(
    String bookId, {
    String tab = '小说',
  });

  Future<Map<String, dynamic>> directoryRaw(
    String bookId, {
    String tab = '小说',
  });

  Future<ChapterContent> chapterContent(String itemId);

  Future<String> contentText(
    String itemId, {
    String tab = '小说',
    Duration? timeout,
  });

  Future<List<ComicImage>> comicImages(String itemId, {String? bookId});

  Future<ChapterSummary> chapterSummaries(String bookId, List<String> itemIds);

  Future<BookCommentPage> bookComments(
    String bookId, {
    int count = 10,
    int offset = 0,
  });

  Future<ChapterIdeas> chapterIdeas(
    String itemId, {
    String? itemVersion,
    int commentSource = 3,
  });

  Future<BookCommentPage> paragraphComments(
    String bookId,
    String itemId, {
    required String itemVersion,
    required int paraIndex,
    int count = 20,
    String? cursor,
  });

  Future<CommentReplyPage> commentReplies(
    String bookId,
    String commentId, {
    required String groupId,
    int commentSource = 501,
    int count = 20,
    int? commentType,
    int? groupType,
    int? serverChannel,
    String? itemId,
    int? paraIndex,
    String? itemVersion,
  });

  Future<CommentReplyPage> paragraphCommentReplies(
    String bookId,
    String chapterId,
    BookComment comment, {
    int? paraIndex,
    String? itemVersion,
  });

  Future<BookCommentPage> commentsByIds(
    String bookId,
    String itemId,
    List<String> commentIds,
  );

  // --- Ranks & rank cache ---------------------------------------------------

  Future<RankCatalog> rankCatalog();

  Future<RankBoard> rankBoard({
    required String rankId,
    required int algo,
    int categoryId = 0,
    int offset = 0,
    int startAt = 1,
  });

  Future<void> warmUpRankCache();

  RankCatalogSnapshot? loadCachedRankCatalog();

  Future<void> saveCachedRankCatalog(RankCatalog catalog);

  RankBoardSnapshot? loadCachedRankBoard({
    required String rankId,
    required int algo,
    required int categoryId,
  });

  Future<void> saveCachedRankBoard({
    required String rankId,
    required int algo,
    required int categoryId,
    required RankBoard board,
  });

  // --- Authors & UGC stories ------------------------------------------------

  Future<AuthorProfile> authorProfile(String authorId);

  Future<UgcStoryPage> ugcStories({int offset = 0, String? sessionId});

  Future<UgcStoryDetail> ugcStoryDetail(String postId);

  // --- Shuqi endpoints & backend utility ------------------------------------

  Future<Map<String, dynamic>> shuqiSearch(String key);

  Future<Map<String, dynamic>> shuqiBook(String bookId);

  Future<Map<String, dynamic>> shuqiToc(String bookId);

  Future<Map<String, dynamic>> shuqiChapter(String bookId, String chapterId);

  String absoluteUrl(String value);

  Future<bool> health();
}

/// Default [CatalogRepository] backed by focused domain API services
/// ([CatalogApiService], [SearchApiService], [ReaderApiService],
/// [ApiTransportClient]) together with [HomeFeedCache] and [RankCache].
class ApiCatalogRepository implements CatalogRepository {
  ApiCatalogRepository({
    ApiTransportClient? transportClient,
    CatalogApiService? catalogApi,
    SearchApiService? searchApi,
    ReaderApiService? readerApi,
    ApiClient? apiClient,
    HomeFeedCache? homeFeedCache,
    RankCache? rankCache,
  }) : _transport =
           transportClient ?? (apiClient ?? ApiClient.instance).transportClient,
       _catalogApi =
           catalogApi ??
           (transportClient != null
               ? CatalogApiService(transportClient)
               : (apiClient ?? ApiClient.instance).catalog),
       _searchApi =
           searchApi ??
           (transportClient != null
               ? SearchApiService(transportClient)
               : (apiClient ?? ApiClient.instance).searchApi),
       _readerApi =
           readerApi ??
           (transportClient != null
               ? ReaderApiService(transportClient)
               : (apiClient ?? ApiClient.instance).reader),
       _homeFeedCache = homeFeedCache ?? HomeFeedCache.instance,
       _rankCache = rankCache ?? RankCache.instance;

  final ApiTransportClient _transport;
  final CatalogApiService _catalogApi;
  final SearchApiService _searchApi;
  final ReaderApiService _readerApi;
  final HomeFeedCache _homeFeedCache;
  final RankCache _rankCache;

  @override
  Future<T> withCancellation<T>(
    BackendRequest request,
    Future<T> Function() body,
  ) => _transport.withCancellation(request, body);

  @override
  Future<HomepagePage> fetchHomepagePage({
    int tabType = 2,
    int offset = 0,
    String? sessionId,
    int? tabIndex,
    int? lastTabIndex,
  }) => _catalogApi.homepagePage(
    tabType: tabType,
    offset: offset,
    sessionId: sessionId,
    tabIndex: tabIndex,
    lastTabIndex: lastTabIndex,
  );

  @override
  Future<void> warmUpHomeFeedCache() => _homeFeedCache.warmUp();

  @override
  HomeFeedSnapshot? loadHomeFeedSnapshot(int tabIndex) =>
      _homeFeedCache.load(tabIndex);

  @override
  Future<void> saveHomeFeedSnapshot(
    int tabIndex,
    List<MediaItem> items, {
    required bool hasMore,
    List<HomeCell> cells = const [],
  }) => _homeFeedCache.save(tabIndex, items, hasMore: hasMore, cells: cells);

  @override
  Future<List<SearchTab>> searchTabs(
    String query, {
    int page = 1,
    int? tabType,
    int? offset,
  }) => _searchApi.searchTabs(
    query,
    page: page,
    tabType: tabType,
    offset: offset,
  );

  @override
  Future<Map<String, dynamic>> searchRaw(String query, {int page = 1}) =>
      _searchApi.search(query, page: page);

  @override
  Future<MediaItem?> lookupMediaById(String input) =>
      _searchApi.lookupMediaById(input);

  @override
  Future<SearchCue> searchCue({int tabType = 2, String tabName = ''}) =>
      _searchApi.searchCue(tabType: tabType, tabName: tabName);

  @override
  Future<List<SearchSuggestion>> searchSuggestions(String query) =>
      _searchApi.searchSuggestions(query);

  @override
  Future<HotSearch> hotSearch() => _searchApi.hotSearch();

  @override
  Future<CategoryFront> categoryFront({int tab = 1}) =>
      _catalogApi.categoryFront(tab: tab);

  @override
  Future<BookDetail> bookDetail(String bookId) => _catalogApi.bookDetail(bookId);

  @override
  Future<Map<String, dynamic>> detailRaw(
    String bookId, {
    String tab = '小说',
  }) => _catalogApi.detail(bookId, tab: tab);

  @override
  Future<List<List<Chapter>>> directoryChapters(
    String bookId, {
    String tab = '小说',
  }) => _readerApi.directoryChapters(bookId, tab: tab);

  @override
  Future<Map<String, dynamic>> directoryRaw(
    String bookId, {
    String tab = '小说',
  }) => _readerApi.directory(bookId, tab: tab);

  @override
  Future<ChapterContent> chapterContent(String itemId) =>
      _readerApi.chapterContent(itemId);

  @override
  Future<String> contentText(
    String itemId, {
    String tab = '小说',
    Duration? timeout,
  }) => _readerApi.contentText(itemId, tab: tab, timeout: timeout);

  @override
  Future<List<ComicImage>> comicImages(String itemId, {String? bookId}) =>
      _readerApi.comicImages(itemId, bookId: bookId);

  @override
  Future<ChapterSummary> chapterSummaries(
    String bookId,
    List<String> itemIds,
  ) => _readerApi.chapterSummaries(bookId, itemIds);

  @override
  Future<BookCommentPage> bookComments(
    String bookId, {
    int count = 10,
    int offset = 0,
  }) => _readerApi.bookComments(bookId, count: count, offset: offset);

  @override
  Future<ChapterIdeas> chapterIdeas(
    String itemId, {
    String? itemVersion,
    int commentSource = 3,
  }) => _readerApi.chapterIdeas(
    itemId,
    itemVersion: itemVersion,
    commentSource: commentSource,
  );

  @override
  Future<BookCommentPage> paragraphComments(
    String bookId,
    String itemId, {
    required String itemVersion,
    required int paraIndex,
    int count = 20,
    String? cursor,
  }) => _readerApi.paragraphComments(
    bookId,
    itemId,
    itemVersion: itemVersion,
    paraIndex: paraIndex,
    count: count,
    cursor: cursor,
  );

  @override
  Future<CommentReplyPage> commentReplies(
    String bookId,
    String commentId, {
    required String groupId,
    int commentSource = 501,
    int count = 20,
    int? commentType,
    int? groupType,
    int? serverChannel,
    String? itemId,
    int? paraIndex,
    String? itemVersion,
  }) => _readerApi.commentReplies(
    bookId,
    commentId,
    groupId: groupId,
    commentSource: commentSource,
    count: count,
    commentType: commentType,
    groupType: groupType,
    serverChannel: serverChannel,
    itemId: itemId,
    paraIndex: paraIndex,
    itemVersion: itemVersion,
  );

  @override
  Future<CommentReplyPage> paragraphCommentReplies(
    String bookId,
    String chapterId,
    BookComment comment, {
    int? paraIndex,
    String? itemVersion,
  }) => _readerApi.paragraphCommentReplies(
    bookId,
    chapterId,
    comment,
    paraIndex: paraIndex,
    itemVersion: itemVersion,
  );

  @override
  Future<BookCommentPage> commentsByIds(
    String bookId,
    String itemId,
    List<String> commentIds,
  ) => _readerApi.commentsByIds(bookId, itemId, commentIds);

  @override
  Future<RankCatalog> rankCatalog() => _catalogApi.rankCatalog();

  @override
  Future<RankBoard> rankBoard({
    required String rankId,
    required int algo,
    int categoryId = 0,
    int offset = 0,
    int startAt = 1,
  }) => _catalogApi.rankBoard(
    rankId: rankId,
    algo: algo,
    categoryId: categoryId,
    offset: offset,
    startAt: startAt,
  );

  @override
  Future<void> warmUpRankCache() => _rankCache.warmUp();

  @override
  RankCatalogSnapshot? loadCachedRankCatalog() => _rankCache.loadCatalog();

  @override
  Future<void> saveCachedRankCatalog(RankCatalog catalog) =>
      _rankCache.saveCatalog(catalog);

  @override
  RankBoardSnapshot? loadCachedRankBoard({
    required String rankId,
    required int algo,
    required int categoryId,
  }) => _rankCache.loadBoard(
    rankId: rankId,
    algo: algo,
    categoryId: categoryId,
  );

  @override
  Future<void> saveCachedRankBoard({
    required String rankId,
    required int algo,
    required int categoryId,
    required RankBoard board,
  }) => _rankCache.saveBoard(
    rankId: rankId,
    algo: algo,
    categoryId: categoryId,
    board: board,
  );

  @override
  Future<AuthorProfile> authorProfile(String authorId) =>
      _catalogApi.authorProfile(authorId);

  @override
  Future<UgcStoryPage> ugcStories({int offset = 0, String? sessionId}) =>
      _catalogApi.ugcStories(offset: offset, sessionId: sessionId);

  @override
  Future<UgcStoryDetail> ugcStoryDetail(String postId) =>
      _catalogApi.ugcStoryDetail(postId);

  @override
  Future<Map<String, dynamic>> shuqiSearch(String key) =>
      _searchApi.shuqiSearch(key);

  @override
  Future<Map<String, dynamic>> shuqiBook(String bookId) =>
      _catalogApi.shuqiBook(bookId);

  @override
  Future<Map<String, dynamic>> shuqiToc(String bookId) =>
      _catalogApi.shuqiToc(bookId);

  @override
  Future<Map<String, dynamic>> shuqiChapter(String bookId, String chapterId) =>
      _catalogApi.shuqiChapter(bookId, chapterId);

  @override
  String absoluteUrl(String value) => _transport.absoluteUrl(value);

  @override
  Future<bool> health() => _transport.health();
}
