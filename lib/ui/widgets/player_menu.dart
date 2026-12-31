import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

class PlayerMenuItem {
  PlayerMenuItem(this.label, this.selected, this.onTap, {this.detail, this.keepOpen = false, this.icon})
    : children = null;
  PlayerMenuItem.branch(this.label, this.icon, this.children)
    : selected = false,
      onTap = null,
      detail = null,
      keepOpen = false;
  final String label;
  final String? detail;
  final IconData? icon;
  final bool selected, keepOpen;
  final VoidCallback? onTap;
  final List<PlayerMenuItem> Function()? children;
}

class PlayerMenu extends StatefulWidget {
  const PlayerMenu(this.items, {super.key, this.title, this.left = false});
  final List<PlayerMenuItem> items;
  final String? title;
  final bool left;
  @override
  State<PlayerMenu> createState() => _PlayerMenuState();
}

class _PlayerMenuState extends State<PlayerMenu> {
  final path = <PlayerMenuItem>[];

  @override
  Widget build(BuildContext context) {
    final parent = path.lastOrNull;
    final items = parent?.children?.call() ?? widget.items;
    final title = parent?.label ?? widget.title;
    const ink = Color(0xff101719);
    final radius = BorderRadius.circular(28);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final inset = bounds.maxHeight > 340 ? 78.0 : 12.0;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              widget.left && bounds.maxWidth > 620 ? 105 : 14,
              widget.left ? 18 : 12,
              18,
              widget.left ? 12 : inset,
            ),
            child: Align(
              alignment: widget.left ? Alignment.topLeft : Alignment.bottomRight,
              child: ClipRRect(
                borderRadius: radius,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                  child: Container(
                    width: 254,
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: Colors.white54),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xbbe6efed), Color(0xe6f1f6f5)],
                      ),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 160),
                        alignment: Alignment.bottomCenter,
                        child: SingleChildScrollView(
                          key: ValueKey(path.length),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (title != null) ...[
                                ListTile(
                                  textColor: ink,
                                  iconColor: ink,
                                  leading: parent?.icon == null ? null : Icon(parent!.icon),
                                  title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                                  trailing: const Icon(Icons.keyboard_arrow_down),
                                  onTap: () {
                                    if (parent == null) {
                                      Navigator.pop(context);
                                    } else {
                                      setState(path.removeLast);
                                    }
                                  },
                                ),
                                const Divider(indent: 15, endIndent: 15, color: Colors.black12),
                              ],
                              for (final item in items)
                                ListTile(
                                  dense: true,
                                  minLeadingWidth: 20,
                                  horizontalTitleGap: 10,
                                  textColor: ink,
                                  iconColor: ink,
                                  leading: item.icon != null
                                      ? Icon(item.icon, size: 21)
                                      : (item.selected ? const Icon(Icons.check, size: 19) : const SizedBox(width: 19)),
                                  title: Text(item.label, style: const TextStyle(fontSize: 16, color: ink)),
                                  subtitle: item.detail == null
                                      ? null
                                      : Text(item.detail!, style: const TextStyle(color: Colors.black54)),
                                  trailing: item.children == null ? null : const Icon(Icons.chevron_right),
                                  onTap: () {
                                    if (item.children != null) {
                                      setState(() => path.add(item));
                                    } else if (item.keepOpen) {
                                      setState(item.onTap!);
                                    } else {
                                      Navigator.pop(context, item.onTap);
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
