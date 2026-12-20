import 'package:audio_player/src/lee/common/PlayUtils.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../common/DatabaseHelper.dart';

// the list to play
class Songlist extends ChangeNotifier {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  // 私有构造函数
   List<ProSong> proPlaySongList = [];

  Songlist._iniernal(){
    Future.delayed(Duration.zero,()async{
      final dbSongs = await _dbHelper.getSongs();
      if (dbSongs.isNotEmpty && proPlaySongList.isEmpty) {
        proPlaySongList = dbSongs;
        PlayUtils.setList2Player(songs: proPlaySongList.map((e) => e.url ?? "").toList());
      }
    });
  }

  static Songlist _singleton = Songlist._iniernal();

  factory Songlist() => _singleton;

  static Songlist getInstance() {
    _singleton ??= Songlist._iniernal();
    return _singleton;
  }


  int add(ProSong item) {
    final url = item.url ?? "";
    final idx = proPlaySongList.indexOf(item);
    if (idx >= 0) {
      // 已存在：若这次拿到了真实地址，则原地更新（旧条目 URL 可能为空）
      final existing = proPlaySongList[idx];
      if (url.isNotEmpty && existing.url != url) {
        existing.setUrl(url);
        PlayUtils.updateSong(idx: idx, url: url);
        Future.delayed(Duration.zero, () async {
          await _dbHelper.upsertSong(existing);
        });
        notifyListeners();
      }
      return idx;
    }
    if (url.isEmpty) {
      // 没有真实播放地址的歌曲不入库、不入播放列表
      return -1;
    }
    proPlaySongList.add(item);
    PlayUtils.addSongList(songs: [url]);
    Future.delayed(Duration.zero, () async {
      await _dbHelper.addSong(item);
    });
    notifyListeners();
    return proPlaySongList.length - 1;
  }

  Future<void> addSongs(List<ProSong> items) async {
    if (!proPlaySongList.contains(items)) {
      proPlaySongList.addAll(items);
      PlayUtils.addSongList(songs: items.map((e) => e.url ?? "").toList());
      await _dbHelper.batchInsert(items);
      print("proPlaySongList :$proPlaySongList");
      notifyListeners();
    }
  }

  Future<void> remove(ProSong item) async{
    var idx = proPlaySongList.indexOf(item);
    if (idx < 0) return;
    proPlaySongList.removeAt(idx);
   await PlayUtils.removeSong(idx);
   await _dbHelper.delSong(item);
    notifyListeners();
  }

}
