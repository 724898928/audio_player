import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../model/BasePlatform.dart';
import '../model/Kugou.dart';
import '../model/Kuwo.dart';
import '../model/Netease.dart';
import '../model/Song.dart';
import '../model/SongList.dart';

class LyricDownloader {
  LyricDownloader({
    List<BasePlatform>? platforms,
    Future<Directory> Function()? cacheDirectoryProvider,
  })  : _platforms = platforms ??
            [
              Kugou.getInstance(),
              Netease.getInstance(),
              Kuwo.getInstance(),
            ],
        _cacheDirectoryProvider =
            cacheDirectoryProvider ?? _defaultCacheDirectory;

  static final LyricDownloader instance = LyricDownloader();

  final List<BasePlatform> _platforms;
  final Future<Directory> Function() _cacheDirectoryProvider;
  final List<ProSong> _queue = [];
  final Set<String> _queuedKeys = {};
  final Set<String> _failedKeys = {};
  final Map<String, Future<String?>> _inFlight = {};
  bool _draining = false;

  static final RegExp _timeTag =
      RegExp(r'\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]');
  static final RegExp _modifierPattern = RegExp(
    r'现场|演唱会|音乐会|伴奏|纯音乐|钢琴|翻唱|演奏|改编|音乐节|清唱|片段|铃声|串烧|卡拉ok|(?:^|[^a-z])(?:live|dj|remix|cover|inst|instrumental|karaoke|demo|mv)(?:[^a-z]|$)',
    caseSensitive: false,
  );
  static final RegExp _titleContextPattern = RegExp(
    r'《|》|电视剧|电影|主题曲|插曲|片尾曲|片头曲|原声|ost|动画|番剧|游戏|宣传曲|推广曲',
    caseSensitive: false,
  );
  static final RegExp _dashPattern = RegExp(r'[-–—−－﹣]');
  static final RegExp _bracketSuffixPattern = RegExp(r'\s*[\(\[（【].*$');

  static Future<Directory> _defaultCacheDirectory() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'lyrics'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  void enqueue(ProSong song) {
    final lyrics = song.lyrics;
    if (lyrics != null &&
        lyrics.isNotEmpty &&
        lyrics.first != null &&
        lyrics.first.toString().isNotEmpty) {
      return;
    }
    if (_cleanText(song.title) == null) return;
    final key = _songKey(song);
    if (_queuedKeys.contains(key) ||
        _inFlight.containsKey(key) ||
        _failedKeys.contains(key)) {
      return;
    }
    _queuedKeys.add(key);
    _queue.add(song);
    _drainQueue();
  }

