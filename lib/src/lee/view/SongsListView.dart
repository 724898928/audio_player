import 'package:audio_player/src/lee/model/Song.dart';
import 'package:audio_player/src/lee/model/SongList.dart';
import 'package:flutter/material.dart';

import '../common/PlayUtils.dart';
import '../component/featureContext.dart';

class SongsListView extends StatefulWidget {
  const SongsListView({super.key});

  @override
  State<SongsListView> createState() => _SongsListViewState();
}

class _SongsListViewState extends State<SongsListView> {
  final Songlist songlist = Songlist.getInstance();

  @override
  void initState() {
    super.initState();
    songlist.addListener(_handleSonglistChanged);
  }

  @override
  void dispose() {
    songlist.removeListener(_handleSonglistChanged);
    super.dispose();
  }

  void _handleSonglistChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final songs =
        songlist.proPlaySongList.where((e) => e.isFavorite == true).toList();
    return FeatureContext(
      child: Card(
        child: songs.isEmpty
            ? const Center(
                child: Text(
                  '还没有喜欢的歌曲',
                  style: TextStyle(color: Colors.black54),
                ),
              )
            : ListView.separated(
                itemCount: songs.length,
                separatorBuilder: (ctx, i) => const Divider(height: 1),
                itemBuilder: (ctx, idx) {
                  final ProSong song = songs[idx];
                  return ListTile(
                    leading: const Icon(
                      Icons.favorite,
                      color: Colors.redAccent,
                    ),
                    title: Text(
                      song.title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      song.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: '取消喜欢',
                      icon: const Icon(
                        Icons.favorite,
                        color: Colors.redAccent,
                      ),
                      onPressed: () => songlist.toggleFavorite(song),
                    ),
                    onTap: () async {
                      final realIdx =
                          songlist.proPlaySongList.indexOf(song);
                      await PlayUtils.toPlay(idx: realIdx < 0 ? idx : realIdx);
                    },
                  );
                },
              ),
      ),
    );
  }
}
