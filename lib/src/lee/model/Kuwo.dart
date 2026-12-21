import 'dart:convert';

import 'package:audio_player/src/lee/common/Utils.dart';
import 'package:flutter/material.dart';

import '../component/CheckBoxList.dart';
import 'BasePlatform.dart';
import 'Song.dart';

// 酷我音乐：
//
// 搜索: http://search.kuwo.cn/r.s?all={kw}&ft=music&itemset=web_2013&client=kt&pn=1&rn=10&rformat=json&encoding=utf8
//   响应: abslist[] -> MUSICRID("MUSIC_xxx") / SONGNAME / ARTIST / ALBUM / web_albumpic_short
// 播放: http://antiserver.kuwo.cn/anti.s?type=convert_url&rid=MUSIC_xxx&format=mp3|aac&response=url (纯文本直链)
// 歌词: http://m.kuwo.cn/newh5/singles/songinfo/lrc?musicId={rid数字}
class Kuwo implements BasePlatform {
  Kuwo._init();

  static Kuwo _singleton = Kuwo._init();

  factory Kuwo() => _singleton;

  static Kuwo getInstance() => _singleton;

  static const String _ua =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:106.0) Gecko/20100101 Firefox/106.0";

  Map<String, String> get _headers => {
        'User-Agent': _ua,
        'Accept': 'application/json, text/plain, */*',
        'Referer': 'https://www.kuwo.cn',
      };

  @override
  String get platformTag => 'kuwo';

  @override
  String get platformName => '酷我音乐';

  static String? _cleanText(String? value) {
    if (value == null) return null;
    final text = value
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .trim();
    return text.isEmpty ? null : text;
  }

  @override
  Future<List<SearchSong>> doGetSongs(String songName, int pageNo, int pageSize) async {
    final url = "http://search.kuwo.cn/r.s?all=${Uri.encodeComponent(songName)}"
        "&ft=music&itemset=web_2013&client=kt&pn=$pageNo&rn=$pageSize&rformat=json&encoding=utf8";
    final body = await Utils.getRaw(url, headers: _headers);
    final List<SearchSong> results = [];
    if (body == null) return results;
    try {
      dynamic json;
      try {
        json = jsonDecode(body);
      } on FormatException {
        json = jsonDecode(body.replaceAll("'", '"'));
      }
      final abslist = json['abslist'];
      if (abslist is! List) return results;
      for (final item in abslist) {
        final m = item as Map<String, dynamic>?;
        if (m == null) continue;
        final rid = (m['MUSICRID'] ?? m['musicrid'])?.toString();
        if (rid == null || rid.isEmpty) continue;
        final name = _cleanText((m['SONGNAME'] ?? m['songname'])?.toString());
        if (name == null || name.isEmpty) continue;
        final artist = _cleanText((m['ARTIST'] ?? m['artist'])?.toString());
        final album = _cleanText((m['ALBUM'] ?? m['album'])?.toString());
        final pic = (m['web_albumpic_short'] ?? m['albumpic'] ?? m['pic'])?.toString();
        results.add(SearchSong(
          selected: false,
          id: rid.replaceAll('MUSIC_', ''),
          rid: rid,
          name: name,
          singers: <Map<String, String>>[
            {'name': artist ?? '未知歌手'}
          ],
          albums: album != null && album.isNotEmpty
              ? <Map<String, String>>[{'name': album}]
              : null,
          imgItems: pic != null && pic.isNotEmpty
              ? <Map<String, String>>[{'imgSizeType': '01', 'img': pic}]
              : null,
        )..platform = this);
      }
    } catch (e) {
      print("Kuwo doGetSongs parse error: $e");
    }
    return results;
  }

  @override
  Future<String?> getPlayUrl(SearchSong song) async {
    if (song.rid == null || song.rid!.isEmpty) return null;
    final url =
        "http://antiserver.kuwo.cn/anti.s?type=convert_url&rid=${song.rid}&format=mp3|aac&response=url";
    print("Kuwo getPlayUrl: $url");
    final body = await Utils.getRaw(url, headers: _headers);
    print("Kuwo getPlayUrl body: $body");
    if (body == null) return null;
    final u = body.trim();
    if (u.isEmpty ||
        u.contains('fail') ||
        u.contains('error') ||
        u.toLowerCase() == 'null') {
      print("Kuwo getPlayUrl rejected: $u");
      return null;
    }
    return u;
  }

  @override
  Future<String?> getLyric(SearchSong song) async {
    final rid = song.id ?? song.rid?.replaceAll('MUSIC_', '');
    if (rid == null || rid.isEmpty) return null;
    final url =
        "https://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=$rid&httpsStatus=1";
    final json = await Utils.getJson(url, headers: {
      'User-Agent':
          'Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1',
      'Referer': 'https://m.kuwo.cn/',
      'Accept': 'application/json, text/plain, */*',
    });
    final data = json?['data'];
    final lrclist = data is Map ? data['lrclist'] : null;
    if (lrclist is! List || lrclist.isEmpty) return null;
    final lines = <String>[];
    for (final item in lrclist) {
      if (item is! Map) continue;
      final seconds = double.tryParse(item['time']?.toString() ?? '');
      final text = item['lineLyric']?.toString() ?? '';
      if (seconds == null || text.trim().isEmpty) continue;
      lines.add('[${_formatLrcTime(seconds)}]$text');
    }
    if (lines.isEmpty) return null;
    return lines.join('\n');
  }

  static String _formatLrcTime(double seconds) {
    final totalHundredths = (seconds * 100).round();
    final minutes = totalHundredths ~/ 6000;
    final secs = (totalHundredths % 6000) ~/ 100;
    final hundredths = totalHundredths % 100;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.'
        '${hundredths.toString().padLeft(2, '0')}';
  }

  @override
  String? getSongPic(SearchSong song, {String? size}) {
    return song.imgItems?.isNotEmpty == true
        ? song.imgItems!.first['img']?.toString()
        : null;
  }

  @override
  Widget getWidget(BuildContext ctx, Function(int, dynamic) callback, List<SearchSong> results) {
    if (null == results || results.isEmpty) {
      return Container();
    }
    return CheckBoxList(
        searchSelected: results,
        callback: (idx, v) {
          if (v) {
            results[idx].getPlaySong();
          } else {
            results[idx].removeSong();
          }
          callback(idx, v);
        });
  }
}