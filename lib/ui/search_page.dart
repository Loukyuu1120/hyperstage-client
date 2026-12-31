import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../state/session.dart';
import 'widgets/common.dart';
import 'widgets/glass.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<BaseItem> _results = const [];
  bool _loading = false;
  String? _error;
  int _seq = 0;

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(v.trim()));
  }

  Future<void> _run(String term) async {
    final seq = ++_seq;
    if (term.isEmpty) {
      setState(() => _results = const []);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref.read(clientProvider)!.search(term);
      if (seq == _seq && mounted) setState(() => _results = r);
    } catch (e) {
      if (seq == _seq && mounted) setState(() => _error = '$e');
    } finally {
      if (seq == _seq && mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _q,
          autofocus: false,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: '搜片名、剧名、标签', border: InputBorder.none),
          onChanged: _onChanged,
          onSubmitted: (v) => _run(v.trim()),
        ),
      ),
      body: _loading && _results.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : _results.isEmpty
                  ? Center(child: Text(_q.text.isEmpty ? '输入关键词开始搜索' : '没找到相关内容'))
                  : GridView.builder(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, navInset(context)),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 140,
                        childAspectRatio: 0.52,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: _results.length,
                      itemBuilder: (_, i) => PosterCard(_results[i], width: double.infinity),
                    ),
    );
  }
}
