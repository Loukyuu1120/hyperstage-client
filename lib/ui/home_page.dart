import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../state/session.dart';
import 'widgets/common.dart';
import 'widgets/glass.dart';

/// 首页：继续观看、下一集、推荐、各库最新。
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final rec = ref.watch(recommendProvider);
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(title: Text(session?.serverName ?? '放映台')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(homeProvider);
          ref.invalidate(recommendProvider);
          await ref.read(homeProvider.future);
        },
        child: AsyncBody(
          value: home,
          onRetry: () => ref.invalidate(homeProvider),
          builder: (h) => ListView(
            padding: EdgeInsets.only(bottom: navInset(context)),
            children: [
              ItemRow(title: '继续观看', items: h.resume),
              ItemRow(title: '下一集', items: h.nextUp),
              ...?rec.value?.map((r) => ItemRow(title: r.name, items: r.items)),
              for (final l in h.latest)
                ItemRow(
                  title: '最新 · ${l.name}',
                  items: l.items,
                  onMore: () => context.push('/library/${l.libraryId}?name=${Uri.encodeComponent(l.name)}'),
                ),
              if (h.resume.isEmpty && h.nextUp.isEmpty && h.latest.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: Text('媒体库还是空的，先在控制台里导入媒体库')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
