import 'dart:collection';
import 'dart:convert';

import 'package:audio_player/src/lee/model/BasePlatform.dart';
import 'package:audio_player/src/lee/model/SongList.dart';
import 'package:flutter/material.dart';

class Lyric {
  // final int time;
  final String text;
  final String? translation; // 双语歌词支持

//  Lyric({required this.time, required this.text, this.translation});
  Lyric({required this.text, this.translation});
  @override
  String toString() {
    //  return "time:$time, text:$text, translation:$translation";
    return "{text:$text, translation:$translation}";
  }
}

class LyricParser {
  static String filterSpecialChars(String input) {
    // 保留字母、数字、中文、空格及常用标点（根据需求调整）
    RegExp regExp = RegExp(r'^\w\s\u4e00-\u9fa5，。！？、‘’“”《》【】（）');
    return input.replaceAll(regExp, '');
  }

  static final RegExp _timeTagRegex = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
    caseSensitive: false,
  );

  static final RegExp _offsetRegex = RegExp(
    r'^\[offset:([+-]?\d+)\]$',
    caseSensitive: false,
  );

  static int _fractionToMilliseconds(String? fraction) {
    if (fraction == null || fraction.isEmpty) return 0;
    final value = int.tryParse(fraction) ?? 0;
    if (fraction.length == 1) return value * 100;
    if (fraction.length == 2) return value * 10;
    return int.parse(fraction.substring(0, 3));
  }

  static LinkedHashMap<int, List<Lyric>> parse(String lrcContent) {
    final LinkedHashMap<int, List<Lyric>> linkedHashMap = LinkedHashMap();
    if (lrcContent.isEmpty) {
      return linkedHashMap;
    }
    var content = lrcContent;
    if (content.startsWith('\uFEFF')) {
      content = content.substring(1);
    }
    content = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    var offsetMs = 0;
    final lines = content.split('\n');
    for (var rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final offsetMatch = _offsetRegex.firstMatch(line);
      if (offsetMatch != null) {
        offsetMs = int.tryParse(offsetMatch.group(1) ?? '0') ?? 0;
        continue;
      }
      final matches = _timeTagRegex.allMatches(line).toList();
      if (matches.isEmpty) continue;
      var text = line.substring(matches.last.end).trim();
      String? translation;
      final slashIndex = text.indexOf('/');
      if (slashIndex >= 0) {
        translation = text.substring(slashIndex + 1).trim();
        text = text.substring(0, slashIndex).trim();
      }
      final lyric = Lyric(
        text: text,
        translation:
            translation == null || translation.isEmpty ? null : translation,
      );
      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '0') ?? 0;
        final seconds = int.tryParse(match.group(2) ?? '0') ?? 0;
        var time = (minutes * 60 + seconds) * 1000 +
            _fractionToMilliseconds(match.group(3)) +
            offsetMs;
        if (time < 0) time = 0;
        final bucket = time ~/ 500;
        final list = linkedHashMap.putIfAbsent(bucket, () => []);
        if (list.isEmpty || list.last.text != lyric.text) {
          list.add(lyric);
        }
      }
    }
    final sorted = LinkedHashMap<int, List<Lyric>>();
    final keys = linkedHashMap.keys.toList()..sort();
    for (final key in keys) {
      sorted[key] = linkedHashMap[key]!;
    }
    return sorted;
  }

  static void parseMetadata(String line) {
    if (line.startsWith('[') && line.contains(':')) {
      final metadata = line.substring(1, line.indexOf(']'));
      final splitIndex = metadata.indexOf(':');
      if (splitIndex != -1) {
        final key = metadata.substring(0, splitIndex).trim().toLowerCase();
        final value = metadata.substring(splitIndex + 1).trim();
        // 可存储到单独的 metadata map
        print('Metadata: $key = $value');
      }
    }
  }
}

abstract class BaseSong {
  dynamic decodeMate(dynamic);
  dynamic dealSongMate(dynamic);
  Widget getWidget(BuildContext ctx, dynamic);
}

