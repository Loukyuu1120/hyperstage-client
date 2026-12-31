import 'package:material_ui/material_ui.dart';

import '../../api/danmu.dart';

Future<DanmuConfig?> editDanmu(BuildContext context) async {
  final initial = await DanmuConfig.read();
  if (!context.mounted) return null;
  var url = initial.url;
  var auto = initial.auto;
  var service = initial.service;
  var hidden = true;
  String? error;
  final config = await showDialog<DanmuConfig>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        scrollable: true,
        title: const Text('弹幕 API'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<DanmuService>(
              initialValue: service,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '服务类型'),
              items: [for (final item in DanmuService.values) DropdownMenuItem(value: item, child: Text(item.label))],
              onChanged: (v) => update(() {
                service = v!;
                error = null;
              }),
            ),
            TextFormField(
              obscureText: hidden,
              initialValue: url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: '服务地址',
                suffixIcon: IconButton(
                  tooltip: hidden ? '显示地址' : '隐藏地址',
                  icon: Icon(hidden ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => update(() => hidden = !hidden),
                ),
                hintText: service.example,
                errorText: error,
                helperMaxLines: 3,
                helperText: '示例 ${service.example}\n清空地址后保存可停用',
              ),
              onChanged: (v) => url = v.trim(),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('自动搜索并加载'),
              subtitle: const Text('播放时向该服务发送片名和季集编号。地址保存在本机，所有账号共用。'),
              value: auto,
              onChanged: (v) => update(() => auto = v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              if (url.isNotEmpty && !DanmuConfig.valid(url)) {
                update(() => error = '请输入有效的 HTTP 或 HTTPS 地址');
                return;
              }
              Navigator.pop(c, DanmuConfig(url, url.isNotEmpty && auto, service));
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
  await config?.save();
  return config;
}

Future<String?> searchTitle(BuildContext context, String initial) {
  var value = initial;
  return showDialog<String>(
    context: context,
    builder: (c) {
      void submit() {
        if (value.trim().isNotEmpty) Navigator.pop(c, value.trim());
      }

      return AlertDialog(
        scrollable: true,
        title: const Text('搜索弹幕'),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          decoration: const InputDecoration(labelText: '影片或剧集名称'),
          textInputAction: TextInputAction.search,
          onChanged: (v) => value = v,
          onFieldSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: submit, child: const Text('搜索')),
        ],
      );
    },
  );
}
