import 'package:audio_player/src/lee/common/Utils.dart';
import 'package:flutter/material.dart';

import '../component/CheckBoxList.dart';
import 'BasePlatform.dart';
import 'Song.dart';

// 网易云音乐：搜索 + outer/url 302 重定向播放
//
// 搜索: https://s.music.163.com/search/get/?src=lofter&type=1&filterDj=false&limit=10&offset=0&s=歌名
//   响应: result.songs[] -> id / name / artists[] / album{name,picUrl}
// 播放: http://music.163.com/song/media/outer/url?id={id}  (302 -> 实际 mp3)
// 歌词: http://music.163.com/api/song/lyric?id={id}&lv=-1&kv=-1&tv=-1  (lrc.lyric)
class Netease implements BasePlatform {
  Netease._init();

  static Netease _singleton = Netease._init();

  factory Netease() => _singleton;

  static Netease getInstance() => _singleton;

  static const String _ua =
      "Mozilla/6.0 (Linux; Android 11; SAMSUNG SM-G973U) AppleWebKit/537.36 "
      "(KHTML, like Gecko) SamsungBrowser/14.2 Chrome/87.0.4280.141 Mobile Safari/537.36";

  Map<String, String> get _headers => {
        'User-Agent': _ua,
        'Referer': 'https://music.163.com',
      };

  @override
  String get platformTag => 'netease';

  @override
  String get platformName => '网易云音乐';

  @override
  Future<List<SearchSong>> doGetSongs(String songName, int pageNo, int pageSize) async {
    final offset = (pageNo - 1) * pageSize;
    final url = "https://music.163.com/api/search/get/web?src=lofter&type=1&filterDj=false"
        "&limit=$pageSize&offset=$offset&s=${Uri.encodeComponent(songName)}";
    final json = await Utils.getJson(url, headers: _headers);
    final List<SearchSong> results = [];
    if (json == null) return results;
    final songs = json['result']?['songs'];
    if (songs is! List) return results;
    for (final item in songs) {
      final m = item as Map<String, dynamic>?;
      if (m == null) continue;
      final id = m['id']?.toString();
      if (id == null || id.isEmpty) continue;
      final name = m['name']?.toString() ?? '';
      final artists = m['artists'] ?? m['ar'];
      final album = m['album'] ?? m['al'];
      final singerList = <Map<String, String>>[];
      if (artists is List) {
        for (final a in artists) {
          if (a is Map && a['name'] != null) {
            singerList.add({'name': a['name'].toString()});
          }
        }
      }
      if (singerList.isEmpty) singerList.add({'name': '未知歌手'});
      String? cover;
      if (album is Map) {
        cover = (album['picUrl'] ?? album['pic'])?.toString();
      }
      results.add(SearchSong(
        selected: false,
        id: id,
        songId: id,
        name: name,
        singers: singerList,
        albums: album is Map && album['name'] != null
            ? <Map<String, String>>[{'name': album['name'].toString()}]
            : null,
        imgItems: cover != null && cover.isNotEmpty
            ? <Map<String, String>>[{'imgSizeType': '01', 'img': cover}]
            : null,
      )..platform = this);
    }
    return results;
  }

  @override
  Future<String?> getPlayUrl(SearchSong song) async {
    if (song.id == null || song.id!.isEmpty) return null;
    final url = "http://music.163.com/song/media/outer/url?id=${song.id}";
    print("Netease getPlayUrl: $url");
    final result = await Utils.resolveRedirect(url, headers: _headers);
    print("Netease getPlayUrl result: $result");
    return result;
  }

  @override
  Future<String?> getLyric(SearchSong song) async {
    if (song.id == null || song.id!.isEmpty) return null;
    final json = await Utils.getJson(
        "http://music.163.com/api/song/lyric?id=${song.id}&lv=-1&kv=-1&tv=-1",
        headers: _headers);
    if (json == null) return null;
    try {
      final lrc = json['lrc'];
      if (lrc is Map && lrc['lyric'] != null) return lrc['lyric'].toString();
    } catch (e) {
      print("Netease getLyric error: $e");
    }
    return null;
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