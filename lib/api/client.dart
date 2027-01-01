import 'package:dio/dio.dart';

import 'models.dart';
import 'media_marks.dart';

const appName = 'HyperStage';
const appVersion = '0.1.0';

/// 115 的直链会绑定取链时的 User-Agent，所以接口请求和播放器必须用同一个。
const userAgent = 'HyperStageMobile/$appVersion';

class ApiError implements Exception {
  ApiError(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// 放映台客户端：Emby 协议加 /HyperStage 扩展接口。
class HyperStageClient {
  HyperStageClient({
    required String baseUrl,
    required this.deviceId,
    required this.deviceName,
    this.token,
    this.userId,
  })  : baseUrl = normalizeBaseUrl(baseUrl),
        _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
          headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
        )) {
    _dio.options.baseUrl = this.baseUrl;
    _dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      o.headers['Authorization'] = authorizationHeader;
      if (token != null) o.headers['X-Emby-Token'] = token;
      h.next(o);
    }));
  }

  final String baseUrl;
  final String deviceId;
  final String deviceName;
  String? token;
  String? userId;
  final Dio _dio;

  /// 用户填的地址：补 http://、去掉末尾的斜杠和 /web 之类的页面路径。
  static String normalizeBaseUrl(String input) {
    var s = input.trim();
    if (!s.contains('://')) s = 'http://$s';
    final u = Uri.parse(s);
    var path = u.path.replaceAll(RegExp(r'/+$'), '');
    if (path.endsWith('/web')) path = path.substring(0, path.length - 4);
    // 只填了主机名时用放映台的默认端口
    final port = u.hasPort ? u.port : (u.scheme == 'https' ? 443 : 8098);
    return Uri(scheme: u.scheme, host: u.host, port: port, path: path).toString();
  }

  String get authorizationHeader {
    final parts = [
      'Client="$appName"',
      'Device="${_quote(deviceName)}"',
      'DeviceId="$deviceId"',
      'Version="$appVersion"',
      if (token != null) 'Token="$token"',
    ];
    return 'MediaBrowser ${parts.join(', ')}';
  }

  static String _quote(String s) => s.replaceAll('"', "'");

  /// 图片和播放器请求要带的头。
  Map<String, String> get mediaHeaders => {
        'User-Agent': userAgent,
        'X-Emby-Token': ?token,
      };

  Future<dynamic> _get(String path, [Map<String, dynamic>? query]) async {
    try {
      final r = await _dio.get(path, queryParameters: query);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<dynamic> _post(String path, {Object? data, Map<String, dynamic>? query}) async {
    try {
      final r = await _dio.post(path, data: data, queryParameters: query);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<dynamic> _delete(String path) async {
    try {
      final r = await _dio.delete(path);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// 给扩展用：GET 返回 JSON 对象。
  Future<Map<String, dynamic>> getJson(String path, [Map<String, dynamic>? query]) async =>
      ((await _get(path, query)) as Map?)?.cast<String, dynamic>() ?? const {};

  /// 给扩展用：POST，返回 JSON 对象（没有内容时是空的）。
  Future<Map<String, dynamic>> postJson(String path, {Object? data, Map<String, dynamic>? query}) async {
    final r = await _post(path, data: data, query: query);
    return r is Map ? r.cast<String, dynamic>() : const {};
  }

  ApiError _wrap(DioException e) {
    final status = e.response?.statusCode;
    final body = e.response?.data;
    String? msg;
    if (body is String && body.trim().isNotEmpty && body.length < 300) msg = body.trim();
    if (body is Map) msg = (body['Message'] ?? body['message'] ?? body['error'])?.toString();
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
        return ApiError('连接服务器超时，检查地址和网络');
      case DioExceptionType.connectionError:
        return ApiError('连不上服务器，检查地址、端口和放映台是否开启');
      default:
        break;
    }
    if (status == 401) return ApiError(msg ?? '登录已失效，请重新登录', status: 401);
    return ApiError(msg ?? '请求失败（${status ?? e.type.name}）', status: status);
  }

  // ---- 连接与登录 ----

  Future<Map<String, dynamic>> publicInfo() async =>
      ((await _get('/System/Info/Public')) as Map).cast<String, dynamic>();

  Future<List<Map<String, dynamic>>> publicUsers() async {
    final data = await _get('/Users/Public');
    if (data is! List) return const [];
    return data.whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }

  Future<ServerSession> login(String username, String password) async {
    final info = await publicInfo();
    final data = (await _post('/Users/AuthenticateByName',
            data: {'Username': username, 'Pw': password})) as Map;
    final user = (data['User'] as Map).cast<String, dynamic>();
    token = data['AccessToken'] as String;
    userId = user['Id'] as String;
    final policy = (user['Policy'] as Map?) ?? const {};
    return ServerSession(
      baseUrl: baseUrl,
      serverId: (data['ServerId'] ?? info['Id'] ?? '') as String,
      serverName: (info['ServerName'] ?? '放映台') as String,
      userId: userId!,
      userName: (user['Name'] ?? username) as String,
      token: token!,
      isAdmin: policy['IsAdministrator'] == true,
    );
  }

  Future<void> logout() async {
    try {
      await _post('/Sessions/Logout');
    } catch (_) {}
  }

  // ---- 浏览 ----

  static const _fields =
      'Overview,Genres,ProductionYear,CommunityRating,OfficialRating,PrimaryImageAspectRatio,UserData,RunTimeTicks';

  Future<HomeData> home() async =>
      HomeData.fromJson(((await _get('/HyperStage/Home', {'LatestLimit': 16})) as Map).cast());

  Future<List<RecommendRow>> recommend({String? parentId}) async {
    final data = (await _get('/HyperStage/Recommend', {
      'Limit': 18,
      'ParentId': ?parentId,
    })) as Map;
    return ((data['Rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((r) => RecommendRow(r['Kind'] as String? ?? '', r['Name'] as String? ?? '', BaseItem.listOf(r['Items'])))
        .where((r) => r.items.isNotEmpty)
        .toList();
  }

  Future<List<BaseItem>> views() async => BaseItem.listOf(await _get('/Users/$userId/Views'));

  Future<({List<CategoryEntry> genres, List<CategoryEntry> tags})> categories() async {
    final data = await getJson('/HyperStage/Categories');
    List<CategoryEntry> entries(String key) => ((data[key] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => (id: m['Id']?.toString() ?? '', name: m['Name'] as String? ?? '',
            count: (m['Count'] as num?)?.toInt() ?? 0))
        .where((e) => e.id.isNotEmpty && e.name.isNotEmpty).toList();
    return (genres: entries('Genres'), tags: entries('Tags'));
  }

  Future<ItemPage> history({int start = 0, int limit = 60}) async {
    final data = await getJson('/HyperStage/History', {'StartIndex': start, 'Limit': limit});
    final rows = ((data['Items'] as List?) ?? const []).whereType<Map>();
    final items = BaseItem.listOf(rows.map((row) => row['Item']).toList());
    return (items: items, total: (data['TotalRecordCount'] as num?)?.toInt() ?? items.length);
  }

  Future<ItemPage> favorites({int start = 0}) => items(
      filters: 'IsFavorite', includeTypes: 'Movie,Series,Episode,Season,BoxSet,Video,MusicVideo', start: start);

  Future<ItemPage> items({
    String? parentId,
    String? includeTypes,
    bool recursive = true,
    int start = 0,
    int limit = 60,
    String sortBy = 'DateCreated,SortName',
    String sortOrder = 'Descending',
    String? filters,
    String? searchTerm,
    String? studioId,
    ({String id, String name})? person,
    String? genreId,
    String? tagId,
  }) async {
    final data = (await _get('/Users/$userId/Items', {
      'ParentId': ?parentId,
      'IncludeItemTypes': ?includeTypes,
      'Recursive': recursive,
      'StartIndex': start,
      'Limit': limit,
      'SortBy': sortBy,
      'SortOrder': sortOrder,
      'Filters': ?filters,
      'SearchTerm': ?searchTerm,
      'StudioIds': ?studioId,
      if (person != null && person.id.isNotEmpty) 'PersonIds': person.id,
      if (person != null && person.id.isEmpty) 'Person': person.name,
      'GenreIds': ?genreId,
      'TagIds': ?tagId,
      'Fields': _fields,
      'EnableImageTypes': 'Primary,Backdrop,Thumb',
    })) as Map;
    return (items: BaseItem.listOf(data), total: (data['TotalRecordCount'] as num?)?.toInt() ?? 0);
  }

  Future<BaseItem> item(String id) async =>
      BaseItem(((await _get('/Users/$userId/Items/$id')) as Map).cast());

  Future<List<BaseItem>> seasons(String seriesId) async => BaseItem.listOf(
      await _get('/Shows/$seriesId/Seasons', {'UserId': userId, 'Fields': _fields}));

  Future<List<BaseItem>> episodes(String seriesId, {String? seasonId}) async =>
      BaseItem.listOf(await _get('/Shows/$seriesId/Episodes', {
        'UserId': userId,
        'SeasonId': ?seasonId,
        'Fields': '$_fields,MediaSources,MediaStreams',
      }));

  /// 片头片尾这些片段，没有时是空的（老版本服务器没有这个接口也当没有）。
  Future<List<MediaSegment>> mediaSegments(String id) async {
    try {
      return MediaSegment.listOf(await getJson('/MediaSegments/$id'));
    } catch (_) {
      return const [];
    }
  }

  Future<List<BaseItem>> similar(String id) async =>
      BaseItem.listOf(await _get('/Items/$id/Similar', {'UserId': userId, 'Limit': 12, 'Fields': _fields}));

  Future<List<BaseItem>> search(String term) async =>
      (await items(searchTerm: term, includeTypes: 'Movie,Series,Episode', limit: 50, sortBy: 'SortName', sortOrder: 'Ascending'))
          .items;

  /// 各家评分：/HyperStage/About/{id}
  Future<List<Rating>> ratings(String id) async =>
      parseRatings(await _get('/HyperStage/About/${Uri.encodeComponent(id)}'));

  Future<List<BaseItem>> latestWithEpisodes(String library) async =>
      BaseItem.listOf(await _get('/Users/$userId/Items/Latest', {
        'ParentId': library, 'Limit': 16, 'GroupItems': true, 'Fields': '$_fields,LatestEpisode,Status',
      }));
  // ---- 已看、收藏 ----

  Future<void> setPlayed(String id, bool played) =>
      played ? _post('/Users/$userId/PlayedItems/$id') : _delete('/Users/$userId/PlayedItems/$id');

  Future<void> setFavorite(String id, bool fav) =>
      fav ? _post('/Users/$userId/FavoriteItems/$id') : _delete('/Users/$userId/FavoriteItems/$id');

  // ---- 我的 ----

  Future<bool> hideNsfw() async => ((await _get('/HyperStage/Nsfw')) as Map)['Hide'] == true;
  Future<void> setHideNsfw(bool hide) => _post('/HyperStage/Nsfw', data: {'Hide': hide});

  // ---- 播放 ----

  Future<({String playSessionId, List<MediaSource> sources})> playbackInfo(String id) async {
    final data = (await _post('/Items/$id/PlaybackInfo', query: {'UserId': userId}, data: {
      'DeviceProfile': {
        // 播放器用 libmpv，原文件基本都能放，只要直连
        'MaxStreamingBitrate': 400000000,
        'DirectPlayProfiles': [
          {'Type': 'Video'}
        ],
      },
    })) as Map;
    return (
      playSessionId: data['PlaySessionId'] as String? ?? '',
      sources: ((data['MediaSources'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => MediaSource(m.cast<String, dynamic>()))
          .toList(),
    );
  }

  Future<Map<String,dynamic>> isoInfo(String itemId, String sourceId, {bool keepHevc=true}) async {
    try {
      final response = await _dio.get('/HyperStage/Iso/$itemId/Info',
        queryParameters: {'MediaSourceId':sourceId,'Hevc':keepHevc?1:0},
        options:Options(receiveTimeout:const Duration(seconds:85)));
      final info = (response.data as Map).cast<String,dynamic>();
      if(info['Ffmpeg']!=true) throw ApiError(info['Message']?.toString() ?? '放映台没有可用的 ffmpeg');
      return info;
    } on DioException catch(e){
      if(e.response?.statusCode==404) throw ApiError('放映台没有提供原盘播放接口，请检查服务端版本和片源');
      throw _wrap(e);
    }
  }

  String isoUrl(String itemId,String sourceId,String session, Duration start,{int? audioId,int? subtitleId,bool keepHevc=true}) =>
    Uri.parse('$baseUrl/HyperStage/Iso/$itemId/stream.mp4').replace(queryParameters:{
      'MediaSourceId':sourceId,'Start':(start.inMilliseconds/1000).toStringAsFixed(3),
      'Hevc':keepHevc?'1':'0','PlaySessionId':session,'DeviceId':deviceId,'api_key':?token,
      if(audioId!=null)'AudioId':'$audioId',
      if(subtitleId!=null)'SubId':'$subtitleId',
    }).toString();

  /// 直链地址：服务器会 302 到网盘直链，或者在需要时自己中转。
  String streamUrl(String itemId, MediaSource src, String playSessionId) {
    final t = src.transcodingUrl;
    if (!src.isIso && t != null && t.isNotEmpty) return absolute(t);
    return Uri.parse('$baseUrl/Videos/$itemId/stream').replace(queryParameters: {
      'Static': 'true',
      'MediaSourceId': src.id,
      'PlaySessionId': playSessionId,
      'DeviceId': deviceId,
      'api_key': ?token,
    }).toString();
  }

  String absolute(String pathOrUrl) {
    if (pathOrUrl.startsWith('http')) return pathOrUrl;
    final sep = pathOrUrl.startsWith('/') ? '' : '/';
    var url = '$baseUrl$sep$pathOrUrl';
    if (token != null && !url.contains('api_key=')) {
      url += '${url.contains('?') ? '&' : '?'}api_key=$token';
    }
    return url;
  }

  Future<void> reportStart(Map<String, dynamic> body) => _post('/Sessions/Playing', data: body);
  Future<void> reportProgress(Map<String, dynamic> body) => _post('/Sessions/Playing/Progress', data: body);
  Future<void> reportStopped(Map<String, dynamic> body) => _post('/Sessions/Playing/Stopped', data: body);

  // ---- 图片 ----

  String imageUrl(String itemId, {String type = 'Primary', String? tag, int maxWidth = 400, int index = 0}) {
    final path = type == 'Backdrop' ? '/Items/$itemId/Images/Backdrop/$index' : '/Items/$itemId/Images/$type';
    return Uri.parse('$baseUrl$path').replace(queryParameters: {
      'maxWidth': '$maxWidth',
      'quality': '90',
      'tag': ?tag,
    }).toString();
  }

  /// 卡片用的海报：单集没有自己的图时用剧的海报。
  String? posterFor(BaseItem it, {int maxWidth = 400}) {
    if (it.primaryTag != null) return imageUrl(it.id, tag: it.primaryTag, maxWidth: maxWidth);
    if (it.seriesId != null && it.seriesPrimaryTag != null) {
      return imageUrl(it.seriesId!, tag: it.seriesPrimaryTag, maxWidth: maxWidth);
    }
    return null;
  }

  String? backdropFor(BaseItem it, {int maxWidth = 1280}) {
    if (it.backdropTags.isNotEmpty) {
      return imageUrl(it.id, type: 'Backdrop', tag: it.backdropTags.first, maxWidth: maxWidth);
    }
    final pid = it.parentBackdropItemId;
    if (pid != null && it.parentBackdropTags.isNotEmpty) {
      return imageUrl(pid, type: 'Backdrop', tag: it.parentBackdropTags.first, maxWidth: maxWidth);
    }
    return null;
  }
}
