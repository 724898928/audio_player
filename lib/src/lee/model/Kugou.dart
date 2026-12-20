import 'dart:convert';

import 'package:audio_player/src/lee/common/Utils.dart';
import 'package:flutter/material.dart';

import '../component/CheckBoxList.dart';
import 'BasePlatform.dart';
import 'Song.dart';

// 酷狗音乐：开放搜索接口 + playInfo 直链
//
// 搜索: https://mobiles.kugou.com/api/v3/search/song?format=json&keyword=歌名&page=1&pagesize=10&showtype=1
// 响应 data.info[]:
//   hash / songname / filenamen / singername / album_name / duration
//   imgurl（含 {size} 占位）/ trans_param.union_cover
// 播放: https://m.kugou.com/app/i/getSongInfo.php?hash={hash}&cmd=playInfo
//   响应: url（mp3 直链）/ error
class Kugou implements BasePlatform {
  Kugou._init();

  static Kugou _singleton = Kugou._init();

  factory Kugou() => _singleton;

  static Kugou getInstance() => _singleton;

  @override
  String get platformTag => 'kugou';

  @override
  String get platformName => '酷狗音乐';

  @override
  Future<List<SearchSong>> doGetSongs(String songName, int pageNo, int pageSize) async {
    final url = "https://mobiles.kugou.com/api/v3/search/song?format=json"
        "&keyword=${Uri.encodeComponent(songName)}&page=$pageNo&pagesize=$pageSize&showtype=1";
    final body = await Utils.getRaw(url);
    final List<SearchSong> results = [];
    if (body == null) return results;
    try {
      final json = jsonDecode(body);
      final info = json['data']?['info'];
      if (info is! List) return results;
      for (final item in info) {
        final m = item as Map<String, dynamic>?;
        if (m == null) continue;
        final hash = m['hash']?.toString();
        if (hash == null || hash.isEmpty) continue;
        final filename = m['filename']?.toString() ?? m['songname']?.toString() ?? '';
        final artist = m['singername']?.toString();
        final album = m['album_name']?.toString();
        // 从 imgurl 或 trans_param.union_cover 取封面（替换 {size} 为 400）
        String? cover;
        final imgurl = m['imgurl']?.toString() ?? m['imgUrl']?.toString();
        if (imgurl != null && imgurl.isNotEmpty && imgurl.toLowerCase() != 'null') {
          cover = imgurl.replaceAll('/{size}', '400');
        }
        if (cover == null) {
          final tp = m['trans_param'];
          if (tp is Map && tp['union_cover'] != null) {
            final u = tp['union_cover'].toString();
            if (u.isNotEmpty) cover = u.replaceAll('/{size}', '400');
          }
        }
        results.add(SearchSong(
          selected: false,
          id: hash,
          songId: hash,
          name: filename.replaceAll('</em>', ''),
          singers: <Map<String, String>>[
            {'name': artist ?? '未知歌手'}
          ],
          albums: album != null && album.isNotEmpty
              ? <Map<String, String>>[{'name': album}]
              : null,
          imgItems: cover != null
              ? <Map<String, String>>[{'imgSizeType': '01', 'img': cover}]
              : null,
          hash: hash,
        )..platform = this);
      }
    } catch (e) {
      print("Kugou doGetSongs parse error: $e");
    }
    return results;
  }

  @override
  Future<String?> getPlayUrl(SearchSong song) async {
    if (song.hash == null || song.hash!.isEmpty) return null;
    final url = "https://m.kugou.com/app/i/getSongInfo.php?hash=${song.hash}&cmd=playInfo";
    print("Kugou getPlayUrl: $url");
    final body = await Utils.getRaw(url);
    print("Kugou getPlayUrl body: $body");
    if (body == null) return null;
    try {
      final json = jsonDecode(body);
      if (json['error'] != null) {
        print("Kugou getPlayUrl error: ${json['error']}");
        return null;
      }
      final playUrl = json['url']?.toString();
      return (playUrl != null && playUrl.isNotEmpty && playUrl.toLowerCase() != 'null')
          ? playUrl
          : null;
    } catch (e) {
      print("Kugou getPlayUrl parse error: $e");
      return null;
    }
  }

  @override
  Future<String?> getLyric(SearchSong song) async {
    if (song.hash == null || song.hash!.isEmpty) return null;
    final url = "https://m.kugou.com/app/i/krc.php?cmd=100&typelrc=1"
        "&keyword=${Uri.encodeComponent(song.name ?? '')}&hash=${song.hash}&timelength=0";
    final body = await Utils.getRaw(url);
    if (body == null) return null;
    return body.contains(RegExp(r'\[\d+:\d+')) ? body : null;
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