import 'dart:async';

import 'package:audio_player/src/lee/common/PlayStatus.dart';
import 'package:audio_player/src/lee/common/PlayUtils.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../common/DatabaseHelper.dart';
import '../common/SongMetadataService.dart';

// the list to play
class Songlist extends ChangeNotifier {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  // 私有构造函数
  List<ProSong> proPlaySongList = [];
  bool _metadataRefreshStarted = false;
  final Set<String> _enrichingUrls = {};

  Songlist._iniernal() {
    Future.delayed(Duration.zero, () async {
      final dbSongs = await _dbHelper.getSongs();
      if (dbSongs.isNotEmpty && proPlaySongList.isEmpty) {
        proPlaySongList = dbSongs;
        PlayUtils.setList2Player(
            songs: proPlaySongList.map((e) => e.url ?? "").toList());
        notifyListeners();
        unawaited(_refreshLocalMetadata());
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
    final titleMissing = SongMetadataService.isMissingTitle(title);
    final existingTitleMissing =
        SongMetadataService.isMissingTitle(existingTitle);
    if (title != null &&
        title.isNotEmpty &&
        title != existingTitle &&
        (!titleMissing || existingTitleMissing)) {
      existing.title = title;
      changed = true;
    }

    final artist = item.artist?.trim();
    final existingArtist = existing.artist?.trim();
    final artistMissing = SongMetadataService.isMissingArtist(artist);
    final existingArtistMissing =
        SongMetadataService.isMissingArtist(existingArtist);
    if (artist != null &&
        artist.isNotEmpty &&
        artist != existingArtist &&
        (!artistMissing || existingArtistMissing)) {
      existing.artist = artist;
      changed = true;
    }

    if (!changed) return;
    await _dbHelper.updateSongByUrl(existing);
    notifyListeners();
  }

  bool _isLocalFileUrl(String? url) {
    final value = (url ?? '').trim();
    if (value.isEmpty) return false;
    final lower = value.toLowerCase();
    return !lower.startsWith('http://') && !lower.startsWith('https://');
  }

  Future<void> _refreshLocalMetadata() async {
    if (_metadataRefreshStarted) return;
    _metadataRefreshStarted = true;
    final localSongs = proPlaySongList
        .where((song) => _isLocalFileUrl(song.url))
        .toList();
    for (final song in localSongs) {
      await _refreshLocalSongMetadata(song);
      await Future<void>.delayed(Duration.zero);
    }
    for (final song in localSongs) {
      if (!proPlaySongList.contains(song)) continue;
      if (SongMetadataService.isMissingArtist(song.artist)) {
        await enrichMissingArtist(song);
      }
    }
  }

  Future<void> _refreshLocalSongMetadata(ProSong song) async {
    if (!SongMetadataService.isMissingArtist(song.artist) &&
        !SongMetadataService.isMissingTitle(song.title)) {
      return;
    }
    final url = (song.url ?? '').trim();
    if (url.isEmpty) return;
    final refreshed = await SongMetadataService.loadLocalSong(url);
    final idx = proPlaySongList.indexOf(song);
    if (idx < 0) return;
    final target = proPlaySongList[idx];
    var changed = false;

    if (!SongMetadataService.isMissingTitle(refreshed.title) &&
        refreshed.title != target.title) {
      target.title = refreshed.title;
      changed = true;
    } else if (SongMetadataService.isMissingTitle(target.title) &&
        target.title != SongMetadataService.unknownTitleLabel) {
      target.title = SongMetadataService.unknownTitleLabel;
      changed = true;
    }

    if (!SongMetadataService.isMissingArtist(refreshed.artist) &&
        refreshed.artist != target.artist) {
      target.artist = refreshed.artist;
      changed = true;
    } else if (SongMetadataService.isMissingArtist(target.artist) &&
        target.artist != SongMetadataService.unknownArtistLabel) {
      target.artist = SongMetadataService.unknownArtistLabel;
      changed = true;
    }

    if (!changed) return;
    await _dbHelper.updateSongByUrl(target);
    notifyListeners();
  }

  Future<void> enrichMissingArtist(ProSong song) async {
    final url = (song.url ?? '').trim();
    if (url.isEmpty || !_isLocalFileUrl(url)) return;
    if (!SongMetadataService.isMissingArtist(song.artist)) return;
    if (!_enrichingUrls.add(url)) return;
    try {
      final artist = SongMetadataService.cleanMetaText(
          await SongMetadataService.instance.lookupArtist(song));
      if (artist == null) return;
      final idx = proPlaySongList.indexWhere((e) => e.url == url);
      if (idx < 0) return;
      final target = proPlaySongList[idx];
      if (!SongMetadataService.isMissingArtist(target.artist)) return;
      target.artist = artist;
      await _dbHelper.updateSongByUrl(target);
      notifyListeners();
    } finally {
      _enrichingUrls.remove(url);
    }
  }

  Future<void> remove(ProSong item) async {
    var idx = proPlaySongList.indexOf(item);
    if (idx < 0) return;
    proPlaySongList.removeAt(idx);
    await PlayUtils.removeSong(idx);
    await _dbHelper.delSong(item);
    notifyListeners();
  }

  /// 调整播放顺序：将 from 位置的歌曲移动到 to 位置
  Future<void> moveSong(int from, int to) async {
    final length = proPlaySongList.length;
    if (from < 0 || from >= length) return;
    if (to < 0) to = 0;
    if (to >= length) to = length - 1;
    if (from == to) return;

    final song = proPlaySongList.removeAt(from);
    proPlaySongList.insert(to, song);
    PlayStatus.getInstance().handleSongMoved(from, to);
    notifyListeners();

    await PlayUtils.setList2Player(
        songs: proPlaySongList.map((e) => e.url ?? "").toList());
    await _dbHelper.updateOrder(proPlaySongList);
  }

  /// 置顶：将 index 位置的歌曲移动到列表首位
  Future<void> pinToTop(int index) => moveSong(index, 0);
}
