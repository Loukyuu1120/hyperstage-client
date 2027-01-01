import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hyperstage/ui/widgets/detail_backdrop.dart';

void main() {
  testWidgets('竖版海报铺满宽度，片名居中且留出首屏操作区', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            padding: EdgeInsets.zero,
            children: const [
              DetailBackdrop(
                portrait: true,
                image: ColoredBox(color: Colors.indigo),
                foreground: Align(alignment: Alignment.bottomCenter, child: Text('片名')),
              ),
              Text('继续播放'),
            ],
          ),
        ),
      ),
    );
    final cover = tester.getRect(find.byType(DetailBackdrop));
    expect(cover.width, 390);
    expect(cover.height, closeTo(844 * .59, 1));
    expect(tester.getCenter(find.text('片名')).dx, cover.center.dx);
    expect(tester.getTopLeft(find.text('继续播放')).dy, cover.bottom);
  });

  testWidgets('详情图顶边固定，片名随正文上移，下拉放大并回弹', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const art = ValueKey('art');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(backgroundColor: Colors.transparent),
          body: ListView(
            controller: controller,
            padding: EdgeInsets.zero,
            physics: DetailBackdrop.physics,
            children: const [
              DetailBackdrop(
                image: ColoredBox(key: art, color: Colors.indigo),
                foreground: Align(alignment: Alignment.bottomCenter, child: Text('片名')),
              ),
              SizedBox(height: 1000),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(); // 等进场的封面推镜动画走完
    final cover = find.byKey(art);
    final original = tester.getRect(cover);
    final title = tester.getTopLeft(find.text('片名'));
    controller.jumpTo(160);
    await tester.pump();
    expect(tester.getRect(cover).top, original.top);
    expect(tester.getRect(cover).height, original.height - 160);
    expect(tester.getTopLeft(find.text('片名')).dy, title.dy - 160);
    controller.jumpTo(0);
    await tester.pump();
    final gesture = await tester.startGesture(const Offset(200, 200));
    await gesture.moveBy(const Offset(0, 40));
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    expect(tester.getRect(cover).height, greaterThan(original.height));
    expect(tester.getRect(cover).top, closeTo(original.top, .01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(cover), original);
  });
}
