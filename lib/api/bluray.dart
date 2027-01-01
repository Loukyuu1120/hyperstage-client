import 'dart:typed_data';

const sector = 2048;
typedef Extent = ({int start, int length});
typedef DiscRead = Future<Uint8List> Function(int offset, int count);
typedef _Address = ({int part, int block});

extension on Uint8List {
  int word(int i) => ByteData.sublistView(this).getUint16(i, Endian.little);
  int dword(int i) => ByteData.sublistView(this).getUint32(i, Endian.little);
  _Address address(int i) => (part: word(i + 8), block: dword(i + 4));
  String text(int start, int length) => String.fromCharCodes(sublist(start, start + length));
}

void _check(bool ok) {
  if (!ok) throw const FormatException('原盘结构不支持直读');
}

/// 把正片中的字节区间映射回 ISO 物理偏移，合并相邻片段以减少 115 请求。
List<Extent> discSlice(List<Extent> extents, int offset, int count) {
  _check(offset >= 0 && count >= 0);
  final out = <Extent>[];
  for (final e in extents) {
    if (count == 0) break;
    if (offset >= e.length) {
      offset -= e.length;
      continue;
    }
    final size = (e.length - offset).clamp(0, count);
    final start = e.start + offset;
    if (out.isNotEmpty && out.last.start + out.last.length == start) {
      final prev = out.removeLast();
      out.add((start: prev.start, length: prev.length + size));
    } else {
      out.add((start: start, length: size));
    }
    count -= size;
    offset = 0;
  }
  _check(count == 0);
  return out;
}

/// 只读 UDF。所有地址以镜像起点为基准，元数据分区可能分散在多个区段。
class BlurayDisc {
  BlurayDisc(this.read, this.size);
  final DiscRead read;
  final int size;
  Map<int, String> subtitleLanguages = const {};
  final _parts = <List<Extent>>[];
  final _entries = <_Address, List<Extent>>{};

