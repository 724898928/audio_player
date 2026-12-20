import 'dart:convert';

import 'package:audio_player/src/lee/common/Utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../component/CheckBoxList.dart';
import 'BasePlatform.dart';
import 'Song.dart';

class MiGu implements BasePlatform {
  MiGu._init();

  static MiGu _singleton = MiGu._init();

  factory MiGu() => _singleton;

  static MiGu getInstance() => _singleton;

  String songName = "";

  int pageNo = 1;

  int pageSize = 10;

  //无损 formatType=SQ resourceType=E   高品 formatType=HQ resourceType=2
  String formatType = 'HQ';
  dynamic resourceType = 2;

  String copyrightId = "";

  String contentId = "";

  String searchUrl =
      "https://pd.musicapp.migu.cn/MIGUM2.0/v1.0/content/search_all.do?&ua=Android_migu&version=5.0.1&text=漠河舞厅&pageNo=1&pageSize=10&searchSwitch={'song':1,'album':0,'singer':0,'tagSong':0,'mvSong':0,'songlist':0,'bestShow':1}";

  String playUrl =
      "https://app.pd.nf.migu.cn/MIGUM2.0/v1.0/content/sub/listenSong.do?toneFlag=HQ&netType=00&userId=15548614588710179085069&ua=Android_migu&version=5.1&copyrightId=69058500013&contentId=600929000001147576&resourceType=2&channel=0";

  String lyricUrl =
      "https://music.migu.cn/v3/api/music/audioPlayer/getLyric?copyrightId={copyrightId}";

  String songPicUrl =
      "https://music.migu.cn/v3/api/music/audioPlayer/getSongPic?songId={songId}";

  List<SearchSong> proSongList = [];

  @override
  String get platformTag => 'migu';

  @override
  String get platformName => '咪咕音乐';

  MiGu setSearchUrl(String songName, int pageNo, int pageSize) {
    this.songName = songName;
    this.pageNo = pageNo;
    this.pageSize = pageSize;
    this.searchUrl =
        "https://pd.musicapp.migu.cn/MIGUM2.0/v1.0/content/search_all.do?&ua=Android_migu&version=5.0.1&text=$songName&pageNo=$pageNo&pageSize=$pageSize&searchSwitch={%22song%22:1,%22album%22:0,%22singer%22:0,%22tagSong%22:0,%22mvSong%22:0,%22songlist%22:0,%22bestShow%22:1}";
    return this;
  }

  MiGu setPlayUrl(
    String copyrightId,
    String contentId,
    dynamic resourceType,
  ) {
    this.copyrightId = copyrightId;
    this.contentId = contentId;
    this.resourceType = resourceType;
    // resourceType=E 对应 SQ(无损), resourceType=2 对应 HQ(高品)
    final toneFlag = (resourceType?.toString() == 'E') ? 'SQ' : 'HQ';
    this.playUrl = "https://app.pd.nf.migu.cn/MIGUM2.0/v1.0/content/sub/listenSong.do?toneFlag=$toneFlag&netType=00&userId=15548614588710179085069&ua=Android_migu&version=5.1&copyrightId=${copyrightId}&contentId=${contentId}&resourceType=${resourceType}&channel=0";
    return this;
  }

  @override
  Future<List<SearchSong>> doGetSongs(String songName, int pageNo, int pageSize) async {
    print("doGetSongs songName :$songName");
    this.proSongList.clear();
    setSearchUrl(songName, pageNo, pageSize);
    final value = await Utils.getJson(this.searchUrl);
    if (value != null) {
      final songs = value['songResultData']?['result'];
      if (songs is List) {
        for (final song in songs) {
          final s = song as Map<String, dynamic>;
          final proSong = SearchSong.fromJson(s)..platform = this;
          proSongList.add(proSong);
        }
      }
    }
    return List.from(proSongList);
  }

  @override
  Future<String?> getPlayUrl(SearchSong song) async {
    if (song.copyrightId == null || song.contentId == null) {
      print("MiGu getPlayUrl: null copyrightId/contentId");
      return null;
    }
    setPlayUrl(song.copyrightId!, song.contentId!, song.resourceType ?? resourceType);
    print("MiGu getPlayUrl: $playUrl");
    // listenSong.do 可能返回 MP3 音频流或 JSON，用 Range 只取前 2 字节判断
    try {
      final resp = await Utils.dio.get<List<int>>(playUrl,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {'Range': 'bytes=0-1'},
            validateStatus: (_) => true,
          ));
      final bytes = resp.data;
      if (bytes == null || bytes.isEmpty) return null;
      final firstChar = String.fromCharCode(bytes[0]);
      print("MiGu getPlayUrl first byte: 0x${bytes[0].toRadixString(16)} ('${firstChar}')");
      if (firstChar == '{' || firstChar == '[') {
        // JSON 响应，取完整数据解析
        final raw = await Utils.getRaw(playUrl);
        if (raw == null) return null;
        try {
          final respMap = jsonDecode(raw) as Map<String, dynamic>;
          print("MiGu getPlayUrl resp(json): $respMap");
          final data = respMap['data'];
          if (data is Map) {
            final url = (data['url'] ?? data['playUrl'])?.toString();
            if (url != null && url.isNotEmpty) return url;
          }
        } catch (e) {
          print("MiGu getPlayUrl parse error: $e");
        }
        return null;
      }
      // 音频流（ID3 头 I/0xFF 等），URL 本身就是播放地址
      print("MiGu getPlayUrl: audio stream detected, using URL directly");
      return playUrl;
    } catch (e) {
      print("MiGu getPlayUrl request failed: $e");
      return null;
    }
  }

  @override
  Future<String?> getLyric(SearchSong song) async {
    if (song.copyrightId == null) return null;
    final map = await Utils.getJson(
        "https://music.migu.cn/v3/api/music/audioPlayer/getLyric?copyrightId=${song.copyrightId}");
    if (map == null) return null;
    try {
      final info = map['info'];
      if (info is Map) return info['lyric']?.toString();
    } catch (e) {
      print("MiGu getLyric error: $e");
    }
    return null;
  }

  @override
  String? getSongPic(SearchSong song, {String? size}) {
    if (song.imgItems == null || song.imgItems!.isEmpty) return null;
    for (final item in song.imgItems!) {
      if (item is Map) {
        if (size == null || item['imgSizeType'] == size) {
          final img = item['img'];
          if (img != null) return img.toString();
        }
      }
    }
    return song.imgItems!.first['img']?.toString();
  }

  MiGu setLyricUrl(String copyrightId) {
    this.lyricUrl =
        "music.migu.cn/v3/api/music/audioPlayer/getLyric?copyrightId=${copyrightId}";
    return this;
  }

  MiGu setSongPicUrl(String songId) {
    this.songPicUrl =
        "music.migu.cn/v3/api/music/audioPlayer/getSongPic?songId=${songId}";
    return this;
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
