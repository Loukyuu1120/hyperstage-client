import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/client.dart';
import '../state/session.dart';
import 'widgets/accounts.dart';

/// 第一次打开：填服务器地址，选用户，输密码。登录过的账号列在上面，点一下就能回去。
class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({super.key});

  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _pw = TextEditingController();
  HyperStageClient? _client;
  String? _serverName;
  List<Map<String, dynamic>> _users = const [];
  bool _busy = false;
  String? _error;

  HyperStageClient _newClient(String url) => HyperStageClient(
        baseUrl: url,
        deviceId: ref.read(deviceIdProvider),
        deviceName: deviceName,
      );

  Future<void> _connect() async {
    if (_url.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var c = _newClient(_url.text);
      Map<String, dynamic> info;
      try {
        info = await c.publicInfo();
      } catch (_) {
        // 反代后面的放映台常挂在 /emby 下
        final alt = _newClient('${c.baseUrl}/emby');
        info = await alt.publicInfo();
        c = alt;
      }
      final users = await c.publicUsers().catchError((_) => <Map<String, dynamic>>[]);
      setState(() {
        _client = c;
        _serverName = (info['ServerName'] as String?) ?? '放映台';
        _users = users;
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    final c = _client;
    if (c == null || _user.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await c.login(_user.text.trim(), _pw.text);
      await ref.read(sessionProvider.notifier).signIn(s);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _pw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final connected = _client != null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Center(child: Image.asset('assets/logo.png', width: 96, height: 96)),
                const SizedBox(height: 12),
                Text('放映台', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(connected ? '已连上 $_serverName' : '连接你的放映台服务器',
                    style: text.bodyMedium, textAlign: TextAlign.center),
                if (!connected && ref.watch(savedSessionsProvider).isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('已保存的账号', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Card(margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias, child: const AccountList()),
                  const SizedBox(height: 8),
                  Text('或者添加新的', style: text.bodySmall, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 24),
                TextField(
                  controller: _url,
                  enabled: !connected && !_busy,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    hintText: '192.168.1.10:8098 或 https://stage.example.com',
                    
                  ),
                  onSubmitted: (_) => _connect(),
                ),
                if (connected) ...[
                  const SizedBox(height: 16),
                  if (_users.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final u in _users)
                          ChoiceChip(
                            label: Text(u['Name'] as String? ?? ''),
                            selected: _user.text == u['Name'],
                            onSelected: (_) => setState(() => _user.text = u['Name'] as String? ?? ''),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _user,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: '用户名'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pw,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: '密码'),
                    onSubmitted: (_) => _login(),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : (connected ? _login : _connect),
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(connected ? '登录' : '连接'),
                ),
                if (connected)
                  TextButton(
                    onPressed: _busy ? null : () => setState(() => _client = null),
                    child: const Text('换一台服务器'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
