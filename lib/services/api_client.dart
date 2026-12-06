import 'package:http/http.dart' as http;

import '../data/services/api/api_services.dart';
import '../models/author_profile.dart';
import '../models/book_comment.dart';
import '../models/book_detail.dart';
import '../models/category_front.dart';
import '../models/chapter_ideas.dart';
import '../models/chapter_media.dart';
import '../models/chapter_summary.dart';
import '../models/comment_reply.dart';
import '../models/homepage_page.dart';
import '../models/media_item.dart';
import '../models/rank.dart';
import '../models/search_discovery.dart';
import '../models/ugc_story.dart';
import 'backend_transport.dart';
import 'chapter_text_formatter.dart';

export '../data/services/api/api_transport_client.dart' show ApiException;
export '../models/homepage_page.dart';

/// Backwards-compatible facade over the focused domain API services under
/// `lib/data/services/api/`.
///
/// New data-layer code should inject [CatalogApiService], [SearchApiService],
/// [ReaderApiService], or [FanqieAccountApiService] via Riverpod providers.
class ApiClient {
  ApiClient({
    http.Client? client,
    BackendTransport? transport,
    String? baseUrl,
    Duration timeout = const Duration(seconds: 20),
    Duration comicTimeout = const Duration(seconds: 90),
    ApiTransportClient? transportClient,
    CatalogApiService? catalogService,
    SearchApiService? searchService,
    ReaderApiService? readerService,
    FanqieAccountApiService? fanqieAccountService,
  }) : this._fromTransport(
         transportClient ??
             ApiTransportClient(
               client: client,
               transport: transport,
               baseUrl: baseUrl,
               timeout: timeout,
               comicTimeout: comicTimeout,
             ),
         catalogService: catalogService,
         searchService: searchService,
         readerService: readerService,
         fanqieAccountService: fanqieAccountService,
       );

  ApiClient._fromTransport(
    this.transportClient, {
    CatalogApiService? catalogService,
    SearchApiService? searchService,
    ReaderApiService? readerService,
    FanqieAccountApiService? fanqieAccountService,
  }) : catalog = catalogService ?? CatalogApiService(transportClient),
       searchApi = searchService ?? SearchApiService(transportClient),
       reader = readerService ?? ReaderApiService(transportClient),
       fanqieAccount =
           fanqieAccountService ?? FanqieAccountApiService(transportClient);

  static final ApiClient instance = ApiClient();

  final ApiTransportClient transportClient;
  final CatalogApiService catalog;
  final SearchApiService searchApi;
  final ReaderApiService reader;
  final FanqieAccountApiService fanqieAccount;

  // --- Shared transport helpers ---------------------------------------------

  Future<T> withCancellation<T>(
    BackendRequest request,
    Future<T> Function() body,
  ) => transportClient.withCancellation(request, body);

  String absoluteUrl(String value) => transportClient.absoluteUrl(value);

  Future<bool> health() => transportClient.health();

  // --- Fanqie account -------------------------------------------------------

  Future<Map<String, dynamic>> fanqieLibraryResource({
    required String cookie,
    required String resource,
    String? deviceId,
    int offset = 0,
    int bookType = 0,
    List<String> bookIds = const [],
    String? folderId,
  }) => fanqieAccount.fanqieLibraryResource(
    cookie: cookie,
    resource: resource,
    deviceId: deviceId,
    offset: offset,
    bookType: bookType,
    bookIds: bookIds,
    folderId: folderId,
  );

  Future<Map<String, dynamic>> fanqieBookMetadata(String bookId) =>
      fanqieAccount.fanqieBookMetadata(bookId);

  Future<Map<String, dynamic>> fanqieHistoryPage({
    required String cookie,
    required int offset,
    required int lastMinReadTimestampMs,
    required bool firstLoad,
    String? deviceId,
  }) => fanqieAccount.fanqieHistoryPage(
    cookie: cookie,
    offset: offset,
    lastMinReadTimestampMs: lastMinReadTimestampMs,
    firstLoad: firstLoad,
    deviceId: deviceId,
  );

  // --- Search & discovery ---------------------------------------------------

  Future<Map<String, dynamic>> search(String query, {int page = 1}) =>
      searchApi.search(query, page: page);

  Future<Map<String, dynamic>> shuqiSearch(String key) =>
      searchApi.shuqiSearch(key);

  Future<List<SearchTab>> searchTabs(
    String query, {
    int page = 1,
    int? tabType,
    int? offset,
  }) => searchApi.searchTabs(
    query,
    page: page,
    tabType: tabType,
    offset: offset,
  );

  Future<MediaItem?> lookupMediaById(String input) =>
      searchApi.lookupMediaById(input);

