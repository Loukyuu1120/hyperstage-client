/// 放映台（Emby 协议）返回的条目。字段很多，按需取，原始 JSON 保留在 [raw]。
class BaseItem {
  BaseItem(this.raw);

  final Map<String, dynamic> raw;

  String get id => raw['Id'] as String? ?? '';
  String get name => raw['Name'] as String? ?? '';
  String get type => raw['Type'] as String? ?? '';
  String? get collectionType => raw['CollectionType'] as String?;
  String? get overview => raw['Overview'] as String?;
  int? get year => (raw['ProductionYear'] as num?)?.toInt();
  double? get communityRating => (raw['CommunityRating'] as num?)?.toDouble();
  String? get officialRating => raw['OfficialRating'] as String?;
  String? get seriesId => raw['SeriesId'] as String?;
  String? get seriesName => raw['SeriesName'] as String?;
  String? get seasonId => raw['SeasonId'] as String?;
  int? get indexNumber => (raw['IndexNumber'] as num?)?.toInt();
  int? get parentIndexNumber => (raw['ParentIndexNumber'] as num?)?.toInt();
  int? get runTimeTicks => (raw['RunTimeTicks'] as num?)?.toInt();
  bool get isFolder => raw['IsFolder'] == true;
  List<String> get genres => ((raw['Genres'] as List?) ?? const []).cast<String>();

  Map<String, dynamic> get imageTags =>
      (raw['ImageTags'] as Map?)?.cast<String, dynamic>() ?? const {};
  String? get primaryTag => imageTags['Primary'] as String?;
  List<String> get backdropTags =>
      ((raw['BackdropImageTags'] as List?) ?? const []).cast<String>();
  String? get parentBackdropItemId => raw['ParentBackdropItemId'] as String?;
  List<String> get parentBackdropTags =>
      ((raw['ParentBackdropImageTags'] as List?) ?? const []).cast<String>();
  String? get seriesPrimaryTag => raw['SeriesPrimaryImageTag'] as String?;

  Map<String, dynamic> get userData =>
      (raw['UserData'] as Map?)?.cast<String, dynamic>() ?? const {};
  bool get played => userData['Played'] == true;
  bool get favorite => userData['IsFavorite'] == true;
  int get positionTicks => (userData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
  double? get playedPercentage => (userData['PlayedPercentage'] as num?)?.toDouble();
  int? get unplayedCount => (userData['UnplayedItemCount'] as num?)?.toInt();

  bool get isPlayable =>
      const {'Movie', 'Episode', 'Video', 'MusicVideo'}.contains(type);

  String get displayName => type == 'Episode' ? seriesName ?? name : name;
  String get caption => type == 'Episode'
      ? [subtitle.split(' · ').last, if (seriesName != null) name].where((s) => s.isNotEmpty).join(' · ')
      : subtitle;

  double get progress {
    if (played) return 0;
    final duration = runTimeTicks ?? 0;
    final pct = playedPercentage;
    return (pct != null ? pct / 100 : duration > 0 ? positionTicks / duration : 0.0).clamp(0.0, 1.0);
  }

  /// 卡片上第二行的说明：剧集显示 S1E2，电影显示年份。
  String get subtitle {
    if (type == 'Episode') {
      final s = parentIndexNumber, e = indexNumber;
      final code = [if (s != null) 'S$s', if (e != null) 'E$e'].join();
      return [seriesName, code].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
    }
    return year?.toString() ?? '';
  }

  static List<BaseItem> listOf(dynamic json) {
    final list = json is Map ? json['Items'] : json;
    if (list is! List) return const [];
    return list.whereType<Map>().map((m) => BaseItem(m.cast<String, dynamic>())).toList();
  }
}

typedef CategoryEntry = ({String id, String name, int count});
typedef ItemPage = ({List<BaseItem> items, int total});

/// 首页一次拿全：/HyperStage/Home
class HomeData {
  HomeData({required this.views, required this.resume, required this.nextUp, required this.latest});

