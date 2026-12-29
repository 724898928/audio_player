import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:audio_player/src/lee/common/LyricDownloader.dart';
import 'package:audio_player/src/lee/common/Utils.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:audio_player/src/lee/model/SongList.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import 'PlayUtils.dart';

class PlayStatus {
  PlayStatus._init();
  static final PlayStatus _instance = PlayStatus._init();
  factory PlayStatus() => _instance;
  static Songlist songList = Songlist.getInstance();

  bool isPlaying = false;
  ProSong? current_song;
  double pross = 0.0; // 当前播放进度
  double volume = 0.0; // 当前音量
  int currentIndex = -1; // 当前播放音乐索引
  //List<String> playList = []; // 播放列表
  int playModeIndex = 0; // 当前播放模式索引
  Duration? playTime = null; // 当前播放时间
  Duration? playTotalTime = null; // 当前播放总时间
  //  double playRate = 1.0; // 当前播放速率
  double playSpeed = 1.0; // 当前播放速度
  LinkedHashMap<int, List<Lyric>>? lyrics = null;
  String? currentlrcUrl = null;

  VoidCallback? callBack;

  int _songInfoIndex = -1;
  int _lyricLoadToken = 0;

  static bool _positionFeedStarted = false;

  static PlayStatus getInstance() {
    if (!_positionFeedStarted) {
      _positionFeedStarted = true;
      // Android 使用定时轮询；桌面端 Rust 主动推送，订阅一次即可
      PlayUtils.startPositionFeed(onPosition: (v) async {
        if (null != v && v.toString().isNotEmpty) {
          var dat = jsonDecode(v);
          final rawPos = dat['pos'].toInt();
          final speed = dat['speed'].toDouble();
          // rodio 的 get_pos() 返回壁钟时间，需乘以 speed 才能得到源时间轴位置
          final sourcePos = (speed > 0 ? rawPos * speed : rawPos).toInt();
          _instance.isPlaying = dat['playing'];
          _instance.playTime = Duration(milliseconds: sourcePos);
          _instance.playTotalTime = Duration(milliseconds: dat['len'].toInt());
          _instance.playSpeed = speed;
          await _instance.updateCurrentInfo(dat['idx'].toInt());
          _instance.playModeIndex = dat['mode'].toInt();
          // len 为 0（尚未开始/加载失败）时进度保持 0，避免 Infinity 导致进度条跳到 100%
          var lenMs = dat['len'].toDouble();
          var temp = lenMs > 0 ? sourcePos / lenMs : 0.0;
          _instance.pross = (temp < 1.0 ? temp : 1.0).clamp(0.0, 1.0);
          if (null != _instance.callBack) {
            _instance.callBack?.call();
          }
        }
      });
    }
    return _instance;
  }

  Future<dynamic> noRight()async{
    return ;
  }

  set setCurrentlrcUrl(String? url) {
    this.currentlrcUrl = url;
  }

  set setLyrics(LinkedHashMap<int, List<Lyric>>? lyrics) {
    this.lyrics = lyrics;
  }

  Future<void> clearLyrics() async{
    _lyricLoadToken++;
    _songInfoIndex = -1;
    this.lyrics = null;
    this.currentlrcUrl = null;
  }

  /// 播放列表发生重排（from -> to）后同步当前曲目索引，避免切歌/重载歌词
  void handleSongMoved(int from, int to) {
    int shift(int idx) {
      if (idx < 0) return idx;
      if (idx == from) return to;
      if (from < idx && idx <= to) return idx - 1;
      if (to <= idx && idx < from) return idx + 1;
      return idx;
    }

    currentIndex = shift(currentIndex);
    _songInfoIndex = shift(_songInfoIndex);
  }

  Future<dynamic> updateCurrentInfo(int index) async {
    if (index < 0 || index >= songList.proPlaySongList.length) return;
    final song = songList.proPlaySongList[index];
    final lyr = song.lyrics;
    String? lrcUrl;
    if (lyr != null &&
        lyr.isNotEmpty &&
        lyr.first != null &&
        lyr.first.toString().isNotEmpty) {
      lrcUrl = lyr.first.toString();
    }
    if (_songInfoIndex == index &&
        identical(current_song, song) &&
        currentlrcUrl == lrcUrl) {
      return;
    }
    _songInfoIndex = index;
    this.currentIndex = index;
    current_song = song;
    final token = ++_lyricLoadToken;
    if (lrcUrl != null) {
      this.currentlrcUrl = lrcUrl;
      this.lyrics = null;
      _loadLyrics(lrcUrl, token);
    } else if (song.url != null &&
        song.url!.isNotEmpty &&
        !song.url!.toLowerCase().startsWith('http://') &&
        !song.url!.toLowerCase().startsWith('https://')) {
      this.currentlrcUrl = null;
      this.lyrics = null;
      _loadLocalLyricsForSong(song, token);
    } else {
      this.currentlrcUrl = null;
      this.lyrics = null;
    }
  }

  String _normalizeLocalLyricName(String name) {
    return name
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^\d{1,3}\s*[-._、．]\s*'), '');
  }

  Future<void> _loadLocalLyricsForSong(ProSong song, int token) async {
    try {
      final url = song.url ?? '';
      if (url.isEmpty) return;
      final audioPath = url.toLowerCase().startsWith('file://')
          ? Uri.parse(url).toFilePath()
          : url;
      final dir = Directory(p.dirname(audioPath));
      final audioBase =
          _normalizeLocalLyricName(p.basenameWithoutExtension(audioPath));
      final title = song.title == null
          ? ''
          : _normalizeLocalLyricName(song.title!);
      String? found;
      if (await dir.exists()) {
        await for (final entity
            in dir.list(recursive: false, followLinks: false)) {
          if (entity is! File) continue;
          if (p.extension(entity.path).toLowerCase() != '.lrc') continue;
          final lrcBase =
              _normalizeLocalLyricName(p.basenameWithoutExtension(entity.path));
          if (lrcBase == audioBase || (title.isNotEmpty && lrcBase == title)) {
            found = entity.path;
            break;
          }
        }
      }
      if (token != _lyricLoadToken) return;
      if (found == null) {
        found = await LyricDownloader.instance.downloadLyricsForSong(song);
        if (token != _lyricLoadToken || found == null) return;
      }
      this.currentlrcUrl = found;
      await _loadLyrics(found, token);
    } catch (e) {
      print("load local lyrics error: ${song.url} -> $e");
    }
  }

  Future<void> _loadLyrics(String url, int token) async {
    try {
      final res = await Utils.getRaw(url);
      if (token != _lyricLoadToken) return;
      this.lyrics = LyricParser.parse(res ?? '');
    } catch (e) {
      if (token != _lyricLoadToken) return;
      this.lyrics = null;
    }
    if (token == _lyricLoadToken) {
      callBack?.call();
    }
  }

  toJson() {
    return {
      "isPlaying": isPlaying,
      "pross": pross,
      "volume": volume,
      "currentIndex": currentIndex,
      "playModeIndex": playModeIndex,
      "playTime": playTime,
      "playTotalTime": playTotalTime,
      "playSpeed": playSpeed
    };
  }
}
