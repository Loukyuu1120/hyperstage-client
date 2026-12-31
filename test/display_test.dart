import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/client.dart';
import 'package:hyperstage/api/models.dart';
import 'package:hyperstage/main.dart';
import 'package:hyperstage/state/online.dart';
import 'package:hyperstage/state/session.dart';
import 'package:hyperstage/ui/widgets/glass.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DisplayStage extends HyperStageClient {
  DisplayStage() : super(baseUrl: 'https://test.example', deviceId: 'd', deviceName: 'device', userId: 'u');
  final show = BaseItem({
    'Name': '山海之间',
    'Id': 's',
    'Type': 'Series',
    'ProductionYear': 2026,
    'CommunityRating': 8.7,
    'Genres': ['纪录片', '自然'],
    'UserData': {'UnplayedItemCount': 8},
    'Overview': '在群山与海岸之间，记录四季的变化。',
    'People': [
      {'Name': '林青', 'Role': '旁白'},
    ],
    'Studios': [
      {'Name': '影像工作室'},
    ],
  });
  late final eps = List.generate(
    12,
    (i) => BaseItem({
      'Id': 'e$i',
      'Type': 'Episode',
      'IndexNumber': i + 1,
      'Name': '第${i + 1}集',
      'SeriesName': '山海之间',
      'SeriesId': 's',
      'ParentIndexNumber': 1,
      'RunTimeTicks': 12000000000,
      'UserData': {'Played': i < 4, if (i == 4) 'PlaybackPositionTicks': 4000000000},
      'MediaStreams': [
        {'Type': 'Video', 'Codec': 'hevc', 'Width': 1920, 'Height': 1080},
      ],
    }),
  );
  late final viewsList = List.generate(
    5,
    (i) => BaseItem({
      'Name': ['电影', '纪录片', '动画', '综艺', '剧集'][i],
      'Id': 'v$i',
      'Type': 'CollectionFolder',
    }),
  );
  String? lastTag;
  final terms = <String>[];

  @override
  Future<HomeData> home() async => HomeData(
    views: viewsList,
    resume: [eps[4], eps[6]],
    nextUp: [eps[5]],
    latest: [
      (libraryId: 'v1', name: '纪录片', items: [show]),
    ],
  );
  @override
  Future<List<RecommendRow>> recommend({String? parentId}) async => [];
  @override
  Future<Map<String, dynamic>> getJson(String path, [Map<String, dynamic>? query]) async => switch (path) {
    '/HyperStage/Categories' => {
      'Genres': [
        for (final name in ['剧情', '纪录片', '喜剧', '动画', '科幻', '动作', '历史', '家庭', '音乐', '悬疑', '短片', '冒险'])
          {'Name': name, 'Id': name, 'Count': 126},
      ],
      'Tags': [
        {'Id': 't', 'Name': '海岸', 'Count': 8},
      ],
    },
    '/HyperStage/History' => {
      'Items': [
        {'Item': eps[4].raw},
      ],
      'TotalRecordCount': 1,
    },
    _ => {},
  };
  @override
  Future<ItemPage> items({
    String? parentId,
    String? includeTypes,
    bool recursive = true,
    int start = 0,
    int limit = 60,
    String sortBy = '',
    String sortOrder = '',
    String? filters,
    String? searchTerm,
    String? genreId,
    String? tagId,
  }) async {
    lastTag = tagId;
    if (searchTerm != null) terms.add(searchTerm);
    if (filters == 'IsFavorite') return (items: <BaseItem>[], total: 0);
    return (items: List.filled(searchTerm == null ? 12 : 1, show), total: searchTerm == null ? 12 : 1);
  }

  @override
  Future<bool> hideNsfw() async => false;
  @override
  Future<BaseItem> item(String id) async => id == 's' ? show : eps.firstWhere((i) => i.id == id);
  @override
  Future<List<BaseItem>> seasons(String seriesId) async => [
    BaseItem({'Id': 'season', 'Name': '第 1 季'}),
  ];
  @override
  Future<List<BaseItem>> episodes(String seriesId, {String? seasonId}) async => eps;
  @override
  Future<List<BaseItem>> similar(String id) async => [show];
  @override
  Future<List<({String source, String score})>> ratings(String id) async => [
    (source: 'imdb', score: '8.4'),
    (source: 'tmdb', score: '8.7'),
    (source: 'tomato', score: '95%'),
  ];

  @override
  Future<List<BaseItem>> latestWithEpisodes(String library) async => [show];
}

Future<Widget> displayApp(DisplayStage stage) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final session = ServerSession(
    baseUrl: stage.baseUrl,
    serverId: 's',
    serverName: '客厅',
    userId: 'u',
    userName: '星野',
    token: 'token',
    isAdmin: true,
  );
  return ProviderScope(
    overrides: [
      clientProvider.overrideWithValue(stage),
      sessionProvider.overrideWith(() => SessionNotifier(session)),
      preferencesProvider.overrideWithValue(prefs),
    ],
    child: const HyperStageApp(),
  );
}

void main() {
  Future<DisplayStage> start(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final stage = DisplayStage();
    await tester.pumpWidget(await displayApp(stage));
    await tester.pumpAndSettle();
    return stage;
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target.first);
    await tester.pumpAndSettle();
  }

  testWidgets('小屏首页、分类筛选、收藏和观看历史能够切换', (tester) async {
    final stage = await start(tester, const Size(320, 640));
    expect(find.text('详细信息'), findsOneWidget);
    await tap(tester, find.text('分类'));
    await tap(tester, find.text('标签  1'));
    await tap(tester, find.text('海岸'));
    expect(stage.lastTag, 't');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('收藏'));
    expect(find.textContaining('还没有收藏'), findsOneWidget);
    await tap(tester, find.text('我的'));
    await tap(tester, find.text('观看历史'));
    expect(find.text('山海之间'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('浮动搜索栏支持提交、清空和收起键盘', (tester) async {
    final stage = await start(tester, const Size(393, 852));
    await tap(tester, find.byTooltip('搜索'));
    expect(find.byType(GlassNavBar), findsNothing);
    expect(find.text('推荐观看'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '海');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(stage.terms, ['海']);
    await tap(tester, find.byTooltip('清空'));
    expect(find.text('推荐观看'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(TextField)).dy, lessThan(542));
    await tap(tester, find.byTooltip('收起键盘'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('剧集详情选集编号与横向卡片同步', (tester) async {
    await start(tester, const Size(390, 844));
    await tap(tester, find.byTooltip('搜索'));
    await tap(tester, find.text('山海之间'));
    expect(find.text('第 1 季'), findsOneWidget);
    expect(find.text('IMDb'), findsOneWidget);
    expect(find.text('95%'), findsOneWidget);
    expect(find.text('SDR'), findsWidgets);
    expect(find.text('HEVC'), findsWidgets);
    await tap(tester, find.text('7'));
    final page = tester.widget<PageView>(find.byType(PageView));
    expect(page.controller!.page, 7 - 1);
    await tester.drag(find.byType(ListView).first, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(find.text('演职人员'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏大字号下切换浅色主题和分类', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, const Size(320, 640));
    await tap(tester, find.text('我的'));
    await Scrollable.ensureVisible(tester.element(find.text('外观')), alignment: 0.5);
    await tester.pumpAndSettle();
    await tap(tester, find.text('深色'));
    await tester.tap(find.text('浅色').last);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.text('外观'))).brightness, Brightness.light);
    await tap(tester, find.text('分类'));
    await tap(tester, find.text('标签  1'));
    expect(find.text('海岸'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