// 要播放的歌
class ProSong implements BaseSong {
  String? id;
  String? title;
  String? artist;
  final String? album;
  final List<dynamic>? imgItems;
  List<dynamic>? lyrics;
  late String? url;
  final String? year;
  final String? track;
  final String? genre;
  late bool? isFavorite;

  ProSong(
      {required this.id,
      required this.title,
      required this.artist,
      required this.album,
      required this.imgItems,
      required this.year,
      required this.track,
      required this.genre,
      required this.lyrics,
      required this.url,
      this.isFavorite = false});

  static List<dynamic>? _parseList(dynamic value) {
    if (value == null) return null;
    if (value is List) return List<dynamic>.from(value);
    final raw = value.toString().trim();
    if (raw.isEmpty || raw == 'null') return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded;
      if (decoded == null) return null;
      return [decoded];
    } catch (_) {
      return [raw];
    }
  }

  static bool _parseFavorite(dynamic value) {
    if (value == true) return true;
    if (value == null) return false;
    if (value is num) return value != 0;
    final raw = value.toString().trim().toLowerCase();
    return raw == '1' || raw == 'true';
  }

  static String? _cleanText(dynamic value) {
    if (value == null) return null;
    final text = value.toString().replaceAll('\u0000', '').trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return null;
    return text;
  }

  static String? _cleanMetaText(dynamic value) {
    final text = _cleanText(value);
    if (text == null) return null;
    final lower = text.toLowerCase();
    if (lower == 'unknown' ||
        lower == 'unknown year' ||
        lower == 'unknown track' ||
        lower == 'unknown genre' ||
        lower == '未知' ||
        lower == '未知歌手' ||
        lower == '未知专辑' ||
        lower == '未知年份' ||
        lower == '未知曲目' ||
        lower == '未知流派') {
      return null;
    }
    return text;
  }

  factory ProSong.fromJson(Map<String, dynamic> json, {String? path}) {
    return ProSong(
      id: _cleanText(json['id']),
      title: _cleanText(json['title']),
      artist: _cleanMetaText(json['artist']) ?? '未知歌手',
      album: _cleanMetaText(json['album']) ?? '未知专辑',
      imgItems: _parseList(json['imgItems']),
      year: _cleanMetaText(json['year']),
      track: _cleanMetaText(json['track']),
      genre: _cleanMetaText(json['genre']),
      lyrics: _parseList(json['lyrics']),
      url: _cleanText(json['url']) ?? path,
      isFavorite: _parseFavorite(json['isFavorite']),
    );
  }

  void setUrl(String url) {
    this.url = url;
  }

  void setLyrics(List<dynamic>? lyrics) {
    this.lyrics = lyrics;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': this.id ?? "",
      'title': this.title ?? "",
      'artist': this.artist ?? "",
      'album': this.album ?? "",
      'imgItems': this.imgItems ?? "",
      'year': this.year ?? "",
      'track': this.track ?? "",
      'genre': this.genre ?? "",
      'lyrics': this.lyrics ?? "",
      'url': this.url ?? "",
      'isFavorite': this.isFavorite ?? false,
    };
  }

  Map<String, dynamic> toSqlMap() {
    return {
      'id': this.id,
      'title': this.title,
      'artist': this.artist,
      'album': this.album,
      'imgItems': jsonEncode(this.imgItems),
      'year': this.year,
      'track': this.track,
      'genre': this.genre,
      'lyrics': jsonEncode(this.lyrics),
      'url': this.url,
      'isFavorite': this.isFavorite! ? 1 : 0,
    };
  }

  @override
  String toString() {
    return toMap().toString();
  }

  @override
  // TODO: implement hashCode
  int get hashCode {
    return id.hashCode +
        title.hashCode +
        artist.hashCode +
        album.hashCode +
        url.hashCode;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ProSong &&
        other.id == id &&
        other.title == title &&
        other.artist == artist &&
        other.album == album;
  }

  @override
  dealSongMate(dynamic) {
    // TODO: implement dealSongMate
    throw UnimplementedError();
  }

  @override
  decodeMate(dynamic) {
    // TODO: implement decodeMate
    throw UnimplementedError();
  }

  @override
  Widget getWidget(BuildContext ctx, dynamic) {
    // TODO: implement getWidget
    throw UnimplementedError();
  }
}

