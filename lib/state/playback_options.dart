import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

enum PlayOrder {
  sequential('顺序播放'),
  once('单个播放'),
  repeat('单个循环'),
  loop('列表循环'),
  random('随机播放');

  const PlayOrder(this.label);
  final String label;

  int? next(int index, int count, {Random? rng}) {
    if (count <= 0 || index < 0 || index >= count) return null;
    switch (this) {
      case sequential:
        return index + 1 < count ? index + 1 : null;
      case once:
        return null;
      case repeat:
        return index;
      case loop:
        return (index + 1) % count;
      case random:
        return count == 1 ? 0 : (index + 1 + (rng ?? Random()).nextInt(count - 1)) % count;
    }
  }
}

class PlaybackOptions {
  PlaybackOptions(this.prefs, this.account);
  final SharedPreferences prefs;
  final String account;
  String scope = '';
  String key(String field) => 'playback.$account.$field';
  PlayOrder get order => PlayOrder.values.asNameMap()[prefs.getString(key('order'))] ?? PlayOrder.sequential;
  set order(PlayOrder value) => prefs.setString(key('order'), value.name);
  bool get software => prefs.getBool(key('software')) ?? false;
  set software(bool value) => prefs.setBool(key('software'), value);
  String get aspect => prefs.getString(key('aspect')) ?? 'original';
  set aspect(String value) => prefs.setString(key('aspect'), value);
  Duration mark(bool intro) => Duration(milliseconds: prefs.getInt(key('$scope.mark.$intro')) ?? 0);
  void setMark(bool intro, Duration value) => prefs.setInt(key('$scope.mark.$intro'), value.inMilliseconds);
  bool enabled(bool intro) => prefs.getBool(key('$scope.skip.$intro')) ?? false;
  void toggle(bool intro) => prefs.setBool(key('$scope.skip.$intro'), !enabled(intro));

  /// 所有剧集都用服务器标记的片段自动跳过片头片尾（没手动标记时）
  bool get autoSkipServer => prefs.getBool(key('autoSkipServer')) ?? false;
  set autoSkipServer(bool v) => prefs.setBool(key('autoSkipServer'), v);

  /// 夜间模式（动态压缩音量），所有片子通用
  bool get nightMode => prefs.getBool(key('nightMode')) ?? false;
  set nightMode(bool v) => prefs.setBool(key('nightMode'), v);

  /// 字幕大小（倍数）和往上抬多少像素，所有片子通用。
  double get subScale => prefs.getDouble(key('subScale')) ?? 1.0;
  set subScale(double v) => prefs.setDouble(key('subScale'), v);
  double get subLift => prefs.getDouble(key('subLift')) ?? 0;
  set subLift(double v) => prefs.setDouble(key('subLift'), v);

  /// 弹幕样式，每个账号一份
  double get danmuOpacity => prefs.getDouble(key('danmu.opacity')) ?? 1.0;
  set danmuOpacity(double v) => prefs.setDouble(key('danmu.opacity'), v);
  double get danmuScale => prefs.getDouble(key('danmu.scale')) ?? 1.0;
  set danmuScale(double v) => prefs.setDouble(key('danmu.scale'), v);
  double get danmuSpeed => prefs.getDouble(key('danmu.speed')) ?? 1.0;
  set danmuSpeed(double v) => prefs.setDouble(key('danmu.speed'), v);
  double get danmuArea => prefs.getDouble(key('danmu.area')) ?? .5;
  set danmuArea(double v) => prefs.setDouble(key('danmu.area'), v);
  List<String> get danmuBlock => prefs.getStringList(key('danmu.block')) ?? const [];
  set danmuBlock(List<String> v) => prefs.setStringList(key('danmu.block'), v);

  /// 上次在这部剧（scope）里手动选的版本名字（比如「4K」「1080p」）。
  String? get version => prefs.getString(key('$scope.version'));
  set version(String? v) => v == null ? prefs.remove(key('$scope.version')) : prefs.setString(key('$scope.version'), v);

  /// 上次在这部剧（scope）里选的音轨、字幕：「语言|标题」，字幕关掉记成 off。
  String? track(String kind) => prefs.getString(key('$scope.track.$kind'));
  void setTrack(String kind, String value) => prefs.setString(key('$scope.track.$kind'), value);

  Duration start(Duration resume, [Duration? length]) {
    final intro = mark(true);
    if (!enabled(true) || resume >= intro || (length != null && length > Duration.zero && intro >= length)) {
      return resume;
    }
    return intro;
  }

  bool atCredits(Duration position, Duration length) {
    final tail = mark(false);
    return enabled(false) && tail > Duration.zero && length > tail && position >= length - tail && position < length;
  }
}
