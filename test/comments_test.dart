import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/ui/widgets/comments.dart';

void main() {
  test('弹幕按时间排序并保留颜色和转义文字', () {
    expect(parseComments('<i><d p="2,1,25,255">后</d><d p="0.125">A &amp; B</d></i>'), [
      (ms: 125, text: 'A & B', color: 0xffffffff),
      (ms: 2000, text: '后', color: 0xff0000ff),
    ]);
  });
  test('忽略异常时间、空文字和缺少时间的弹幕', () {
    expect(parseComments('<i><d p="NaN">a</d><d p="-1">b</d><d p="1"> </d><d>c</d></i>'), isEmpty);
  });
}