// 搜索到的歌
class SearchSong implements BaseSong {
  late bool? selected = false;
  final String? id;
  final String? name;
  final String? resourceType;
  final String? contentId;
  final String? copyrightId;
  final List<dynamic>? singers;
  final List<dynamic>? albums;
  final List<dynamic>? tags;
  final String? lyricUrl;
  final List<dynamic>? imgItems;
  final List<dynamic>? televisionNames;
  final List<dynamic>? tones;
  final List<dynamic>? relatedSongs;
  final String? toneControl;
  final List<dynamic>? rateFormats;
  final List<dynamic>? newRateFormats;
  final String? songType;
  final String? isInDAlbum;
  final String? digitalColumnId;
  final String? mrcurl;
  final String? songDescs;
  final String? invalidateDate;
  final String? isInSalesPeriod;
  final String? dalbumId;
  final String? isInSideDalbum;
  final String? vipType;
  final String? chargeAuditions;
  final String? scopeOfcopyright;
  // 平台特有标识
  final String? hash; // 酷狗
  final String? rid; // 酷我
  final String? songId; // 网易云 / 咪咕
  final int? duration; // 时长（秒）
  // 来源平台：由各平台实现注入
  BasePlatform? platform;
  late ProSong? proSong;

  set setSelected(bool value) {
    print("setSelected value: $value");
    this.selected = value;
  }

  get isSelected => this.selected;

  SearchSong({
    this.selected = false,
    this.id,
    this.name,
    this.resourceType,
    this.contentId,
    this.copyrightId,
    this.singers,
    this.albums,
    this.tags,
    this.lyricUrl,
    this.imgItems,
    this.televisionNames,
    this.tones,
    this.relatedSongs,
    this.toneControl,
    this.rateFormats,
    this.newRateFormats,
    this.songType,
    this.isInDAlbum,
    this.digitalColumnId,
    this.mrcurl,
    this.songDescs,
    this.invalidateDate,
    this.isInSalesPeriod,
    this.dalbumId,
    this.isInSideDalbum,
    this.vipType,
    this.chargeAuditions,
    this.scopeOfcopyright,
    this.hash,
    this.rid,
    this.songId,
    this.duration,
    this.platform,
  }) {
    proSong = ProSong(
      id: id,
      title: name,
      artist: singers?.isNotEmpty == true
          ? singers!.last['name']?.toString()
          : null,
      album:
          albums?.isNotEmpty == true ? albums!.last['name']?.toString() : null,
      lyrics: [lyricUrl],
      url: null,
      imgItems: imgItems,
      year: '未知年份',
      track: '未知曲目',
      genre: '未知流派',
    );
  }

  factory SearchSong.fromJson(Map<String, dynamic> json) {
    return SearchSong(
        selected: false,
        id: json['id']?.toString(),
        name: json['name']?.toString(),
        resourceType: json['resourceType']?.toString(),
        contentId: json['contentId']?.toString(),
        copyrightId: json['copyrightId']?.toString(),
        singers: json['singers'],
        albums: json['albums'],
        tags: json['tags'],
        lyricUrl: json['lyricUrl']?.toString(),
        imgItems: json['imgItems'],
        televisionNames: json['televisionNames'],
        tones: json['tones'],
        relatedSongs: json['relatedSongs'],
        toneControl: json['toneControl']?.toString(),
        rateFormats: json['rateFormats'],
        newRateFormats: json['newRateFormats'],
        songType: json['songType']?.toString(),
        isInDAlbum: json['isInDAlbum']?.toString(),
        digitalColumnId: json['digitalColumnId']?.toString(),
        mrcurl: json['mrcurl']?.toString(),
        songDescs: json['songDescs']?.toString(),
        invalidateDate: json['invalidateDate']?.toString(),
        isInSalesPeriod: json['isInSalesPeriod']?.toString(),
        dalbumId: json['dalbumId']?.toString(),
        isInSideDalbum: json['isInSideDalbum']?.toString(),
        vipType: json['vipType']?.toString(),
        chargeAuditions: json['chargeAuditions']?.toString(),
        scopeOfcopyright: json['scopeOfcopyright']?.toString(),
        hash: json['hash']?.toString(),
        rid: json['rid']?.toString(),
        songId: json['songId']?.toString() ?? json['id']?.toString(),
        duration: int.tryParse(json['duration']?.toString() ?? ''));
  }