  final List<BaseItem> views;
  final List<BaseItem> resume;
  final List<BaseItem> nextUp;
  final List<({String libraryId, String name, List<BaseItem> items})> latest;

  factory HomeData.fromJson(Map<String, dynamic> j) => HomeData(
        views: BaseItem.listOf(j['Views']),
        resume: BaseItem.listOf(j['Resume']),
        nextUp: BaseItem.listOf(j['NextUp']),
        latest: ((j['Latest'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => (
                  libraryId: m['LibraryId'] as String? ?? '',
                  name: m['Name'] as String? ?? '',
                  items: BaseItem.listOf(m['Items']),
                ))
            .where((r) => r.items.isNotEmpty)
            .toList(),
      );
}

/// 一排推荐：/HyperStage/Recommend
class RecommendRow {
  RecommendRow(this.kind, this.name, this.items);
  final String kind;
  final String name;
  final List<BaseItem> items;
}

/// 播放前从 PlaybackInfo 取到的片源。
class MediaSource {
  MediaSource(this.raw);
  final Map<String, dynamic> raw;

  String get id => raw['Id'] as String? ?? '';
  String get name => raw['Name'] as String? ?? '';
  String? get container => raw['Container'] as String?;
  bool get isIso => container?.toLowerCase() == 'iso' ||
      raw['VideoType']?.toString().toLowerCase() == 'iso' ||
      RegExp(r'\.iso(?:[?#]|$)', caseSensitive: false).hasMatch(raw['Path']?.toString() ?? '');
  String? get directStreamUrl => raw['DirectStreamUrl'] as String?;
  String? get transcodingUrl => raw['TranscodingUrl'] as String?;
  List<Map<String, dynamic>> get streams =>
      ((raw['MediaStreams'] as List?) ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get externalSubtitles => streams
      .where((s) => s['Type'] == 'Subtitle' && s['DeliveryMethod'] == 'External' && s['DeliveryUrl'] != null)
      .toList();
}

/// 一台已登录的服务器。
class ServerSession {
  ServerSession({
    required this.baseUrl,
    required this.serverId,
    required this.serverName,
    required this.userId,
    required this.userName,
    required this.token,
    required this.isAdmin,
  });

  final String baseUrl;
  final String serverId;
  final String serverName;
  final String userId;
  final String userName;
  final String token;
  final bool isAdmin;

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'serverId': serverId,
        'serverName': serverName,
        'userId': userId,
        'userName': userName,
        'token': token,
        'isAdmin': isAdmin,
      };

  factory ServerSession.fromJson(Map<String, dynamic> j) => ServerSession(
        baseUrl: j['baseUrl'] as String,
        serverId: j['serverId'] as String? ?? '',
        serverName: j['serverName'] as String? ?? '',
        userId: j['userId'] as String,
        userName: j['userName'] as String? ?? '',
        token: j['token'] as String,
        isAdmin: j['isAdmin'] == true,
      );
}

const int ticksPerSecond = 10000000;

/// 放映台给的片段：片头、片尾、前情回顾（来自章节标记或 IntroDB）。
class MediaSegment {
  const MediaSegment(this.type, this.start, this.end);
  final String type;
  final Duration start;
  final Duration end;

  String get label => switch (type) {
        'Intro' => '跳过片头',
        'Outro' => '跳过片尾',
        'Recap' => '跳过回顾',
        _ => '跳过',
      };

  bool contains(Duration p) => p >= start && p < end - const Duration(seconds: 1);

  static List<MediaSegment> listOf(dynamic json) {
    final items = json is Map ? json['Items'] : null;
    if (items is! List) return const [];
    return [
      for (final m in items.whereType<Map>())
        if ((m['EndTicks'] as num? ?? 0) > (m['StartTicks'] as num? ?? 0))
          MediaSegment(
            m['Type'] as String? ?? '',
            Duration(microseconds: (m['StartTicks'] as num).toInt() ~/ 10),
            Duration(microseconds: (m['EndTicks'] as num).toInt() ~/ 10),
          ),
    ];
  }
}
