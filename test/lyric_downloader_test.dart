import 'dart:io';

import 'package:audio_player/src/lee/common/LyricDownloader.dart';
import 'package:audio_player/src/lee/model/BasePlatform.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlatform implements BasePlatform {
  _FakePlatform({required this.results, required this.lyrics});

  final List<SearchSong> results;
  final Map<String, String?> lyrics;
  int searchCalls = 0;
  int lyricCalls = 0;

  @override
  String get platformTag => 'fake';

  @override
  String get platformName => 'Fake';

  @override
  Future<List<SearchSong>> doGetSongs(
      String songName, int pageNo, int pageSize) async {
    searchCalls++;
    return results;
  }

  @override
  Future<String?> getLyric(SearchSong song) async {
    lyricCalls++;
    return lyrics[song.hash ?? song.id ?? song.name];
  }

  @override
  Future<String?> getPlayUrl(SearchSong song) async => null;

  @override
  String? getSongPic(SearchSong song, {String? size}) => null;

  @override
  Widget getWidget(BuildContext ctx, Function(int, dynamic) callback,
          List<SearchSong> results) =>
      const SizedBox();
}

SearchSong _candidate(String name, String singer, String hash) {
  return SearchSong(
    name: name,
    hash: hash,
    singers: <Map<String, String>>[
      {'name': singer}
    ],
  );
}

ProSong _song({
  required String title,
  required String artist,
  String url = '/music/test.mp3',
}) {
  return ProSong(
    id: null,
    title: title,
    artist: artist,
    album: 'Unknown',
    imgItems: null,
    year: null,
    track: null,
    genre: null,
    lyrics: null,
    url: url,
  );
}

void main() {
  test('validates timed LRC content', () {
    expect(
        LyricDownloader.isValidLrc(
            '[00:01.00]第一句\n[00:05.50]第二句\n'),
        isTrue);
    expect(LyricDownloader.isValidLrc('[00:00.00]暂无歌词'), isFalse);
    expect(LyricDownloader.isValidLrc('没有时间戳的歌词'), isFalse);
    expect(LyricDownloader.isValidLrc(''), isFalse);
    expect(LyricDownloader.isValidLrc(null), isFalse);
  });

  test('prefers original studio version over live, DJ and instrumental', () {
    final song = _song(
      title: '三国恋-电视剧《七剑下天山》主题曲',
      artist: 'Tank',
    );
    final candidates = [
      _candidate('Tank吕建忠 - 三国恋 (Live)', 'Tank吕建忠', 'live'),
      _candidate('Tank吕建忠 - 三国恋 (DJ版)', 'Tank吕建忠', 'dj'),
      _candidate(
          'Tank吕建忠 - 三国恋【《七剑下天山》电视剧主题曲】', 'Tank吕建忠', 'original'),
    ];
    final best = LyricDownloader.pickBestCandidate(song, candidates);
    expect(best?.hash, 'original');
  });

  test('matches artist-prefixed filenames and rejects instrumental', () {
    final song = _song(title: '눈물', artist: 'The S#Arp');
    final candidates = [
      _candidate('The S#Arp - 눈물 (眼泪)(Inst)', 'The S#Arp', 'inst'),
      _candidate('The S#Arp - 눈물', 'The S#Arp', 'original'),
    ];
    final best = LyricDownloader.pickBestCandidate(song, candidates);
    expect(best?.hash, 'original');
  });

  test('downloads lyrics, caches them and reuses the cache', () async {
    final temp = await Directory.systemTemp.createTemp('lyric_test_');
    addTearDown(() async {
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });
    final fake = _FakePlatform(
      results: [
        _candidate('周杰伦 - 七里香 (Live)', '周杰伦', 'live'),
        _candidate('周杰伦 - 七里香', '周杰伦', 'original'),
      ],
      lyrics: {
        'live': '[00:01.00]live line',
        'original': '[00:01.00]窗外的麻雀\n[00:05.00]在电线杆上多嘴',
      },
    );
    final downloader = LyricDownloader(
      platforms: [fake],
      cacheDirectoryProvider: () async => temp,
    );
    final song = _song(title: '七里香', artist: '周杰伦');

    final path = await downloader.downloadLyricsForSong(song, persist: false);
    expect(path, isNotNull);
    final content = await File(path!).readAsString();
    expect(content, contains('[00:01.00]窗外的麻雀'));
    expect(content, contains('[00:05.00]在电线杆上多嘴'));
    expect(song.lyrics?.first, path);
    expect(fake.searchCalls, 1);
    expect(fake.lyricCalls, 1);

    final cachedPath =
        await downloader.downloadLyricsForSong(song, persist: false);
    expect(cachedPath, path);
    expect(fake.searchCalls, 1);
    expect(fake.lyricCalls, 1);
  });

  test('falls back to next platform when lyrics are placeholder', () async {
    final temp = await Directory.systemTemp.createTemp('lyric_test_');
    addTearDown(() async {
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });
    final first = _FakePlatform(
      results: [_candidate('刘若英 - 后来', '刘若英', 'first')],
      lyrics: {'first': '[00:00.00]暂无歌词'},
    );
    final second = _FakePlatform(
      results: [_candidate('刘若英 - 后来', '刘若英', 'second')],
      lyrics: {'second': '[00:01.00]后来\n[00:05.00]我总算学会了如何去爱'},
    );
    final downloader = LyricDownloader(
      platforms: [first, second],
      cacheDirectoryProvider: () async => temp,
    );
    final song = _song(title: '后来 (电视剧《真情》片尾曲)', artist: '刘若英');

    final path = await downloader.downloadLyricsForSong(song, persist: false);
    expect(path, isNotNull);
    final content = await File(path!).readAsString();
    expect(content, contains('[00:05.00]我总算学会了如何去爱'));
    expect(first.lyricCalls, 1);
    expect(second.lyricCalls, 1);
  });
}


