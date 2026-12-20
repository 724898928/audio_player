import 'dart:collection';
import 'dart:convert';
import 'package:audio_player/src/lee/common/Utils.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:audio_player/src/lee/model/SongList.dart';
import 'package:flutter/painting.dart';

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

  Future<dynamic> updateCurrentInfo(int index) async {
    if (index < 0 || index >= songList.proPlaySongList.length) return;
    final song = songList.proPlaySongList[index];
    if (_songInfoIndex == index && identical(current_song, song)) return;
    _songInfoIndex = index;
    this.currentIndex = index;
    current_song = song;
    final token = ++_lyricLoadToken;
    final lyr = song.lyrics;
    String? lrcUrl;
    if (lyr != null &&
        lyr.isNotEmpty &&
        lyr.first != null &&
        lyr.first.toString().isNotEmpty) {
      lrcUrl = lyr.first.toString();
    }
    if (lrcUrl != null) {
      this.currentlrcUrl = lrcUrl;
      this.lyrics = null;
      _loadLyrics(lrcUrl, token);
    } else {
      this.currentlrcUrl = null;
      this.lyrics = null;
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
