import 'package:audio_player/src/lee/common/MusicFileName.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses no-space ascii hyphen artist and title', () {
    final result = parseMusicFileNameInfo(
      '/sdcard/Music/01（部分）/Tank-三国恋-电视剧《七剑下天山》主题曲.mp3',
    );
    expect(result.artist, 'Tank');
    expect(result.title, '三国恋-电视剧《七剑下天山》主题曲');
  });

  test('keeps title special characters and suffix', () {
    final result = parseMusicFileNameInfo(
      'S.H.E-Super Star-《独自等待》电影插曲.mp3',
    );
    expect(result.artist, 'S.H.E');
    expect(result.title, 'Super Star-《独自等待》电影插曲');
  });

  test('supports spaced and unicode separators', () {
    expect(
      parseMusicFileNameInfo('F.I.R. - Lydia.mp3'),
      (title: 'Lydia', artist: 'F.I.R.'),
    );
    expect(
      parseMusicFileNameInfo('周杰伦－晴天.flac'),
      (title: '晴天', artist: '周杰伦'),
    );
    expect(
      parseMusicFileNameInfo('M3 - 爱你(原唱：王心凌).mp3'),
      (title: '爱你(原唱：王心凌)', artist: 'M3'),
    );
  });

  test('does not split hyphen inside ascii artist names', () {
    expect(
      parseMusicFileNameInfo('A-Lin - 歌名.mp3'),
      (title: '歌名', artist: 'A-Lin'),
    );
    expect(
      parseMusicFileNameInfo('A-Lin-歌名.mp3'),
      (title: '歌名', artist: 'A-Lin'),
    );
    expect(
      parseMusicFileNameInfo('Jay-Z-99 Problems.mp3'),
      (title: '99 Problems', artist: 'Jay-Z'),
    );
  });

  test('strips leading track numbers and handles title-only names', () {
    expect(
      parseMusicFileNameInfo('01. 周杰伦 - 晴天.mp3'),
      (title: '晴天', artist: '周杰伦'),
    );
    expect(
      parseMusicFileNameInfo('01-Tank-三国恋.mp3'),
      (title: '三国恋', artist: 'Tank'),
    );
    expect(
      parseMusicFileNameInfo('01、晴天.mp3'),
      (title: '晴天', artist: 'Unknown'),
    );
    expect(
      parseMusicFileNameInfo('2002年的第一场雪.mp3'),
      (title: '2002年的第一场雪', artist: 'Unknown'),
    );
    expect(
      parseMusicFileNameInfo('后来 (电视剧《真情》片尾曲).mp3'),
      (title: '后来 (电视剧《真情》片尾曲)', artist: 'Unknown'),
    );
    expect(
      parseMusicFileNameInfo('慌啥子嘛(摇滚版).mp3'),
      (title: '慌啥子嘛(摇滚版)', artist: 'Unknown'),
    );
  });
}
