import 'dart:convert';
import 'dart:io';
import 'package:audio_player/src/lee/common/PlayStatus.dart';
import 'package:audio_player/src/lee/common/PlayUtils.dart';
import 'package:audio_player/src/lee/view/SongsListView.dart';
import 'package:audio_player/src/lee/view/WarnInfo.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'RightInfo.dart';
import '../../rust/api/simple.dart';
import '../component/ElevatedButton2.dart';
import 'PayView.dart';
import '../model/Song.dart';
import '../model/SongList.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:path/path.dart' as p;

class SettingsWidget extends StatefulWidget {
  const SettingsWidget({super.key});

  @override
  State<SettingsWidget> createState() => _SettingsWidgetState();
}

typedef AsyncValueChanged = Future<void> Function(dynamic);

class _SettingsWidgetState extends State<SettingsWidget> {
  Songlist songs = Songlist.getInstance();
  late AsyncValueChanged event;
  Widget? currentWidget;
  int _currentIndex = 0;
  bool isWeixin = true;
  final List<String> images = [
    'assets/ad/ad1.PNG', // 替换为实际的图片路径
    'assets/ad/ad1.PNG',
    'assets/ad/ad1.PNG',
  ];
  late List<Map<String, dynamic>> features;
  late VoidCallback? callback;
  //SongsListView sv = SongsListView();
  @override
  initState() {
    features = [
      {"icon": Icons.money, "label": "打赏", "view": PayView()},
      {
        "icon": Icons.favorite,
        "label": "喜欢",
        "view": SongsListView(),
      },
      {"icon": Icons.music_note, "label": "添加本地", "view": SongsListView()},
      {"icon": Icons.folder_open, "label": "添加文件夹", "view": SongsListView()},
      {"icon": Icons.info, "label": "说明", "view": WarnInfo()},
      {"icon": Icons.copyright, "label": "版权", "view": RightInfo()},
    ];
    currentWidget = features.first['view'];
    event = (index) async {
      print("index: $index");
      switch (index) {
        case 0:
          currentWidget = features[0]['view'];
          await shareYourMoney();
          break;
        case 1:
          currentWidget = features[1]['view'];
          break;
        case 2:
          await _scanLocalSongs();
          break;
        case 3:
          await _scanFolderSongs();
          break;
        case 4:
        case 5:
          currentWidget = features[index]['view'];
          break;
      }
      if (mounted) setState(() {});
    };
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Songlist sl = ChangeNotifierProvider.of<Songlist>(context);
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          // 图片轮播
          Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.only(left: 16.0, right: 16.0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    children: [
                      CarouselSlider(
                        options: CarouselOptions(
                          height: 150,
                          autoPlay: true,
                          enlargeCenterPage: true,
                          onPageChanged: (index, reason) {
                            setState(() {
                              _currentIndex = index;
                            });
                          },
                        ),
                        items: images.map((imagePath) {
                          return Container(
                            width: double.infinity,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              image: DecorationImage(
                                image: AssetImage(imagePath),
                                fit: BoxFit.fill,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      Positioned(
                        bottom: 10,
                        left: 0,
                        right: 0,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: images.asMap().entries.map((entry) {
                            return GestureDetector(
                              onTap: () => {},
                              child: Container(
                                width: 10.0,
                                height: 10.0,
                                margin: EdgeInsets.symmetric(horizontal: 4.0),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _currentIndex == entry.key
                                      ? Colors.blue
                                      : Colors.grey,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              )),

          // 按钮功能区
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.only(
                  right: 16.0, left: 16.0, top: 5, bottom: 5),
              child: Container(
                padding: EdgeInsets.all(5),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.blueAccent),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: iconsBut(event),
                  ),
                ),
              ),
            ),
          ),

          // 说明区域
          Expanded(
            flex: 6,
            child: currentWidget ?? Container(),
          ),
        ],
      ),
    );
  }

  static const Set<String> _audioExtensions = {
    'mp3',
    'wav',
    'ogg',
    'm4a',
    'aac',
    'flac',
    'ape',
    'wma',
    'mid',
    'midi'
  };

  void _showMessage(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(seconds: 2),
    ));
  }

  static String? _cleanMetaText(dynamic value) {
    if (value == null) return null;
    final text = value.toString().replaceAll('\u0000', '').trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();
    if (lower == 'null' || lower == 'unknown') return null;
    return text;
  }