  Future<List<SearchSuggestion>> searchSuggestions(String query) =>
      searchApi.searchSuggestions(query);

  Future<HotSearch> hotSearch() => searchApi.hotSearch();

  Future<SearchCue> searchCue({int tabType = 2, String tabName = ''}) =>
      searchApi.searchCue(tabType: tabType, tabName: tabName);

  // --- Catalog, ranks, categories, authors, UGC, Shuqi ----------------------

  Future<HomepagePage> homepagePage({
    int tabType = 2,
    int offset = 0,
    String? sessionId,
    int? tabIndex,
    int? lastTabIndex,
  }) => catalog.homepagePage(
    tabType: tabType,
    offset: offset,
    sessionId: sessionId,
    tabIndex: tabIndex,
    lastTabIndex: lastTabIndex,
  );

  Future<Map<String, dynamic>> detail(String bookId, {String tab = '小说'}) =>
      catalog.detail(bookId, tab: tab);

  Future<BookDetail> bookDetail(String bookId) => catalog.bookDetail(bookId);

  Future<CategoryFront> categoryFront({int tab = 1}) =>
      catalog.categoryFront(tab: tab);

  Future<AuthorProfile> authorProfile(String authorId) =>
      catalog.authorProfile(authorId);

  Future<RankCatalog> rankCatalog() => catalog.rankCatalog();

  Future<RankBoard> rankBoard({
    required String rankId,
    required int algo,
    int categoryId = 0,
    int offset = 0,
    int startAt = 1,
  }) => catalog.rankBoard(
    rankId: rankId,
    algo: algo,
    categoryId: categoryId,
    offset: offset,
    startAt: startAt,
  );

  Future<UgcStoryPage> ugcStories({int offset = 0, String? sessionId}) =>
      catalog.ugcStories(offset: offset, sessionId: sessionId);

  Future<UgcStoryDetail> ugcStoryDetail(String postId) =>
      catalog.ugcStoryDetail(postId);

  Future<Map<String, dynamic>> shuqiBook(String bookId) =>
      catalog.shuqiBook(bookId);

  Future<Map<String, dynamic>> shuqiToc(String bookId) =>
      catalog.shuqiToc(bookId);

  Future<Map<String, dynamic>> shuqiChapter(String bookId, String chapterId) =>
      catalog.shuqiChapter(bookId, chapterId);

  // --- Reader, directory, comments, ideas, comics ---------------------------

  Future<Map<String, dynamic>> directory(String bookId, {String tab = '小说'}) =>
      reader.directory(bookId, tab: tab);

  Future<List<List<Chapter>>> directoryChapters(
    String bookId, {
    String tab = '小说',
  }) => reader.directoryChapters(bookId, tab: tab);

  Future<BookCommentPage> bookComments(
    String bookId, {
    int count = 10,
    int offset = 0,
  }) => reader.bookComments(bookId, count: count, offset: offset);

  Future<ChapterIdeas> chapterIdeas(
    String itemId, {
    String? itemVersion,
    int commentSource = 3,
  }) => reader.chapterIdeas(
    itemId,
    itemVersion: itemVersion,
    commentSource: commentSource,
  );

  Future<BookCommentPage> paragraphComments(
    String bookId,
    String itemId, {
    required String itemVersion,
    required int paraIndex,
    int count = 20,
    String? cursor,
  }) => reader.paragraphComments(
    bookId,
    itemId,
    itemVersion: itemVersion,
    paraIndex: paraIndex,
    count: count,
    cursor: cursor,
  );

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
  }) => reader.commentReplies(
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

  Future<CommentReplyPage> paragraphCommentReplies(
    String bookId,
    String chapterId,
    BookComment comment, {
    int? paraIndex,
    String? itemVersion,
  }) => reader.paragraphCommentReplies(
    bookId,
    chapterId,
    comment,
    paraIndex: paraIndex,
    itemVersion: itemVersion,
  );

  Future<ChapterSummary> chapterSummaries(
    String bookId,
    List<String> itemIds,
  ) => reader.chapterSummaries(bookId, itemIds);

  Future<BookCommentPage> commentsByIds(
    String bookId,
    String itemId,
    List<String> commentIds,
  ) => reader.commentsByIds(bookId, itemId, commentIds);

  Future<List<ComicImage>> comicImages(String itemId, {String? bookId}) =>
      reader.comicImages(itemId, bookId: bookId);

  Future<String> contentText(
    String itemId, {
    String tab = '小说',
    Duration? timeout,
  }) => reader.contentText(itemId, tab: tab, timeout: timeout);

  Future<ChapterContent> chapterContent(String itemId) =>
      reader.chapterContent(itemId);
}