  Future<void> _drainQueue() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_queue.isNotEmpty) {
        final batch = <ProSong>[];
        while (_queue.isNotEmpty && batch.length < 2) {
          final song = _queue.removeAt(0);
          _queuedKeys.remove(_songKey(song));
          batch.add(song);
        }
        await Future.wait(batch.map((song) async {
          try {
            final path = await downloadLyricsForSong(song);
            if (path == null) {
              _failedKeys.add(_songKey(song));
            }
          } catch (_) {
            _failedKeys.add(_songKey(song));
          }
        }));
      }
    } finally {
      _draining = false;
    }
  }

  Future<String?> downloadLyricsForSong(ProSong song,
      {bool persist = true}) {
    final key = _songKey(song);
    final running = _inFlight[key];
    if (running != null) return running;
    final future = _downloadLyricsForSong(song, persist: persist)
        .whenComplete(() { _inFlight.remove(key); });
    _inFlight[key] = future;
    return future;
  }

  Future<String?> _downloadLyricsForSong(ProSong song,
      {required bool persist}) async {
    try {
      final dir = await _cacheDirectoryProvider();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, _cacheFileName(song)));
      if (await file.exists()) {
        final cached = await file.readAsString(encoding: utf8);
        if (isValidLrc(cached)) {
          await _applyLyrics(song, file.path, persist);
          return file.path;
        }
        try {
          await file.delete();
        } catch (_) {}
      }
      final lyric = await _searchLyricsOnline(song);
      if (lyric == null) return null;
      await file.writeAsString(lyric, encoding: utf8, flush: true);
      await _applyLyrics(song, file.path, persist);
      return file.path;
    } catch (e) {
      debugPrint('lyric download error: ${song.title} -> $e');
      return null;
    }
  }

  Future<void> _applyLyrics(ProSong song, String path, bool persist) async {
    final url = song.url ?? '';
    if (persist && url.isNotEmpty) {
      await Songlist.getInstance().updateLyricsForUrl(url, [path]);
    }
    final current = song.lyrics;
    if (current == null ||
        current.isEmpty ||
        current.first?.toString() != path) {
      song.setLyrics([path]);
    }
  }

  Future<String?> _searchLyricsOnline(ProSong song) async {
    final title = _cleanText(song.title);
    if (title == null) return null;
    final artist = _cleanText(song.artist);
    final coreTitle = _titleCore(title);
    final primaryQuery = artist == null ? coreTitle : '$artist $coreTitle';
    final queries = <String>[primaryQuery];
    if (coreTitle != title) {
      final fullQuery = artist == null ? title : '$artist $title';
      if (fullQuery != primaryQuery) {
        queries.add(fullQuery);
      }
    }

    for (final query in queries) {
      for (final platform in _platforms) {
        List<SearchSong> results;
        try {
          results = await platform
              .doGetSongs(query, 1, 10)
              .timeout(const Duration(seconds: 10));
        } catch (_) {
          continue;
        }
        final ranked = <(SearchSong, int)>[];
        for (final candidate in results) {
          final score = scoreCandidate(song, candidate);
          if (score >= 55) {
            ranked.add((candidate, score));
          }
        }
        ranked.sort((a, b) => b.$2.compareTo(a.$2));
        for (final entry in ranked.take(3)) {
          try {
            final lyric = await platform
                .getLyric(entry.$1)
                .timeout(const Duration(seconds: 12));
            if (isValidLrc(lyric)) {
              return _normalizeLrc(lyric!);
            }
          } catch (_) {}
        }
      }
    }
    return null;
  }

  @visibleForTesting
  static SearchSong? pickBestCandidate(ProSong song, List<SearchSong> candidates,
      {int minScore = 55}) {
    SearchSong? best;
    var bestScore = minScore - 1;
    for (final candidate in candidates) {
      final score = scoreCandidate(song, candidate);
      if (score > bestScore) {
        best = candidate;
        bestScore = score;
      }
    }
    return best;
  }

  @visibleForTesting
  static int scoreCandidate(ProSong song, SearchSong candidate) {
    final title = _cleanText(song.title);
    if (title == null) return -1;
    final rawName = _cleanText(candidate.name);
    if (rawName == null) return -1;
    final artists = _candidateArtists(candidate);
    final candidateTitle = _stripLeadingArtist(rawName, artists);
    final candidateNorm = _normalize(candidateTitle);
    if (candidateNorm.isEmpty) return -1;

    var bestTitleScore = -1;
    for (final variant in _titleVariants(title)) {
      final normalized = _normalize(variant);
      if (normalized.isEmpty) continue;
      if (candidateNorm == normalized) {
        bestTitleScore = math.max(bestTitleScore, 100);
      } else if (normalized.length >= 2 &&
          candidateNorm.contains(normalized)) {
        bestTitleScore =
            math.max(bestTitleScore, 72 + math.min(20, normalized.length));
      } else if (candidateNorm.length >= 2 &&
          normalized.contains(candidateNorm)) {
        bestTitleScore = math.max(
            bestTitleScore, 80 + math.min(10, candidateNorm.length));
      }
    }
    if (bestTitleScore < 0) return -1;

    var score = bestTitleScore;
    final localArtist = _cleanText(song.artist);
    if (localArtist != null) {
      final localNorm = _normalize(localArtist);
      final artistNorms =
          artists.map(_normalize).where((e) => e.isNotEmpty).toList();
      if (localNorm.isNotEmpty) {
        final matched = artistNorms.any((artist) =>
            artist == localNorm ||
            artist.contains(localNorm) ||
            localNorm.contains(artist));
        score += matched ? 40 : -35;
      }
    }
    if (_hasUnwantedModifier('$rawName ${artists.join(' ')}', title)) {
      score -= 45;
    }
    return score;
  }

  @visibleForTesting
  static bool isValidLrc(String? text) {
    if (text == null || text.trim().isEmpty) return false;
    var contentLines = 0;
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || !_timeTag.hasMatch(line)) continue;
      final content = line.replaceAll(_timeTag, '').trim();
      if (content.isNotEmpty && !content.contains('暂无歌词')) {
        contentLines++;
      }
    }
    return contentLines > 0;
  }

  static String _normalizeLrc(String text) {
    var result = text;
    if (result.startsWith('\uFEFF')) {
      result = result.substring(1);
    }
    result = result.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    return '$result\n';
  }

  static bool _hasUnwantedModifier(String candidateText, String localTitle) {
    final local = localTitle.toLowerCase();
    for (final match in _modifierPattern.allMatches(candidateText)) {
      final token = match
          .group(0)!
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z\u4e00-\u9fff]'), '');
      if (token.isNotEmpty && !local.contains(token)) {
        return true;
      }
    }
    return false;
  }

  static List<String> _candidateArtists(SearchSong candidate) {
    final result = <String>[];
    final raw = candidate.singers;
    if (raw == null) return result;
    for (final item in raw) {
      if (item is Map) {
        final value = _cleanText(item['name']);
        if (value != null) result.add(value);
      } else if (item is String) {
        final value = _cleanText(item);
        if (value != null) result.add(value);
      }
    }
    return result;
  }

  static String _stripLeadingArtist(String name, List<String> artists) {
    var result = name.trim();
    final candidates = [...artists]..sort((a, b) => b.length.compareTo(a.length));
    final separator = RegExp(r'^\s*[-–—−－﹣:：]\s*');
    for (final artist in candidates) {
      final trimmed = artist.trim();
      if (trimmed.isEmpty) continue;
      if (result.toLowerCase().startsWith(trimmed.toLowerCase())) {
        final rest = result.substring(trimmed.length);
        final match = separator.firstMatch(rest);
        if (match != null) {
          result = rest.substring(match.end).trim();
          break;
        }
      }
    }
    return result;
  }

  static String _titleCore(String title) {
    var core = title.trim();
    final dashIndex = _dashPattern.firstMatch(core)?.start ?? -1;
    if (dashIndex > 0) {
      final suffix = core.substring(dashIndex + 1);
      if (_titleContextPattern.hasMatch(suffix)) {
        core = core.substring(0, dashIndex).trim();
      }
    }
    final bracket = _bracketSuffixPattern.firstMatch(core);
    if (bracket != null && bracket.start > 0) {
      core = core.substring(0, bracket.start).trim();
    }
    return core.isEmpty ? title.trim() : core;
  }

  static List<String> _titleVariants(String title) {
    final variants = <String>[];
    void add(String value) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty && !variants.contains(trimmed)) {
        variants.add(trimmed);
      }
    }

    add(title);
    final withoutBrackets = title.replaceFirst(_bracketSuffixPattern, '').trim();
    add(withoutBrackets);
    final core = _titleCore(title);
    add(core);
    add(core.replaceFirst(_bracketSuffixPattern, '').trim());
    return variants;
  }

  static String? _cleanText(dynamic value) {
    if (value == null) return null;
    final text = value
        .toString()
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#39;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('\u0000', '')
        .trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();
    if (lower == 'null' || lower == 'unknown' || lower == '未知歌手') {
      return null;
    }
    return text;
  }

  static String _normalize(String? value) {
    if (value == null) return '';
    final buffer = StringBuffer();
    for (final codePoint in value.toLowerCase().runes) {
      final keep = (codePoint >= 0x30 && codePoint <= 0x39) ||
          (codePoint >= 0x61 && codePoint <= 0x7a) ||
          (codePoint >= 0x00c0 && codePoint <= 0x024f) ||
          (codePoint >= 0x3040 && codePoint <= 0x30ff) ||
          (codePoint >= 0x3400 && codePoint <= 0x4dbf) ||
          (codePoint >= 0x4e00 && codePoint <= 0x9fff) ||
          (codePoint >= 0xac00 && codePoint <= 0xd7af);
      if (keep) {
        buffer.writeCharCode(codePoint);
      }
    }
    return buffer.toString();
  }

  static String _songKey(ProSong song) {
    final url = (song.url ?? '').trim();
    if (url.isNotEmpty) return 'url:$url';
    return 'meta:${_cleanText(song.title) ?? ''}|${_cleanText(song.artist) ?? ''}';
  }

  static String _cacheFileName(ProSong song) {
    final url = (song.url ?? '').trim();
    final key = url.isNotEmpty
        ? url
        : '${_cleanText(song.title) ?? ''}|${_cleanText(song.artist) ?? ''}';
    final first = _stableHash(key, 0x811c9dc5);
    final second = _stableHash(key, 0x811c9dc5 ^ 0x9e3779b9);
    return '$first$second.lrc';
  }

  static String _stableHash(String value, int seed) {
    var hash = seed & 0xffffffff;
    for (final byte in utf8.encode(value)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

