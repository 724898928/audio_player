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
    await songlist.toggleFavorite(song);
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

  void _onReorderItem(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    songlist.moveSong(oldIndex, newIndex);
    if (!mounted) return;
    setState(() {
      _currentIndex = playStatus.currentIndex;
    });
  }

  void _pinToTop(int idx) {
    if (idx <= 0) return;
    songlist.pinToTop(idx);
    if (!mounted) return;
    setState(() {
      _currentIndex = playStatus.currentIndex;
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
          : ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: songs.length,
              onReorderItem: _onReorderItem,
              itemBuilder: (ctx, idx) {
                final song = songs[idx];
                final isCurrent = idx == _currentIndex;
                final isFavorite = song.isFavorite == true;
                return Column(
                  key: ObjectKey(song),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: isCurrent
                          ? const Icon(Icons.volume_up,
                              color: Colors.blueAccent)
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
                            tooltip: '置顶',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 36, minHeight: 36),
                            onPressed: idx == 0 ? null : () => _pinToTop(idx),
                            icon: const Icon(Icons.vertical_align_top),
                          ),
                          IconButton(
                            tooltip: isFavorite ? '取消收藏' : '收藏',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 36, minHeight: 36),
                            onPressed: () => _toggleFavorite(idx),
                            icon: Icon(
                              isFavorite
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: isFavorite ? Colors.redAccent : null,
                            ),
                          ),
                          IconButton(
                            tooltip: '移除',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 36, minHeight: 36),
                            onPressed: () => _removeSong(idx),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Tooltip(
                            message: '拖动调整播放顺序',
                            child: ReorderableDragStartListener(
                              index: idx,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6),
                                child: Icon(Icons.drag_handle,
                                    color: Colors.grey),
                              ),
                            ),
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
                    ),
                    const Divider(height: 1),
                  ],
                );
              },
            ),
    );
  }
}
