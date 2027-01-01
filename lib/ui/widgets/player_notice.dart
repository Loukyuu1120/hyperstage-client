import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

class PlayerNotice extends ValueNotifier<String?> {
  PlayerNotice() : super(null);
  Timer? _timer;

  void show(String text) {
    _timer?.cancel();
    value = text;
    _timer = Timer(Duration(milliseconds: text.length > 18 ? 3000 : 2000), hide);
  }

  void hide() {
    _timer?.cancel();
    value = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class PlayerNoticeView extends StatelessWidget {
  const PlayerNoticeView(this.notice, {super.key});
  final PlayerNotice notice;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SafeArea(
      minimum: const EdgeInsets.symmetric(horizontal: 20),
      child: Align(
        alignment: const Alignment(0, -.32),
        child: ValueListenableBuilder<String?>(
          valueListenable: notice,
          builder: (_, text, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: text == null
                ? const SizedBox.shrink()
                : Semantics(
                    key: ValueKey(text),
                    liveRegion: true,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 340),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          decoration: BoxDecoration(
                            color: const Color(0xB51B1D24),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Colors.white24, width: .7),
                          ),
                          child: Text(
                            text,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}
