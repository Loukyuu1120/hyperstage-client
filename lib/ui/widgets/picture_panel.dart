import 'package:material_ui/material_ui.dart';

import '../../state/video_color.dart';

enum PictureMode {
  original('完整显示', BoxFit.contain),
  crop('裁切铺满', BoxFit.cover),
  stretch('拉伸铺满', BoxFit.fill),
  classic('4:3', BoxFit.fill, 4 / 3),
  five('5:4', BoxFit.fill, 5 / 4),
  wide('16:9', BoxFit.fill, 16 / 9),
  cinema('21:9', BoxFit.fill, 21 / 9),
  scope('2.39:1', BoxFit.fill, 2.39);

  const PictureMode(this.label, this.fit, [this.ratio]);
  final double? ratio;
  final String label;
  final BoxFit fit;
}

typedef PictureSettings = ({PictureMode mode, double zoom});
const defaultPicture = (mode: PictureMode.original, zoom: 1.0);

class PicturePanel extends StatefulWidget {
  const PicturePanel(this.initial, this.onChanged, {super.key, this.color, this.allowNative = true});

  final bool allowNative;
  final VideoColor? color;
  final PictureSettings initial;
  final ValueChanged<PictureSettings> onChanged;

  @override
  State<PicturePanel> createState() => _PicturePanelState();
}

class _PicturePanelState extends State<PicturePanel> {
  late PictureSettings value = widget.initial;

  void update(PictureSettings next) {
    setState(() => value = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xffb5a7ff);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Text(
                  '画面',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    widget.color?.select(ToneCurve.balanced);
                    update(defaultPicture);
                  },
                  child: const Text('重置', style: TextStyle(color: accent)),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: '完成',
                  icon: const Icon(Icons.check, color: Colors.white),
                ),
              ],
            ),
            Row(
              children: [
                for (final mode in PictureMode.values.take(3))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: mode == value.mode ? accent : Colors.white10,
                          foregroundColor: mode == value.mode ? Colors.black : Colors.white,
                        ),
                        onPressed: () => update((mode: mode, zoom: 1.0)),
                        child: Text(mode.label),
                      ),
                    ),
                  ),
              ],
            ),
            Row(
              children: [
                const Text('缩放', style: TextStyle(color: Colors.white70)),
                Expanded(
                  child: Slider(
                    activeColor: accent,
                    inactiveColor: Colors.white24,
                    value: value.zoom,
                    min: 1,
                    max: 2,
                    divisions: 100,
                    onChanged: (zoom) => update((mode: value.mode, zoom: zoom)),
                  ),
                ),
                Text('${(value.zoom * 100).round()}%', style: const TextStyle(color: Colors.white)),
              ],
            ),
            if (widget.color case final color?)
              ListenableBuilder(
                listenable: color,
                builder: (_, _) {
                  final signal = color.signal;
                  final info = [
                    if (signal.label.isNotEmpty) signal.label else '信号识别中',
                    if (signal.dv && signal.transfer.isNotEmpty) signal.transfer.toUpperCase(),
                    if (signal.primaries.isNotEmpty) signal.primaries.toUpperCase(),
                    if (signal.hdr && color.curve != ToneCurve.system) '映射至 SDR',
                  ];
                  return Column(
                    children: [
                      Text(info.join(' · '), style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      if (widget.allowNative) ...[
                        TextButton.icon(
                          onPressed: () => Navigator.pop(context, true),
                          icon: const Icon(Icons.hdr_on, color: accent),
                          label: const Text('原生全屏播放 · HDR / Dolby Vision', style: TextStyle(color: accent)),
                        ),
                        const Text(
                          '使用系统控件，暂停弹幕和外挂字幕。色彩映射仅用于兼容模式。',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ],
                      if (signal.hdr)
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            for (final curve in ToneCurve.values)
                              TextButton(
                                onPressed: () => color.select(curve),
                                child: Text(
                                  curve.label,
                                  style: TextStyle(color: color.curve == curve ? accent : Colors.white70),
                                ),
                              ),
                          ],
                        ),
                      if (signal.dv)
                        Text(
                          signal.profile == 5 ? 'P5 偏色时请尝试原生全屏播放，需设备支持杜比视界' : '杜比视界为片源标记，动态元数据支持取决于解码器',
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      if (signal.compatibleBase)
                        TextButton(
                          onPressed: color.changing ? null : color.toggleBase,
                          child: Text(
                            color.baseOnly ? '已使用兼容基础层 · 恢复杜比元数据' : '偏色时尝试仅使用兼容基础层',
                            style: const TextStyle(color: accent),
                          ),
                        ),
                      if (color.filterError)
                        const Text('当前解码器或滤镜配置不支持切换', style: TextStyle(color: Colors.amber, fontSize: 12)),
                      if (color.limited) const Text('部分映射设置不可用', style: TextStyle(color: Colors.amber, fontSize: 12)),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