  Future<List<Extent>> mainFeature() async {
    final anchor = await read(256 * sector, sector);
    _check(anchor.word(0) == 2);
    final length = anchor.dword(16);
    _check(length >= sector && length <= 256 * sector);
    final desc = await read(anchor.dword(20) * sector, length);
    final partitions = <int, int>{};
    Uint8List? volume;
    for (int i = 0; i + sector <= desc.length; i += sector) {
      final d = Uint8List.sublistView(desc, i, i + sector);
      if (d.word(0) == 8) break;
      if (d.word(0) == 5) partitions[d.word(22)] = d.dword(188) * sector;
      if (d.word(0) == 6) volume = d;
    }
    if (volume == null || volume.dword(212) != sector) throw const FormatException('未找到 UDF 逻辑卷');
    int pos = 440;
    final n = volume.dword(268);
    _check(n <= 16);
    for (int i = 0; i < n; i++) {
      final type = volume[pos], len = volume[pos + 1];
      _check((type == 1 && len >= 6) || (type == 2 && len >= 64));
      final base = partitions[volume.word(pos + (type == 1 ? 4 : 38))];
      if (base == null || base >= size) throw const FormatException('分区无效');
      _parts.add([(start: base, length: size - base)]);
      if (type == 2) {
        _check(volume.text(pos + 5, 23) == '*UDF Metadata Partition');
        _parts[i] = await _file((part: i, block: volume.dword(pos + 40)));
        _entries.clear();
      }
      pos += len;
    }
    final fsd = await read(_physical(volume.address(248)), sector);
    _check(fsd.word(0) == 256);
    final root = await _directory(fsd.address(400));
    final bdmv = root['BDMV'];
    if (bdmv == null) throw const FormatException('非蓝光原盘');
    final dirs = await _directory(bdmv);
    final stream = dirs['STREAM'];
    if (stream == null) throw const FormatException('缺少原盘视频目录');
    final clips = await _directory(stream);
    final files = clips.keys.where((s) => s.endsWith('.M2TS')).toList();
    Future<List<Extent>> feature(String name) async {
      final parts = await _file(clips[name]!);
      final info = dirs['CLIPINF'];
      if (info != null) {
        try {
          final index = await _directory(info);
          final address = index[name.replaceFirst('.M2TS', '.CLPI')];
          if (address != null) subtitleLanguages = clpiSubtitleLanguages(await _bytes(address));
        } catch (_) {
          /* Optional metadata must never prevent playback. */
        }
      }
      return parts;
    }

    if (files.length == 1) return feature(files.single);
    final playlist = dirs['PLAYLIST'];
    if (playlist != null) {
      final lists = await _directory(playlist);
      final candidates = <({int ticks, List<String> ids})>[];
      final keys = lists.keys.where((k) => k.endsWith('.MPLS')).toList()..sort();
      _check(keys.length <= 256);
      for (final key in keys) {
        final data = await _bytes(lists[key]!);
        if (data.length < 20 || data.text(0, 4) != 'MPLS') continue;
        final b = ByteData.sublistView(data);
        final p = b.getUint32(8);
        final count = b.getUint16(p + 6);
        _check(count <= 2048);
        int off = p + 10, duration = 0;
        final ids = <String>{};
        for (int i = 0; i < count; i++) {
          final len = b.getUint16(off);
          _check(len >= 20 && off + 2 + len <= data.length);
          final id = '${data.text(off + 2, 5)}.M2TS';
          if (!clips.containsKey(id)) {
            duration = 0;
            break;
          }
          final ticks = b.getUint32(off + 18) - b.getUint32(off + 14);
          if (ticks <= 0) {
            duration = 0;
            break;
          }
          if (ids.add(id)) duration += ticks;
          off += len + 2;
        }
        if (duration > 0) candidates.add((ticks: duration, ids: ids.toList()));
      }
      final selected = await selectBlurayTitle(candidates, (id) async {
        final parts = await _file(clips[id]!);
        return parts.fold<int>(0, (n, e) => n + e.length);
      });
      // 多段拼接需要处理剪辑点和时间戳，交给服务器的原盘接口。
      if (selected.length > 1) throw const FormatException('多段蓝光播放列表');
      if (selected.isNotEmpty) return feature(selected.single);
      if (candidates.isNotEmpty) throw const FormatException('未找到可信的正片播放列表');
    }
    _check(files.isNotEmpty && files.length <= 256);
    String? best;
    int biggest = 0;
    for (final file in files) {
      final parts = await _file(clips[file]!);
      final length = parts.fold<int>(0, (n, e) => n + e.length);
      if (length > biggest) {
        biggest = length;
        best = file;
      }
    }
    if (best == null) throw const FormatException('没有有效的蓝光正片');
    return feature(best);
  }

  int _physical(_Address a) => discSlice(_parts[a.part], a.block * sector, sector).single.start;

  Future<List<Extent>> _file(_Address a) async {
    if (_entries.containsKey(a)) return _entries[a]!;
    final offset = _physical(a);
    var data = await read(offset, sector);
    final tag = data.word(0);
    _check(tag == 261 || tag == 266);
    final length = ByteData.sublistView(data).getUint64(56, Endian.little);
    _check(length >= 0 && length <= size);
    final base = tag == 261 ? 176 : 216;
    int pos = base + data.dword(base - 8), end = pos + data.dword(base - 4);
    _check(end <= sector);
    final mode = data.word(34) & 7;
    if (mode == 3) {
      _check(pos + length <= end);
      return [(start: offset + pos, length: length)];
    }
    _check(mode <= 1);
    final step = mode == 0 ? 8 : 16;
    final result = <Extent>[];
    int links = 0;
    while (pos + step <= end) {
      final raw = data.dword(pos), kind = raw >> 30, len = raw & 0x3fffffff;
      final ptr = (part: mode == 0 ? a.part : data.word(pos + 8), block: data.dword(pos + 4));
      pos += step;
      if (len == 0) continue;
      if (kind == 3) {
        _check(++links <= 64);
        data = await read(_physical(ptr), sector);
        _check(data.word(0) == 258);
        pos = 24;
        end = pos + data.dword(20);
        _check(end <= sector);
      } else {
        _check(kind == 0);
        result.addAll(discSlice(_parts[ptr.part], ptr.block * sector, len));
      }
    }
    return _entries[a] = discSlice(result, 0, length);
  }