  /// 解析真实播放地址并加入播放列表，返回索引（-1 表示解析失败，不入列表）。
  Future<int> getPlaySong() async {
    final url = platform == null ? null : await platform!.getPlayUrl(this);
    if (url == null || url.isEmpty) {
      return -1;
    }
    proSong!.setUrl(url);
    return Songlist.getInstance().add(proSong!);
  }

  /// 获取歌词（LRC 文本）。
  Future<String?> getLyric() async {
    return platform?.getLyric(this);
  }

  /// 获取封面图。
  String? getSongPic({String? size}) {
    return platform?.getSongPic(this, size: size);
  }

  void removeSong() {
    // var playUrl =
    //     "https://app.pd.nf.migu.cn/MIGUM2.0/v1.0/content/sub/listenSong.do?toneFlag=E&netType=00&userId=15548614588710179085069&ua=Android_migu&version=5.1&copyrightId=${copyrightId}&contentId=${contentId}&resourceType=${resourceType}&channel=0";
    var song = Songlist.getInstance();
    song.remove(proSong!);
  }

  @override
  dealSongMate(dynamic) {
    // TODO: implement dealSongMate
    throw UnimplementedError();
  }

  @override
  decodeMate(dynamic) {
    // TODO: implement decodeMate
    throw UnimplementedError();
  }

