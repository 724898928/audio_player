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

  Songlist._iniernal() {
    Future.delayed(Duration.zero, () async {
      final dbSongs = await _dbHelper.getSongs();
      if (dbSongs.isNotEmpty && proPlaySongList.isEmpty) {
        proPlaySongList = dbSongs;
        PlayUtils.setList2Player(
            songs: proPlaySongList.map((e) => e.url ?? "").toList());
        notifyListeners();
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
    var idx = url.isNotEmpty
        ? proPlaySongList.indexWhere((e) => e.url == url)
        : proPlaySongList.indexOf(item);
    if (idx >= 0) {
      // 已存在：若这次拿到了真实地址，则原地更新（旧条目 URL 可能为空）
      final existing = proPlaySongList[idx];
      var changed = false;
      if (url.isNotEmpty && existing.url != url) {
        existing.setUrl(url);
        PlayUtils.updateSong(idx: idx, url: url);
        Future.delayed(Duration.zero, () async {
          await _dbHelper.upsertSong(existing);
        });
        changed = true;
      }
      if ((existing.lyrics == null || existing.lyrics!.isEmpty) &&
          item.lyrics != null &&
          item.lyrics!.isNotEmpty) {
        existing.setLyrics(item.lyrics);
        Future.delayed(Duration.zero, () async {
          await _dbHelper.updateSongByUrl(existing);
        });
        changed = true;
      }
      if (changed) notifyListeners();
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

  Future<void> toggleFavorite(ProSong item) async {
    final idx = proPlaySongList.indexOf(item);
    final song = idx >= 0 ? proPlaySongList[idx] : item;
    song.isFavorite = !(song.isFavorite ?? false);
    await _dbHelper.upsertSong(song);
    notifyListeners();
  }

  Future<void> updateLyricsForUrl(String url, List<dynamic>? lyrics) async {
    if (lyrics == null || lyrics.isEmpty) return;
    final idx = proPlaySongList.indexWhere((e) => e.url == url);
    if (idx < 0) return;
    final song = proPlaySongList[idx];
    final oldLyrics = song.lyrics;
    if (oldLyrics != null &&
        oldLyrics.isNotEmpty &&
        oldLyrics.first.toString() == lyrics.first.toString()) {
      return;
    }
    song.setLyrics(lyrics);
    await _dbHelper.updateSongByUrl(song);
    notifyListeners();
  }

  Future<void> updateMetadataForUrl(String url, ProSong item) async {
    final idx = proPlaySongList.indexWhere((e) => e.url == url);
    if (idx < 0) return;
    final existing = proPlaySongList[idx];
    var changed = false;

    final title = item.title?.trim();
    final existingTitle = existing.title?.trim();
    if (title != null &&
        title.isNotEmpty &&
        title != existingTitle &&
        (title.toLowerCase() != 'unknown' ||
            existingTitle == null ||
            existingTitle.isEmpty)) {
      existing.title = title;
      changed = true;
    }

    final artist = item.artist?.trim();
    final existingArtist = existing.artist?.trim();
    if (artist != null &&
        artist.isNotEmpty &&
        artist != existingArtist &&
        (artist.toLowerCase() != 'unknown' ||
            existingArtist == null ||
            existingArtist.isEmpty)) {
      existing.artist = artist;
      changed = true;
    }

    if (!changed) return;
    await _dbHelper.updateSongByUrl(existing);
    notifyListeners();
  }

  Future<void> remove(ProSong item) async {
    var idx = proPlaySongList.indexOf(item);
    if (idx < 0) return;
    proPlaySongList.removeAt(idx);
    await PlayUtils.removeSong(idx);
    await _dbHelper.delSong(item);
    notifyListeners();
  }
}