  Future<Uint8List> _bytes(_Address a) async {
    final parts = await _file(a);
    final b = BytesBuilder(copy: false);
    for (final e in parts) {
      _check(b.length + e.length <= 2 * 1024 * 1024);
      b.add(await read(e.start, e.length));
    }
    return b.takeBytes();
  }

  Future<Map<String, _Address>> _directory(_Address a) async {
    final data = await _bytes(a);
    final out = <String, _Address>{};
    for (int p = 0; p + 38 <= data.length;) {
      if (data.word(p) != 257) break;
      final start = p + 38 + data.word(p + 36), len = data[p + 19];
      _check(start + len <= data.length);
      if (data[p + 18] & 12 == 0 && len > 1) {
        final name = data[start] == 16
            ? String.fromCharCodes([for (int i = start + 1; i + 1 < start + len; i += 2) data[i] * 256 + data[i + 1]])
            : data.text(start + 1, len - 1);
        out[name.toUpperCase()] = data.address(p + 20);
      }
      p = (start + len + 3) & ~3;
    }
    return out;
  }
}

/// MPLS 时间单位为 1/45000 秒。优先检查最长的一组，避免逐个读取所有花絮的文件表。
Future<List<String>> selectBlurayTitle(
  List<({int ticks, List<String> ids})> titles,
  Future<int> Function(String) clipSize,
) async {
  const hz = 45000;
  const minBytesPerSecond = 125000;
  final sorted = [...titles]..sort((a, b) => b.ticks.compareTo(a.ticks));
  final sizes = <String, int>{};
  int i = 0;
  while (i < sorted.length) {
    final minimum = sorted[i].ticks - 2 * hz;
    List<String> best = [];
    var largest = 0;
    while (i < sorted.length && sorted[i].ticks >= minimum) {
      final title = sorted[i++];
      var bytes = 0;
      for (final id in title.ids) {
        bytes += sizes[id] ??= await clipSize(id);
      }
      // 菜单背景和静帧可能声明数小时的时长，不能仅按时长选片。
      if (bytes * hz < title.ticks * minBytesPerSecond) continue;
      if (bytes > largest || (bytes == largest && title.ids.length < best.length)) {
        best = title.ids;
        largest = bytes;
      }
    }
    if (best.isNotEmpty) return best;
  }
  return [];
}

/// CLPI ProgramInfo associates Blu-ray presentation graphics PIDs with ISO 639 codes.
Map<int, String> clpiSubtitleLanguages(Uint8List bytes) {
  final out = <int, String>{};
  if (bytes.length < 16 || bytes.text(0, 4) != 'HDMV') return out;
  final data = ByteData.sublistView(bytes);
  final program = data.getUint32(12);
  if (program < 16 || program + 14 > bytes.length || bytes[program + 5] == 0) return out;
  final count = bytes[program + 12];
  int pos = program + 14;
  for (int i = 0; i < count && pos + 3 <= bytes.length; i++) {
    final pid = data.getUint16(pos), length = bytes[pos + 2];
    pos += 3;
    if (pos + length > bytes.length) break;
    if (length >= 4 && bytes[pos] == 0x90) {
      final code = bytes.text(pos + 1, 3).toLowerCase();
      if (RegExp(r'^[a-z]{3}$').hasMatch(code)) out[pid] = code;
    }
    pos += length;
  }
  return out;
}