  ({String title, String artist}) _parseFileNameInfo(String filePath) {
    final base = p.basenameWithoutExtension(filePath).trim();
    if (base.isEmpty) return (title: 'Unknown', artist: 'Unknown');
    var name = base
        .replaceFirst(RegExp(r'^\d{1,3}(?!\d)(?:\s*[-._、．－＿。]\s*|\s+)'), '')
        .trim();
    if (name.isEmpty) name = base;
    final patterns = [
      RegExp(r'^(.+?)\s+[-–—]\s+(.+)$'),
      RegExp(r'^(.+?)\s*－\s*(.+)$'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(name);
      if (match != null) {
        final left = match.group(1)!.trim();
        final right = match.group(2)!.trim();
        if (left.isNotEmpty && right.isNotEmpty) {
          return (title: right, artist: left);
        }
      }
    }
    return (title: name, artist: 'Unknown');
  }

  ProSong _buildSongFromMetadata(
      Map<String, dynamic> metaJson, String filePath) {
    final fromFile = _parseFileNameInfo(filePath);
    final title = _cleanMetaText(metaJson['title']) ?? fromFile.title;
    final artist = _cleanMetaText(metaJson['artist']) ?? fromFile.artist;
    final song = ProSong.fromJson(metaJson, path: filePath);
    song.title = title;
    song.artist = artist;
    return song;
  }

  ProSong _buildLocalSong(String filePath, {String? title}) {
    final fromFile = _parseFileNameInfo(filePath);
    return ProSong(
      id: null,
      title: _cleanMetaText(title) ?? fromFile.title,
      artist: fromFile.artist,
      album: 'Unknown',
      imgItems: null,
      year: 'Unknown Year',
      track: 'Unknown Track',
      genre: 'Unknown Genre',
      lyrics: null,
      url: filePath,
    );
  }

  static const Set<String> _lyricExtensions = {'lrc'};

  String _normalizeLyricName(String name) {
    return name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  String _stripTrackNumber(String name) {
    return name.replaceFirst(RegExp(r'^\d{1,3}\s*[-._、．]\s*'), '');
  }

  void _addLyricToIndex(Map<String, List<File>> index, File lrc) {
    final exact = _normalizeLyricName(p.basenameWithoutExtension(lrc.path));
    if (exact.isEmpty) return;
    index.putIfAbsent(exact, () => []).add(lrc);
    final stripped = _stripTrackNumber(exact);
    if (stripped.isNotEmpty && stripped != exact) {
      index.putIfAbsent(stripped, () => []).add(lrc);
    }
    final ext = p.extension(exact).toLowerCase().replaceFirst('.', '');
    if (_audioExtensions.contains(ext)) {
      final withoutAudioExt = p.basenameWithoutExtension(exact);
      if (withoutAudioExt.isNotEmpty) {
        index.putIfAbsent(withoutAudioExt, () => []).add(lrc);
      }
    }
  }

  File? _findLyricFile(File audio, Map<String, List<File>> index,
      {String? title}) {
    final audioBase =
        _normalizeLyricName(p.basenameWithoutExtension(audio.path));
    final keys = <String>[];
    void addKey(String? key) {
      if (key == null) return;
      final normalized = _normalizeLyricName(key);
      if (normalized.isEmpty || keys.contains(normalized)) return;
      keys.add(normalized);
    }

    addKey(audioBase);
    addKey(_stripTrackNumber(audioBase));
    if (title != null && title.trim().isNotEmpty) {
      addKey(title);
      addKey(_stripTrackNumber(_normalizeLyricName(title)));
    }
    final audioDir = p.dirname(audio.path).toLowerCase();
    for (final key in keys) {
      final candidates = index[key];
      if (candidates == null || candidates.isEmpty) continue;
      for (final candidate in candidates) {
        if (p.dirname(candidate.path).toLowerCase() == audioDir) {
          return candidate;
        }
      }
      if (candidates.length == 1) return candidates.first;
    }
    return null;
  }

  Future<File?> _findLyricNearAudio(File audio, {String? title}) async {
    try {
      final dir = Directory(p.dirname(audio.path));
      if (!await dir.exists()) return null;
      final index = <String, List<File>>{};
      await for (final entity
          in dir.list(recursive: false, followLinks: false)) {
        if (entity is! File) continue;
        final ext =
            p.extension(entity.path).toLowerCase().replaceFirst('.', '');
        if (_lyricExtensions.contains(ext)) {
          _addLyricToIndex(index, entity);
        }
      }
      return _findLyricFile(audio, index, title: title);
    } catch (e) {
      print("find lyric error: ${audio.path} -> $e");
      return null;
    }
  }

  Future<void> _scanFolderSongs() async {
    String? path;
    try {
      path = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择音乐文件夹');
    } catch (e) {
      print("getDirectoryPath error: $e");
      _showMessage("无法打开文件夹选择器");
      return;
    }
    if (path == null || path.isEmpty) return;
    final dir = Directory(path);
    final files = <File>[];
    final lyricIndex = <String, List<File>>{};
    try {
      if (!await dir.exists()) {
        _showMessage("文件夹不存在: $path");
        return;
      }
      await for (final entity
          in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final ext =
            p.extension(entity.path).toLowerCase().replaceFirst('.', '');
        if (_audioExtensions.contains(ext)) {
          files.add(entity);
        } else if (_lyricExtensions.contains(ext)) {
          _addLyricToIndex(lyricIndex, entity);
        }
      }
    } catch (e) {
      print("scan folder error: $e");
      _showMessage("无法读取文件夹: $path");
      return;
    }
    files.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    if (files.isEmpty) {
      _showMessage("该文件夹下没有找到音频文件");
      return;
    }
    final before = songs.proPlaySongList.length;
    var matchedLyrics = 0;
    for (final file in files) {
      ProSong song = _buildLocalSong(file.path);
      try {
        final fileMetadataRaw =
            await PlayUtils.songMetadata(filePath: file.path);
        if (fileMetadataRaw.isNotEmpty) {
          final metaJson = jsonDecode(fileMetadataRaw.trim());
          if (metaJson is Map<String, dynamic>) {
            song = _buildSongFromMetadata(metaJson, file.path);
          }
        }
      } catch (e) {
        print("parse metadata failed: ${file.path} -> $e");
      }
      final lyric = _findLyricFile(file, lyricIndex, title: song.title);
      if (lyric != null) {
        song.setLyrics([lyric.path]);
        matchedLyrics++;
      }
      final existingIdx =
          songs.proPlaySongList.indexWhere((e) => e.url == file.path);
      if (existingIdx >= 0) {
        await songs.updateMetadataForUrl(file.path, song);
        if (lyric != null) {
          await songs.updateLyricsForUrl(file.path, [lyric.path]);
        }
        continue;
      }
      songs.add(song);
    }
    final added = songs.proPlaySongList.length - before;
    currentWidget = await getlocalSongs(songs.proPlaySongList);
    if (mounted) {
      setState(() {});
      _showMessage("已从文件夹添加 $added 首歌曲，匹配 $matchedLyrics 首歌词");
    }
  }

  Future<void> _scanLocalSongs() async {
    var allowedExtensions = null;
    if (!Platform.isAndroid) {
      allowedExtensions = [
        'mp3',
        'wav',
        'ogg',
        'm4a',
        'aac',
        'flac',
        'ape',
        'midi'
      ];
    }
    FilePickerResult? result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.audio,
        allowedExtensions: allowedExtensions);
    if (result != null) {
      print("_scanLocalSongs result != null result :$result");
      // songs.proPlaySongList.clear();
      List<String> songList = [];
      for (var file in result.files) {
        final filePath = file.path;
        if (filePath == null || filePath.isEmpty) continue;
        ProSong song = _buildLocalSong(filePath);
        try {
          var fileMetadataRaw =
              await PlayUtils.songMetadata(filePath: filePath);
          if (fileMetadataRaw.isNotEmpty) {
            var fileMetadata = fileMetadataRaw.trim();
            print("fileMetadata :$fileMetadata");
            var metaJson = jsonDecode(fileMetadata);
            if (metaJson is Map<String, dynamic>) {
              song = _buildSongFromMetadata(metaJson, filePath);
              print("metaJson :$metaJson");
            }
          }
        } catch (e) {
          print("parse metadata failed: $filePath -> $e");
        }
        final lyric =
            await _findLyricNearAudio(File(filePath), title: song.title);
        if (lyric != null) {
          song.setLyrics([lyric.path]);
        }
        final existingIdx =
            songs.proPlaySongList.indexWhere((e) => e.url == filePath);
        if (existingIdx >= 0) {
          await songs.updateMetadataForUrl(filePath, song);
          if (lyric != null) {
            await songs.updateLyricsForUrl(filePath, [lyric.path]);
          }
        } else {
          songs.add(song);
        }
        songList.add(filePath);
      }
      print("songs :$songList");
      // currentWidget = await getlocalSongs(localSongs);
    } else {
      print("_scanLocalSongs result == null !");
    }
    // if (currentWidget is SongsListView) {
    //   (currentWidget as SongsListView).updateView();
    // }
    currentWidget = await getlocalSongs(songs.proPlaySongList);
    // setState(() {});
  }

  Future<Widget> getlocalSongs(List<ProSong> pSongs) async {
    return ListView.separated(
      itemCount: pSongs.length,
      separatorBuilder: (ctx, idx) => const Divider(height: 1),
      itemBuilder: (ctx, idx) {
        final song = pSongs[idx];
        return InkWell(
          onTap: () async {
            await PlayUtils.toPlay(idx: idx);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    song.title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(
                    song.artist ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(color: Colors.black54),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> iconsBut(AsyncValueChanged event) {
    return features.asMap().entries.map(
      (feature) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: GestureDetector(
            child: Container(
              decoration: BoxDecoration(
                  color: Colors.blue, borderRadius: BorderRadius.circular(10)),
              child: ElevatedButton2(
                icon: Icon(feature.value['icon']),
                label: Text(feature.value['label']),
              ),
            ),
            onTap: () async {
              await event.call(feature.key);
            },
          ),
        );
      },
    ).toList();
  }

  Future<void> shareYourMoney() async {}
}
