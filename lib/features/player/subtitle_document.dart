import 'dart:convert';
import 'dart:io';

class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}

Future<List<SubtitleCue>> loadSubtitleTrack(
  String url, {
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final playlist = await _fetchText(client, url, headers);
    if (!playlist.trimLeft().startsWith('#EXTM3U')) {
      return parseSubtitleDocument(playlist);
    }
    final segments = <({String url, double offset})>[];
    var duration = 0.0;
    var offset = 0.0;
    for (final rawLine in playlist.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.startsWith('#EXTINF:')) {
        duration = double.tryParse(line.substring(8).split(',').first) ?? 0;
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        if (segments.length >= 5000) {
          throw const HttpException('字幕分片数量超出上限');
        }
        segments.add((url: Uri.parse(url).resolve(line).toString(), offset: offset));
        offset += duration;
        duration = 0;
      }
    }
    if (segments.isEmpty) return const [];
    final cues = <SubtitleCue>[];
    for (var i = 0; i < segments.length; i += 4) {
      final batch = segments.skip(i).take(4).toList();
      final texts = await Future.wait(
        batch.map((segment) => _fetchText(client, segment.url, headers)),
      );
      for (var index = 0; index < batch.length; index++) {
        cues.addAll(
          parseSubtitleDocument(
            texts[index],
            offset: Duration(milliseconds: (batch[index].offset * 1000).round()),
          ),
        );
      }
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  } finally {
    client.close(force: true);
  }
}

Future<String> _fetchText(
  HttpClient client,
  String source,
  Map<String, String> headers,
) async {
  var uri = Uri.parse(source);
  var activeHeaders = Map<String, String>.from(headers);
  for (var redirects = 0; redirects <= 5; redirects++) {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    activeHeaders.forEach(request.headers.set);
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode >= 300 && response.statusCode < 400) {
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.drain<void>();
      if (location == null || redirects == 5) {
        throw const HttpException('字幕地址重定向失败');
      }
      final next = uri.resolve(location);
      if (next.scheme != uri.scheme || next.host != uri.host) {
        activeHeaders.removeWhere(
          (key, _) =>
              key.toLowerCase() == 'cookie' ||
              key.toLowerCase() == 'authorization' ||
              key.toLowerCase() == 'referer',
        );
      }
      uri = next;
      continue;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('字幕请求失败 HTTP ${response.statusCode}', uri: uri);
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
      if (bytes.length + chunk.length > 20 * 1024 * 1024) {
        throw const HttpException('字幕文件超过 20 MB');
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }
  throw const HttpException('字幕地址重定向次数过多');
}

List<SubtitleCue> parseSubtitleDocument(
  String source, {
  Duration offset = Duration.zero,
}) {
  final timestampMap = RegExp(
    r'X-TIMESTAMP-MAP=LOCAL:([^,]+),MPEGTS:(\d+)',
    caseSensitive: false,
  ).firstMatch(source);
  if (timestampMap != null) {
    final local = _parseTimestamp(timestampMap.group(1)!);
    final mpegTs = int.tryParse(timestampMap.group(2)!);
    if (local != null && mpegTs != null) {
      offset = Duration(microseconds: (mpegTs * 1000000 / 90000).round()) - local;
    }
  }
  final lines = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final cues = <SubtitleCue>[];
  for (var index = 0; index < lines.length; index++) {
    final timing = lines[index].trim();
    if (!timing.contains('-->')) continue;
    final parts = timing.split('-->');
    if (parts.length != 2) continue;
    final start = _parseTimestamp(parts[0]);
    final end = _parseTimestamp(parts[1].trim().split(RegExp(r'\s+')).first);
    if (start == null || end == null || end <= start) continue;
    final text = <String>[];
    for (index++; index < lines.length && lines[index].trim().isNotEmpty; index++) {
      text.add(lines[index].replaceAll(RegExp(r'<[^>]+>'), '').trim());
    }
    final content = text.where((line) => line.isNotEmpty).join('\n');
    if (content.isEmpty) continue;
    cues.add(SubtitleCue(start: start + offset, end: end + offset, text: content));
  }
  return cues;
}

Duration? _parseTimestamp(String input) {
  final value = input.trim().replaceAll(',', '.');
  final parts = value.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final last = parts.last.split('.');
  if (last.length != 2) return null;
  final seconds = int.tryParse(last[0]);
  final millis = int.tryParse(last[1].padRight(3, '0').substring(0, 3));
  final minutes = int.tryParse(parts[parts.length - 2]);
  final hours = parts.length == 3 ? int.tryParse(parts.first) ?? 0 : 0;
  if (seconds == null || millis == null || minutes == null) return null;
  return Duration(
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    milliseconds: millis,
  );
}

String subtitlesAsVtt(List<SubtitleCue> cues) =>
    'WEBVTT\n\n${_joinCues(cues, srt: false)}';

String subtitlesAsSrt(List<SubtitleCue> cues) => _joinCues(cues, srt: true);

String _joinCues(List<SubtitleCue> cues, {required bool srt}) => cues
    .asMap()
    .entries
    .map((entry) =>
        '${srt ? '${entry.key + 1}\n' : ''}${_formatTimestamp(entry.value.start, srt)} --> ${_formatTimestamp(entry.value.end, srt)}\n${entry.value.text}\n')
    .join('\n');

String _formatTimestamp(Duration value, bool srt) {
  final ms = value.inMilliseconds;
  final hours = (ms ~/ 3600000).toString().padLeft(2, '0');
  final minutes = ((ms ~/ 60000) % 60).toString().padLeft(2, '0');
  final seconds = ((ms ~/ 1000) % 60).toString().padLeft(2, '0');
  final millis = (ms % 1000).toString().padLeft(3, '0');
  return '$hours:$minutes:$seconds${srt ? ',' : '.'}$millis';
}
