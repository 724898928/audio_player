import 'package:audio_player/src/lee/common/SongMetadataService.dart';
import 'package:audio_player/src/lee/model/BasePlatform.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlatform implements BasePlatform {
  _FakePlatform(this.results);

  final List<SearchSong> results;
  final List<String> queries = [];

  @override
  String get platformTag => 'fake';

  @override
  String get platformName => 'Fake';

  @override
  Future<List<SearchSong>> doGetSongs(
      String songName, int pageNo, int pageSize) async {
    queries.add(songName);
    return results;
  }

  @override
  Future<String?> getLyric(SearchSong song) async => null;

  @override
  Future<String?> getPlayUrl(SearchSong song) async => null;

  @override
  String? getSongPic(SearchSong song, {String? size}) => null;

  @override
  Widget getWidget(BuildContext ctx, Function(int, dynamic) callback,
          List<SearchSong> results) =>
      const SizedBox();
}

SearchSong _candidate(
  String name,
  String singer, {
  List<String>? singers,
  String? hash,
}) {
  final names = singers ?? [singer];
  return SearchSong(
    name: name,
    hash: hash,
    singers: names.map((e) => {'name': e}).toList(),
  );
}

ProSong _song(String title, {String artist = '未知歌手'}) {
  return ProSong(
    id: null,
    title: title,
    artist: artist,
    album: '未知专辑',
    imgItems: null,
    year: null,
    track: null,
    genre: null,
    lyrics: null,
    url: '/music/test.mp3',
  );
}

void main() {
  test('builds local songs with localized artist fallback', () {
    final later = SongMetadataService.buildLocalSong(
      '/sdcard/Music/后来 (电视剧《真情》片尾曲).mp3',
    );
    expect(later.title, '后来 (电视剧《真情》片尾曲)');
    expect(later.artist, '未知歌手');
    expect(later.album, '未知专辑');

    final withArtist = SongMetadataService.buildLocalSong(
      '/sdcard/Music/Tank-三国恋-电视剧《七剑下天山》主题曲.mp3',
    );
    expect(withArtist.title, '三国恋-电视剧《七剑下天山》主题曲');
    expect(withArtist.artist, 'Tank');
  });

  test('prefers usable metadata and falls back to filename on Unknown', () {
    final metadata = SongMetadataService.buildSongFromMetadata(
      {
        'title': '后来',
        'artist': '刘若英',
        'album': '',
        'year': '',
        'track': '',
        'genre': '',
      },
      '/sdcard/Music/后来 (电视剧《真情》片尾曲).mp3',
    );
    expect(metadata.title, '后来');
    expect(metadata.artist, '刘若英');

    final fallback = SongMetadataService.buildSongFromMetadata(
      {
        'title': 'Unknown',
        'artist': 'Unknown',
        'album': 'Unknown',
        'year': '',
        'track': '',
        'genre': '',
      },
      '/sdcard/Music/后来 (电视剧《真情》片尾曲).mp3',
    );
    expect(fallback.title, '后来 (电视剧《真情》片尾曲)');
    expect(fallback.artist, '未知歌手');
    expect(fallback.album, '未知专辑');

    final filenameArtist = SongMetadataService.buildSongFromMetadata(
      {
        'title': 'Unknown',
        'artist': '未知歌手',
      },
      '/sdcard/Music/Tank-三国恋.mp3',
    );
    expect(filenameArtist.title, '三国恋');
    expect(filenameArtist.artist, 'Tank');
  });

  test('loads old database rows without English Unknown placeholders', () {
    final song = ProSong.fromJson({
      'id': '1',
      'title': '后来',
      'artist': 'Unknown',
      'album': 'Unknown',
      'year': 'Unknown Year',
      'track': 'Unknown Track',
      'genre': 'Unknown Genre',
      'url': '/sdcard/Music/后来.mp3',
    });
    expect(song.artist, '未知歌手');
    expect(song.album, '未知专辑');
    expect(song.year, isNull);
    expect(song.track, isNull);
    expect(song.genre, isNull);
  });

  test('metadata queries try full title before core title', () {
    expect(
      SongMetadataService.metadataQueries('后来 (电视剧《真情》片尾曲)'),
      ['后来 (电视剧《真情》片尾曲)', '后来'],
    );
    expect(
      SongMetadataService.metadataQueries('三国恋-电视剧《七剑下天山》主题曲'),
      ['三国恋-电视剧《七剑下天山》主题曲', '三国恋'],
    );
  });

  test('picks exact title artist and skips bogus and version candidates', () {
    final song = _song('遥远的额吉');
    final candidates = [
      _candidate('遥远的额吉 - 遥远的额吉', '遥远的额吉', hash: 'bogus'),
      _candidate('哈琳 - 遥远的额吉 (Live)', '哈琳', hash: 'live'),
      _candidate('哈琳 - 遥远的额吉', '哈琳', hash: 'studio'),
    ];
    expect(SongMetadataService.pickArtist(song, candidates), '哈琳');
    expect(
      SongMetadataService.pickArtist(song, candidates.take(2).toList()),
      isNull,
    );
  });

  test('matches male-prefixed filename and preserves search ranking on ties',
      () {
    final apple = _song('苹果香_男');
    expect(
      SongMetadataService.pickArtist(
        apple,
        [_candidate('狼戈 - 苹果香', '狼戈', hash: 'wolf')],
      ),
      '狼戈',
    );

    final youth = _song('热烈的少年');
    expect(
      SongMetadataService.pickArtist(
        youth,
        [
          _candidate('善宇 - 热烈的少年', '善宇', hash: 'first'),
          _candidate('Big Cole - 热烈的少年', 'Big Cole', hash: 'second'),
        ],
      ),
      '善宇',
    );
  });

  test('joins multiple singers', () {
    final song = _song('九垓');
    expect(
      SongMetadataService.pickArtist(
        song,
        [
          _candidate('九垓', '', singers: ['毛亮', '萨楚拉'], hash: 'a'),
        ],
      ),
      '毛亮、萨楚拉',
    );
  });

  test('looks up missing artist online using the full title first', () async {
    final fake = _FakePlatform([
      _candidate('刘若英 - 后来', '刘若英', hash: 'original'),
    ]);
    final service = SongMetadataService(platforms: [fake]);
    final song = _song('后来 (电视剧《真情》片尾曲)');

    expect(await service.lookupArtist(song), '刘若英');
    expect(fake.queries, ['后来 (电视剧《真情》片尾曲)']);

    fake.queries.clear();
    final unknown = _song('不存在的歌曲');
    final unknownFake = _FakePlatform([]);
    final unknownService = SongMetadataService(platforms: [unknownFake]);
    expect(await unknownService.lookupArtist(unknown), isNull);
    expect(unknownFake.queries, ['不存在的歌曲']);
  });
}