  @override
  Widget getWidget(BuildContext ctx, dynamic) {
    // TODO: implement getWidget
    throw UnimplementedError();
  }
}
/**
 * {
    "code": "000000",
    "info": "成功",
    "songResultData": {
        "totalCount": "4",
        "correct": [],
        "resultType": "2",
        "isFromCache": "0",
        "result": [
            {
                "id": "1139530271",
                "resourceType": "2",
                "contentId": "600929000001147576",
                "copyrightId": "69058500013",
                "name": "苹果香",
                "highlightStr": [
                    "苹果香"
                ],
                "singers": [
                    {
                        "id": "1106631212",
                        "name": "狼戈"
                    }
                ],
                "albums": [
                    {
                        "id": "1140924893",
                        "name": "苹果香",
                        "type": "1"
                    }
                ],
                "tags": [
                    "怀旧",
                    "原创",
                    "夜晚",
                    "录音室版",
                    "累积播放10w至999999",
                    "每周新增评论top10",
                    "累积收藏1000至9999",
                    "流行",
                    "国语",
                    "原创单曲",
                    "每日播放5000至1w"
                ],
                "lyricUrl": "https://d.musicapp.migu.cn/data/oss/resource/00/48/sm/e85ab54dd6f1400fa05aedf2f851c168",
                "trcUrl": "",
                "imgItems": [
                    {
                        "imgSizeType": "01",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/49/1v/c5df1760e73c4b3ea19355fea060f662.webp"
                    },
                    {
                        "imgSizeType": "02",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/49/1v/7fcc8ecf1e474d3daa0cb3de5b046e60.webp"
                    },
                    {
                        "imgSizeType": "03",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/49/1v/0630e1a4e39745908d7f6c2a913c1809.webp"
                    }
                ],
                "televisionNames": [
                    ""
                ],
                "tones": [
                    {
                        "id": "600929000001147574",
                        "copyrightId": "69058500013",
                        "price": "0",
                        "expireDate": "2025-10-18"
                    }
                ],
                "relatedSongs": [
                    {
                        "resourceType": "E",
                        "resourceTypeName": "无损",
                        "copyrightId": "69058500013",
                        "productId": "600929000001147576"
                    },
                    {
                        "resourceType": "1",
                        "resourceTypeName": "振铃",
                        "copyrightId": "69058500013",
                        "productId": "600929000001147575"
                    },
                    {
                        "resourceType": "0",
                        "resourceTypeName": "彩铃",
                        "copyrightId": "69058500013",
                        "productId": "600929000001147574"
                    },
                    {
                        "resourceType": "3",
                        "resourceTypeName": "随身听",
                        "copyrightId": "69058500013",
                        "productId": "600929000001147577"
                    }
                ],
                "toneControl": "111100",
                "rateFormats": [
                    {
                        "resourceType": "3",
                        "formatType": "LQ",
                        "format": "000019",
                        "size": "1807756",
                        "fileType": "mp3",
                        "price": "0"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "3615140",
                        "fileType": "mp3",
                        "price": "0"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "9037533",
                        "fileType": "mp3",
                        "price": "0"
                    },
                    {
                        "resourceType": "E",
                        "formatType": "SQ",
                        "format": "011002",
                        "size": "24545919",
                        "price": "0",
                        "androidFileType": "flac",
                        "iosFileType": "m4a",
                        "iosSize": "25025920",
                        "androidSize": "24545919",
                        "iosFormat": "011003",
                        "androidFormat": "011002",
                        "iosAccuracyLevel": "16bit",
                        "androidAccuracyLevel": "16bit"
                    }
                ],
                "newRateFormats": [
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "3615140",
                        "fileType": "mp3",
                        "price": "0"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "9037533",
                        "fileType": "mp3",
                        "price": "0"
                    },
                    {
                        "resourceType": "E",
                        "formatType": "SQ",
                        "format": "011002",
                        "size": "24545919",
                        "price": "0",
                        "androidFileType": "flac",
                        "iosFileType": "m4a",
                        "iosSize": "25025920",
                        "androidSize": "24545919",
                        "iosFormat": "011003",
                        "androidFormat": "011002",
                        "iosAccuracyLevel": "16bit",
                        "androidAccuracyLevel": "16bit"
                    }
                ],
                "songType": "",
                "isInDAlbum": "0",
                "copyright": "1",
                "digitalColumnId": "",
                "mrcurl": "https://d.musicapp.migu.cn/data/oss/resource/00/48/rj/2e2b4b1bc5384b4cbe9f6da8dfb1ae78",
                "songDescs": "",
                "invalidateDate": "2025-10-18",
                "isInSalesPeriod": "0",
                "dalbumId": "",
                "isInSideDalbum": "0",
                "vipType": "",
                "chargeAuditions": "0",
                "scopeOfcopyright": "01"
            },
            {
                "id": "1140727688",
                "resourceType": "2",
                "contentId": "600929000000637747",
                "copyrightId": "63250300290",
                "name": "苹果香（黑大婶版）",
                "highlightStr": [
                    "苹果香"
                ],
                "singers": [
                    {
                        "id": "1140727685",
                        "name": "黑大婶回乡带娃"
                    }
                ],
                "albums": [
                    {
                        "id": "1140727686",
                        "name": "苹果香（黑大婶版）",
                        "type": "1"
                    }
                ],
                "tags": [
                    "流行",
                    "国语",
                    "每日播放1000至4999",
                    "录音室版",
                    "怀旧",
                    "驾车",
                    "累积播放10w至999999",
                    "累积收藏1000至9999"
                ],
                "lyricUrl": "https://d.musicapp.migu.cn/data/oss/resource/00/44/mv/7e5556087c0d439c9b32f7b3fe0e48b9",
                "trcUrl": "",
                "imgItems": [
                    {
                        "imgSizeType": "01",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/42/u0/6887a78bb7a949fdaf0154ce65239e71.webp"
                    },
                    {
                        "imgSizeType": "02",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/42/u0/45811096df9749e0b24f68ec408d577e.webp"
                    },
                    {
                        "imgSizeType": "03",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/42/u0/b6db10f80ae242b186247d3f4fb5f5a7.webp"
                    }
                ],
                "televisionNames": [
                    ""
                ],
                "tones": [
                    {
                        "id": "600929000000637745",
                        "copyrightId": "63250300290",
                        "price": "200",
                        "expireDate": "2026-07-16"
                    }
                ],
                "relatedSongs": [
                    {
                        "resourceType": "1",
                        "resourceTypeName": "振铃",
                        "copyrightId": "63250300290",
                        "productId": "600929000000637746"
                    },
                    {
                        "resourceType": "0",
                        "resourceTypeName": "彩铃",
                        "copyrightId": "63250300290",
                        "productId": "600929000000637745"
                    },
                    {
                        "resourceType": "3",
                        "resourceTypeName": "随身听",
                        "copyrightId": "63250300290",
                        "productId": "600929000000637748"
                    }
                ],
                "toneControl": "110000",
                "rateFormats": [
                    {
                        "resourceType": "3",
                        "formatType": "LQ",
                        "format": "000019",
                        "size": "170818",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "341264",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "852846",
                        "fileType": "mp3",
                        "price": "200"
                    }
                ],
                "newRateFormats": [
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "341264",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "852846",
                        "fileType": "mp3",
                        "price": "200"
                    }
                ],
                "songType": "",
                "isInDAlbum": "0",
                "copyright": "1",
                "digitalColumnId": "",
                "mrcurl": "https://d.musicapp.migu.cn/data/oss/resource/00/44/mv/de4c41ec8cb642dda6fd126819ec1c04",
                "songDescs": "",
                "invalidateDate": "2026-07-16",
                "isInSalesPeriod": "0",
                "dalbumId": "",
                "isInSideDalbum": "0",
                "vipType": "",
                "chargeAuditions": "0",
                "scopeOfcopyright": "01"
            },
            {
                "id": "1141005234",
                "resourceType": "2",
                "contentId": "600929000001871528",
                "copyrightId": "69045701290",
                "name": "搞笑版苹果香了",
                "highlightStr": [
                    "苹果香"
                ],
                "singers": [
                    {
                        "id": "1001950867",
                        "name": "小泳"
                    }
                ],
                "tags": [
                    "流行",
                    "国语"
                ],
                "lyricUrl": "https://d.musicapp.migu.cn/data/oss/resource/00/4a/vt/f2cc6c14bc944d648f39009e91fcf758",
                "trcUrl": "",
                "imgItems": [
                    {
                        "imgSizeType": "01",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/47/90/d70e4f5472d64f99a5a826b8478a9b32.webp"
                    },
                    {
                        "imgSizeType": "02",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/47/90/f5fc4661c63c4206be631d3b82d3b86d.webp"
                    },
                    {
                        "imgSizeType": "03",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/47/90/e959bd5195804520b0a88c5e86863f7f.webp"
                    }
                ],
                "televisionNames": [
                    ""
                ],
                "tones": [
                    {
                        "id": "600929000001871526",
                        "copyrightId": "69045701290",
                        "price": "200",
                        "expireDate": "2026-09-28"
                    }
                ],
                "relatedSongs": [
                    {
                        "resourceType": "1",
                        "resourceTypeName": "振铃",
                        "copyrightId": "69045701290",
                        "productId": "600929000001871527"
                    },
                    {
                        "resourceType": "0",
                        "resourceTypeName": "彩铃",
                        "copyrightId": "69045701290",
                        "productId": "600929000001871526"
                    },
                    {
                        "resourceType": "3",
                        "resourceTypeName": "随身听",
                        "copyrightId": "69045701290",
                        "productId": "600929000001871529"
                    }
                ],
                "toneControl": "110000",
                "rateFormats": [
                    {
                        "resourceType": "3",
                        "formatType": "LQ",
                        "format": "000019",
                        "size": "253156",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "505940",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "1264536",
                        "fileType": "mp3",
                        "price": "200"
                    }
                ],
                "newRateFormats": [
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "505940",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "1264536",
                        "fileType": "mp3",
                        "price": "200"
                    }
                ],
                "songType": "",
                "isInDAlbum": "0",
                "copyright": "1",
                "digitalColumnId": "",
                "mrcurl": "",
                "songDescs": "",
                "invalidateDate": "2026-09-28",
                "isInSalesPeriod": "0",
                "dalbumId": "",
                "isInSideDalbum": "0",
                "vipType": "",
                "chargeAuditions": "0",
                "scopeOfcopyright": "01"
            },
            {
                "id": "1004383818",
                "resourceType": "2",
                "contentId": "600908000003370340",
                "copyrightId": "60073231456",
                "name": "青苹果香气",
                "highlightStr": [
                    "苹果香"
                ],
                "singers": [
                    {
                        "id": "1004386236",
                        "name": "Rabbit Hole"
                    }
                ],
                "albums": [
                    {
                        "id": "1004446902",
                        "name": "Rabbit Hole The 1st",
                        "type": "1"
                    }
                ],
                "tags": [
                    "录音室版",
                    "韩语",
                    "流行",
                    "爱情",
                    "驾车",
                    "幸福"
                ],
                "lyricUrl": "https://d.musicapp.migu.cn/data/oss/resource/00/2j/ap/vb",
                "trcUrl": "",
                "imgItems": [
                    {
                        "imgSizeType": "01",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/2t/pp/8b00116d23674f638cf9274a395e2638.webp"
                    },
                    {
                        "imgSizeType": "02",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/2t/pp/016b79d453c445df87e8575a8d555091.webp"
                    },
                    {
                        "imgSizeType": "03",
                        "img": "https://d.musicapp.migu.cn/data/oss/resource/00/2t/pp/031e4d71221d49d799cbb3d5c3bb48e6.webp"
                    }
                ],
                "televisionNames": [
                    ""
                ],
                "tones": [
                    {
                        "id": "600908000003370338",
                        "copyrightId": "60073231456",
                        "price": "200",
                        "expireDate": "2026-09-30"
                    }
                ],
                "relatedSongs": [
                    {
                        "resourceType": "E",
                        "resourceTypeName": "无损",
                        "copyrightId": "60073231456",
                        "productId": "600908000003370340"
                    },
                    {
                        "resourceType": "1",
                        "resourceTypeName": "振铃",
                        "copyrightId": "60073231456",
                        "productId": "600908000003370339"
                    },
                    {
                        "resourceType": "0",
                        "resourceTypeName": "彩铃",
                        "copyrightId": "60073231456",
                        "productId": "600908000003370338"
                    },
                    {
                        "resourceType": "3",
                        "resourceTypeName": "随身听",
                        "copyrightId": "60073231456",
                        "productId": "600908000003370341"
                    }
                ],
                "toneControl": "111100",
                "rateFormats": [
                    {
                        "resourceType": "3",
                        "formatType": "LQ",
                        "format": "000019",
                        "size": "1997928",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "3999494",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "9992402",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "E",
                        "formatType": "SQ",
                        "format": "011002",
                        "size": "30795403",
                        "price": "200",
                        "androidFileType": "flac",
                        "iosFileType": "m4a",
                        "iosSize": "31058924",
                        "androidSize": "30795403",
                        "iosFormat": "011003",
                        "androidFormat": "011002",
                        "iosAccuracyLevel": "16bit",
                        "androidAccuracyLevel": "16bit"
                    }
                ],
                "newRateFormats": [
                    {
                        "resourceType": "2",
                        "formatType": "PQ",
                        "format": "020007",
                        "size": "3999494",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "2",
                        "formatType": "HQ",
                        "format": "020010",
                        "size": "9992402",
                        "fileType": "mp3",
                        "price": "200"
                    },
                    {
                        "resourceType": "E",
                        "formatType": "SQ",
                        "format": "011002",
                        "size": "30795403",
                        "price": "200",
                        "androidFileType": "flac",
                        "iosFileType": "m4a",
                        "iosSize": "31058924",
                        "androidSize": "30795403",
                        "iosFormat": "011003",
                        "androidFormat": "011002",
                        "iosAccuracyLevel": "16bit",
                        "androidAccuracyLevel": "16bit"
                    }
                ],
                "songType": "",
                "isInDAlbum": "0",
                "copyright": "1",
                "digitalColumnId": "",
                "mrcurl": "",
                "songDescs": "",
                "songAliasName": "풋사과 향기",
                "translateName": "",
                "invalidateDate": "2026-09-30",
                "isInSalesPeriod": "0",
                "dalbumId": "",
                "isInSideDalbum": "0",
                "vipType": "",
                "chargeAuditions": "0",
                "scopeOfcopyright": "01"
            }
        ],
        "tipStatus": "0"
    },
    "bestShowResultData": {
        "total": "0"
    },
    "liveConcertResultData": {},
    "bestShowResultToneData": {}
}
 * 
 */
