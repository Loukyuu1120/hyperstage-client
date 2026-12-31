import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/online.dart';
import '../state/session.dart';
import 'online_detail_page.dart';
import 'widgets/common.dart';

/// 漫画：一话的图片从上往下排。图片经放映台中转。
class OnlineReaderPage extends ConsumerStatefulWidget {
  const OnlineReaderPage({super.key, required this.show, required this.index});
  final OnlineShow show;
  final int index;

  @override
  ConsumerState<OnlineReaderPage> createState() => _OnlineReaderPageState();
}

class _OnlineReaderPageState extends ConsumerState<OnlineReaderPage> {
  late int _index = widget.index;
  List<String>? _images;
  String? _error;
  int _seq = 0;
  final _scroll = ScrollController();

  OnlineShow get show => widget.show;

  @override
  void initState() {
    super.initState();
    _load(_index);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load(int i) async {
    final seq = ++_seq;
    setState(() {
      _index = i;
      _images = null;
      _error = null;
    });
    final c = ref.read(clientProvider)!;
    final s = ref.read(sessionProvider)!;
    try {
      final imgs = await c.onlinePages(show.source.id, show.episodes[i].id);
      if (seq != _seq || !mounted) return;
      setState(() => _images = imgs);
      if (_scroll.hasClients) _scroll.jumpTo(0);
      final ep = show.episodes[i];
      await OnlineHistory.remember(s.serverId, s.userId,
          OnlineHistory(show.source.id, show.id, show.detail.title, show.detail.cover, ep.id, ep.name, 0));
    } catch (e) {
      if (seq == _seq && mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(clientProvider)!;
    final multi = show.episodes.length > 1;
    final hasNext = _index + 1 < show.episodes.length;
    return Scaffold(
      appBar: AppBar(title: Text(multi ? show.episodes[_index].name : show.detail.title)),
      body: _error != null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!),
                const SizedBox(height: 12),
                FilledButton.tonal(onPressed: () => _load(_index), child: const Text('重试')),
              ]),
            )
          : _images == null
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  controller: _scroll,
                  itemCount: _images!.length + 1,
                  itemBuilder: (_, i) {
                    if (i == _images!.length) {
                      return Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: !multi
                              ? const Text('看完了')
                              : hasNext
                                  ? FilledButton(onPressed: () => _load(_index + 1), child: const Text('下一话'))
                                  : const Text('已经是最后一话了'),
                        ),
                      );
                    }
                    return NetImage(c.onlineImage(show.source.id, _images![i]), fit: BoxFit.fitWidth);
                  },
                ),
    );
  }
}
