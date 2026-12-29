import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../model/BasePlatform.dart';
import '../model/Kugou.dart';
import '../model/Kuwo.dart';
import '../model/Netease.dart';
import '../model/Song.dart';
import 'LyricDownloader.dart';
import 'MusicFileName.dart';
import 'PlayUtils.dart';

class SongMetadataService {
  SongMetadataService({List<BasePlatform>? platforms})
      : _platforms = platforms ??
            [
              Kugou.getInstance(),
              Netease.getInstance(),
              Kuwo.getInstance(),
            ];

  static final SongMetadataService instance = SongMetadataService();

  static const String unknownArtistLabel = '未知歌手';
  static const String unknownTitleLabel = '未知歌曲';

  final List<BasePlatform> _platforms;

  static final RegExp _dashPattern = RegExp(r'[-–—−－﹣]');
  static final RegExp _bracketSuffixPattern = RegExp(r'\s*[\(\[（【].*$');
  static final RegExp _titleContextPattern = RegExp(
    r'《|》|电视剧|电影|主题曲|插曲|片尾曲|片头曲|原声|ost|动画|番剧|游戏|宣传曲|推广曲',
    caseSensitive: false,
  );
  static final RegExp _metadataModifierPattern = RegExp(
    r'现场|演唱会|音乐会|伴奏|纯音乐|钢琴|翻唱|演奏|改编|音乐节|清唱|片段|铃声|串烧|卡拉ok|(?:^|[^a-z])(?:live|dj|remix|cover|inst|instrumental|karaoke|demo|mv)(?:[^a-z]|$)',
    caseSensitive: false,
  );

  static String? cleanMetaText(dynamic value) {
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
    if (lower == 'null' ||
        lower == 'unknown' ||
        lower == '未知' ||
        lower == '未知歌手') {
      return null;
    }
    return text;
  }

  static bool isMissingArtist(String? value) => cleanMetaText(value) == null;

  static bool isMissingTitle(String? value) {
    if (value == null) return true;
    final text = value.trim();
    if (text.isEmpty) return true;
    final lower = text.toLowerCase();
    return lower == 'null' ||
        lower == 'unknown' ||
        lower == '未知' ||
        lower == '未知歌曲';
  }

  static String normalizeArtistLabel(String? value) {
    return cleanMetaText(value) ?? unknownArtistLabel;
  }

  static ProSong buildLocalSong(String filePath, {String? title}) {
    final fromFile = parseMusicFileNameInfo(filePath);
    return ProSong(
      id: null,
      title: cleanMetaText(title) ??
          (isMissingTitle(fromFile.title) ? unknownTitleLabel : fromFile.title),
      artist: normalizeArtistLabel(fromFile.artist),
      album: '未知专辑',
      imgItems: null,
      year: '未知年份',
      track: '未知曲目',
      genre: '未知流派',
      lyrics: null,
      url: filePath,
    );
  }

  static ProSong buildSongFromMetadata(
      Map<String, dynamic> metaJson, String filePath) {
    final fromFile = parseMusicFileNameInfo(filePath);
    final title = cleanMetaText(metaJson['title']) ??
        (isMissingTitle(fromFile.title) ? unknownTitleLabel : fromFile.title);
    final artist = cleanMetaText(metaJson['artist']) ??
        normalizeArtistLabel(fromFile.artist);
    final song = ProSong.fromJson(metaJson, path: filePath);
    song.title = title;
    song.artist = artist;
    return song;
  }

  static Future<ProSong> loadLocalSong(String filePath) async {
    var song = buildLocalSong(filePath);
    try {
      final raw = await PlayUtils.songMetadata(filePath: filePath);
      if (raw.trim().isNotEmpty) {
        final metaJson = jsonDecode(raw.trim());
        if (metaJson is Map<String, dynamic>) {
          song = buildSongFromMetadata(metaJson, filePath);
        }
      }
    } catch (e) {
      debugPrint('parse metadata failed: $filePath -> $e');
    }
    return song;
  }

  Future<String?> lookupArtist(ProSong song) async {
    if (!isMissingArtist(song.artist)) return null;
    final title = cleanMetaText(song.title);
    if (title == null) return null;
    for (final query in metadataQueries(title)) {
      for (final platform in _platforms) {
        List<SearchSong> results;
        try {
          results = await platform
              .doGetSongs(query, 1, 10)
              .timeout(const Duration(seconds: 8));
        } catch (_) {
          continue;
        }
        final artist = pickArtist(song, results);
        if (artist != null) return artist;
      }
    }
    return null;
  }

  @visibleForTesting
  static String? pickArtist(ProSong song, List<SearchSong> candidates) {
    final ranked = <(String, int, int)>[];
    for (var index = 0; index < candidates.length; index++) {
      final candidate = candidates[index];
      final artist = _candidateArtist(candidate);
      if (artist == null) continue;
      if (_isBogusArtist(song, candidate, artist)) continue;
      final score = LyricDownloader.scoreCandidate(song, candidate);
      if (score >= 70) {
        ranked.add((artist, score, index));
      }
    }
    if (ranked.isEmpty) return null;
    ranked.sort((a, b) {
      final scoreOrder = b.$2.compareTo(a.$2);
      if (scoreOrder != 0) return scoreOrder;
      return a.$3.compareTo(b.$3);
    });
    return ranked.first.$1;
  }

  @visibleForTesting
  static List<String> metadataQueries(String title) {
    final queries = <String>[];
    void add(String value) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty && !queries.contains(trimmed)) {
        queries.add(trimmed);
      }
    }

    add(title);
    var core = title.trim();
    final bracket = _bracketSuffixPattern.firstMatch(core);
    if (bracket != null && bracket.start > 0) {
      core = core.substring(0, bracket.start).trim();
    }
    final dashIndex = _dashPattern.firstMatch(core)?.start ?? -1;
    if (dashIndex > 0) {
      final suffix = core.substring(dashIndex + 1);
      if (_titleContextPattern.hasMatch(suffix)) {
        core = core.substring(0, dashIndex).trim();
      }
    }
    add(core);
    return queries;
  }

  static String? _candidateArtist(SearchSong candidate) {
    final names = <String>[];
    final raw = candidate.singers;
    if (raw != null) {
      for (final item in raw) {
        final value = item is Map ? cleanMetaText(item['name']) : cleanMetaText(item);
        if (value != null && !names.contains(value)) {
          names.add(value);
        }
      }
    }
    if (names.isEmpty) {
      final fallback = cleanMetaText(candidate.proSong?.artist);
      if (fallback != null) names.add(fallback);
    }
    if (names.isEmpty) return null;
    return names.join('、');
  }

  static bool _isBogusArtist(
      ProSong song, SearchSong candidate, String artist) {
    final artistNorm = _normalize(artist);
    if (artistNorm.isEmpty) return true;
    if (artistNorm == _normalize(song.title)) return true;
    if (artistNorm == _normalize(candidate.name)) return true;
    if (_hasUnwantedModifier(candidate, song.title)) return true;
    return false;
  }

  static bool _hasUnwantedModifier(SearchSong candidate, String? localTitle) {
    final artists = candidate.singers
        ?.map((e) => e is Map ? e['name']?.toString() : e?.toString())
        .whereType<String>()
        .join(' ') ??
        '';
    final candidateText = '${candidate.name ?? ''} $artists';
    final local = (localTitle ?? '').toLowerCase();
    for (final match in _metadataModifierPattern.allMatches(candidateText)) {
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
      if (keep) buffer.writeCharCode(codePoint);
    }
    return buffer.toString();
  }
}
