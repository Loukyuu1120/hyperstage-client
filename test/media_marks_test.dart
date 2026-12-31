import 'package:flutter_test/flutter_test.dart';
import 'package:hyperstage/api/media_marks.dart';
import 'package:hyperstage/api/models.dart';

void main() {
  test('宽银幕、杜比双格式、默认音轨和位深', () {
    final item = BaseItem({
      'MediaSources': [
        {
          'Name': '4k HDR10',
          'Container': 'mkv',
          'MediaStreams': [
            {'Type': 'Video', 'Width': 3840, 'Height': 1600, 'VideoRangeType': 'DOVI', 'Codec': 'hevc', 'BitDepth': 10},
            {'Type': 'Audio', 'DisplayTitle': 'TrueHD Atmos'},
          ],
        },
      ],
    });
    expect(item.marks, ['4K', 'Dolby Vision', 'Dolby Atmos', 'HEVC', '10 BIT', 'MKV']);
    expect(sourceMarks({'Name': '2160p_HDR10Plus'}), ['4K', 'HDR10+']);
    expect(sourceMarks({'Name': '720p HLG'}), ['720P', 'HLG']);
  });
  test('不把放映台未探测的占位轨道当成 1080P SDR', () {
    expect(
      sourceMarks({
        'MediaStreams': [
          {
            'Type': 'Video',
            'DisplayTitle': 'Video',
            'Codec': 'h264',
            'Width': 1920,
            'Height': 1080,
            'VideoRange': 'SDR',
          },
        ],
      }),
      isEmpty,
    );
  });
  test('季与单集沿用整剧评分，最新入库区分完结', () {
    for (final kind in ['Season', 'Episode']) {
      expect(BaseItem({'Type': kind, 'SeriesId': 's', 'Id': 'e'}).ratingId, 's');
    }
    final item = BaseItem({
      'Type': 'Series',
      'LatestEpisode': {'ParentIndexNumber': 2, 'IndexNumber': 7},
    });
    expect(item.episodeMark, '更新至S2E7');
    item.raw['Status'] = 'Ended';
    expect(item.episodeMark, 'S2E7 · 已完结');
    expect(
      parseRatings({
        'Ratings': [
          {'Source': 'IMDb', 'Score': 8.1},
          {'Score': null},
          {'Source': 'tomato', 'Score': '51%'},
        ],
      }),
      [(source: 'imdb', score: '8.1'), (source: 'tomato', score: '51%')],
    );
  });
}
