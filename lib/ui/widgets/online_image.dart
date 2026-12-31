import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/online.dart';
import '../../api/sites/site.dart';
import '../../state/online.dart';
import 'common.dart';

/// 使用单独的图片缓存和网络客户端。只有回退地址才交给带令牌的 NetImage。
class OnlineImage extends ConsumerWidget {
  const OnlineImage(this.source, this.url, {super.key, this.fit = BoxFit.cover, this.fallbackTitle});
  final String source;
  final String? url;
  final BoxFit fit;
  final String? fallbackTitle;

  static final _caches = <Site, CacheManager>{};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browser = ref.watch(onlineBrowserProvider);
    final raw = url;
    final relay = NetImage(
      raw == null ? null : browser.stage.onlineImage(source, raw),
      fit: fit,
      fallbackTitle: fallbackTitle,
    );
    if (raw == null) return relay;
    // 长章节可能读几分钟，继续下滑时合并刷新清单的请求。
    if (sites.containsKey(source) && browser.needsRefresh) {
      return FutureBuilder(
        future: browser.sources(),
        builder: (_, snapshot) {
          if (snapshot.hasError) return relay;
          if (!snapshot.hasData) return NetImage(null, fallbackTitle: fallbackTitle);
          return _image(browser.imageSite(source, raw), raw, relay);
        },
      );
    }
    final site = browser.imageSite(source, raw);
    return _image(site, raw, relay);
  }

  Widget _image(Site? site, String raw, Widget relay) {
    if (site == null) return relay;
    return CachedNetworkImage(
      key: ValueKey(raw),
      imageUrl: raw,
      cacheManager: _caches.putIfAbsent(
        site,
        () => CacheManager(
          Config('online-$source', fileService: HttpFileService(httpClient: SiteClient(site, images: true))),
        ),
      ),
      fit: fit,
      placeholder: (_, _) => NetImage(null, fallbackTitle: fallbackTitle),
      errorWidget: (_, _, _) => relay,
    );
  }
}
