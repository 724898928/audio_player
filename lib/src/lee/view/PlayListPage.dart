import 'package:audio_player/src/lee/common/DatabaseHelper.dart';
import 'package:audio_player/src/lee/common/PlayStatus.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:audio_player/src/lee/model/SongList.dart';
import 'package:flutter/material.dart';

class PlayListPage extends StatefulWidget {
  final Future<void> Function(int index) onPlay;

  const PlayListPage({super.key, required this.onPlay});

  @override
  State<PlayListPage> createState() => _PlayListPageState();
}

class _PlayListPageState extends State<PlayListPage> {
  final Songlist songlist = Songlist.getInstance();
  final PlayStatus playStatus = PlayStatus.getInstance();
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = playStatus.currentIndex;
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

  Future<void> _toggleFavorite(int idx) async {
    final songs = songlist.proPlaySongList;
    if (idx < 0 || idx >= songs.length) return;
    final ProSong song = songs[idx];
    song.isFavorite = !(song.isFavorite ?? false);
    await DatabaseHelper.instance.upsertSong(song);
    if (mounted) setState(() {});
  }

  Future<void> _removeSong(int idx) async {
    final songs = songlist.proPlaySongList;
    if (idx < 0 || idx >= songs.length) return;
    await songlist.remove(songs[idx]);
    if (!mounted) return;
    setState(() {
      if (_currentIndex >= songlist.proPlaySongList.length) {
        _currentIndex = songlist.proPlaySongList.length - 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final songs = songlist.proPlaySongList;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text('播放列表 (${songs.length})'),
        centerTitle: true,
        backgroundColor: Colors.blueAccent,
        foregroundColor: Colors.white,
      ),
      body: songs.isEmpty
          ? const Center(
              child: Text(
                '播放列表为空',
                style: TextStyle(color: Colors.black54, fontSize: 16),
              ),
            )
          : ListView.separated(
              itemCount: songs.length,
              separatorBuilder: (ctx, i) => const Divider(height: 1),
              itemBuilder: (ctx, idx) {
                final song = songs[idx];
                final isCurrent = idx == _currentIndex;
                final isFavorite = song.isFavorite == true;
                return ListTile(
                  leading: isCurrent
                      ? const Icon(Icons.volume_up, color: Colors.blueAccent)
                      : Text(
                          '${idx + 1}',
                          style: const TextStyle(color: Colors.grey),
                        ),
                  title: Text(
                    song.title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isCurrent ? Colors.blueAccent : Colors.black87,
                      fontWeight:
                          isCurrent ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  subtitle: Text(
                    song.artist ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: () => _toggleFavorite(idx),
                        icon: Icon(
                          isFavorite ? Icons.favorite : Icons.favorite_border,
                          color: isFavorite ? Colors.redAccent : null,
                        ),
                      ),
                      IconButton(
                        onPressed: () => _removeSong(idx),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
                  onTap: () async {
                    await widget.onPlay(idx);
                    if (mounted) {
                      setState(() {
                        _currentIndex = idx;
                      });
                    }
                  },
                );
              },
            ),
    );
  }
}
