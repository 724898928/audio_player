import 'package:audio_player/src/lee/common/PlayUtils.dart';
import 'package:audio_player/src/lee/model/SongList.dart';
import 'package:audio_player/src/lee/model/MiGu.dart';
import 'package:audio_player/src/lee/model/Kuwo.dart';
import 'package:audio_player/src/lee/model/Kugou.dart';
import 'package:audio_player/src/lee/model/Netease.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import '../common/Utils.dart';
import '../component/CheckBoxList.dart';
import '../model/BasePlatform.dart';
import '../model/Song.dart';
import 'package:flutter_toastr/flutter_toastr.dart';

class Search extends StatefulWidget {
  const Search({super.key});

  @override
  State<Search> createState() => _SearchState();
}

class _SearchState extends State<Search> {
  BasePlatform platformTools = MiGu.getInstance();
  Songlist songlist = Songlist.getInstance();
  Widget container = Container();
  Widget? proSongs;
  bool selectAll = false;
  late List<BasePlatform> platformList = [
    MiGu.getInstance(),
    Kuwo.getInstance(),
    Kugou.getInstance(),
    Netease.getInstance(),
  ];
  static const int _pageSize = 20;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<SearchSong> _searchResults = [];
  List<String> _searchHistory = ["流行音乐", "古典钢琴", "周杰伦"];
  List<String> _hotSearches = ["排行榜", "新歌速递", "经典老歌", "电子音乐"];
  bool _isSearching = false;
  bool _isLoadingMore = false;
  bool _hasMore = false;
  int _currentPage = 0;
  int _searchToken = 0;
  String? _lastQuery;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _performSearch() async {
    var words = _searchController.text.trim();
    if (words.isEmpty) {
      _showToast("请输入搜索内容");
      return;
    }
    final token = ++_searchToken;
    setState(() {
      _isSearching = true;
      _searchResults.clear();
      _isLoadingMore = false;
      _hasMore = false;
      _currentPage = 0;
    });
    final results = await platformTools.doGetSongs(words, 1, _pageSize);
    if (!mounted || token != _searchToken) return;
    setState(() {
      _isSearching = false;
      _searchResults = results;
      _currentPage = 1;
      _hasMore = results.length >= _pageSize;
      _lastQuery = words;
      if (!_searchHistory.contains(words)) {
        _searchHistory.insert(0, words);
      }
    });
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_isSearching || _isLoadingMore || !_hasMore) return;
    final words = _lastQuery;
    if (words == null || words.isEmpty) return;
    final platform = platformTools;
    final token = _searchToken;
    final nextPage = _currentPage + 1;
    setState(() => _isLoadingMore = true);
    final results = await platform.doGetSongs(words, nextPage, _pageSize);
    if (!mounted || token != _searchToken) return;
    setState(() {
      _isLoadingMore = false;
      _currentPage = nextPage;
      final known = _searchResults.map(_resultKey).toSet();
      for (final item in results) {
        if (known.add(_resultKey(item))) {
          _searchResults.add(item);
        }
      }
      _hasMore = results.length >= _pageSize;
    });
  }

  String _resultKey(SearchSong song) {
    final platformTag = song.platform?.platformTag ?? '';
    final id = song.id ?? song.hash ?? song.rid ?? song.songId;
    if (id != null && id.isNotEmpty) return '$platformTag:$id';
    final singers = (song.singers ?? [])
        .map((e) =>
            e is Map ? (e['name']?.toString() ?? '') : (e?.toString() ?? ''))
        .join(',');
    return '$platformTag:${song.name ?? ''}:$singers';
  }

  void _handleSearchInput(String value) {
    _searchToken++;
    setState(() {
      _isSearching = value.isNotEmpty;
      _lastQuery = null;
      _isLoadingMore = false;
      _hasMore = false;
      _currentPage = 0;
      if (value.isEmpty) {
        _searchResults.clear();
      }
    });
  }

  void _onPlatformSelected(BasePlatform platform) {
    if (platform == platformTools) return;
    _searchToken++;
    setState(() {
      platformTools = platform;
      _searchResults.clear();
      _lastQuery = null;
      _isLoadingMore = false;
      _hasMore = false;
      _currentPage = 0;
    });
  }

  Widget _buildPlatformSelector() {
    return PopupMenuButton<BasePlatform>(
      tooltip: "选择音乐平台",
      onSelected: _onPlatformSelected,
      itemBuilder: (ctx) => platformList
          .map((p) => PopupMenuItem(
                value: p,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      p == platformTools ? Icons.radio_button_checked : Icons.library_music,
                      size: 18,
                      color: p == platformTools ? Colors.blueAccent : Colors.grey,
                    ),
                    const SizedBox(width: 8),
                    Text(p.platformName),
                  ],
                ),
              ))
          .toList(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.language, size: 16),
            const SizedBox(width: 4),
            Text(
              platformTools.platformName,
              style: const TextStyle(fontSize: 13, color: Colors.black87),
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return TextField(
      controller: _searchController,
      autofocus: true,
      decoration: InputDecoration(
        hintText: "搜索歌曲、歌手、专辑...",
        border: InputBorder.none,
        suffixIcon: IconButton(
          icon: const Icon(Icons.search),
          onPressed: _performSearch,
        ),
      ),
      onChanged: (value) => _handleSearchInput(value),
      onSubmitted: (value) => _performSearch(),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    _searchToken++;
    setState(() {
      _searchResults.clear();
      _isSearching = false;
      _isLoadingMore = false;
      _hasMore = false;
      _currentPage = 0;
      _lastQuery = null;
    });
  }

  _showToast(String msg, {int? duration, int? position}) {
    FlutterToastr.show(msg, context,
        duration: duration,
        position: position,
        backgroundColor: Colors.blueAccent);
  }

  Widget _buildOnlineImage(SearchSong song) {
    final cover = song.imgItems?.isNotEmpty == true
        ? song.imgItems!.first['img']?.toString()
        : null;
    if (cover == null || cover.isEmpty) {
      return SizedBox(
        width: 50,
        height: 50,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.music_note, color: Colors.grey),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        cover,
        width: 50,
        height: 50,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => SizedBox(
          width: 50,
          height: 50,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.music_note, color: Colors.grey),
          ),
        ),
      ),
    );
  }

  Widget _buildResultItem(SearchSong song) {
    final artist = song.proSong?.artist ?? '';
    final album = song.proSong?.album ?? '';
    return ListTile(
      leading: _buildOnlineImage(song),
      title: Row(
        children: [
          Flexible(
            child: Text(song.name ?? '', overflow: TextOverflow.ellipsis),
          ),
          if (song.platform != null) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.blue[50],
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.blue.shade100),
              ),
              child: Text(
                song.platform!.platformName,
                style: const TextStyle(fontSize: 10, color: Colors.blueAccent),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        "$artist · $album",
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Container(
        padding: EdgeInsets.zero,
        alignment: Alignment.centerRight,
        height: 30,
        width: 90,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 30,
              child: IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 30,
                  onPressed: () async {
                    final path = await FilePicker.platform.getDirectoryPath();
                    if (null != path && path.isNotEmpty) {
                      await song.getPlaySong();
                      if (song.proSong?.url == null || song.proSong!.url!.isEmpty) {
                        _showToast("无法获取播放地址",
                            position: FlutterToastr.center);
                        return;
                      }
                      await Utils.download(song.proSong?.url, path, song.name!,
                          callBack: (v) {
                        if (v) {
                          _showToast("Download successfully!",
                              position: FlutterToastr.center);
                        }
                      });
                    }
                  },
                  icon: const Icon(Icons.download)),
            ),
            CheckBoxWidget(
              isCheck: song.selected ?? false,
              callback: (v) async {
                song.selected = !song.selected!;
                print("song.proSong  song.proSong:${song.proSong}");
                if (song.selected!) {
                  // getPlaySong 内部会在解析到真实地址后才加入播放列表，这里不能再次调用 add
                  int idx = await song.getPlaySong();
                  if (idx < 0) {
                    song.selected = false;
                    _showToast("无法获取播放地址",
                        position: FlutterToastr.center);
                  }
                } else {
                  Songlist.getInstance().remove(song.proSong!);
                }
              },
            ),
            SizedBox(
                width: 30,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 30,
                  icon: const Icon(Icons.play_circle_outline),
                  onPressed: () => _playSong(song),
                ))
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Colors.blueGrey,
        ),
      ),
    );
  }

  Widget _buildTagList(List<String> tags) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: tags.map((tag) => _buildTagItem(tag)).toList(),
    );
  }

  Widget _buildTagItem(String text) {
    return GestureDetector(
      onTap: () => _onTagSelected(text),
      child: Chip(
        label: Text(text),
        backgroundColor: Colors.blue[50],
        shape: StadiumBorder(
          side: BorderSide(color: Colors.blue.shade100),
        ),
      ),
    );
  }

  Widget _buildEmptyResult() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.search_off, size: 64, color: Colors.grey),
          const SizedBox(height: 12),
          Text(
            '「$_lastQuery」没有找到结果',
            style: const TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 4),
          Text(
            '尝试切换到其他音乐平台',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults() {
    final showFooter = _hasMore || _isLoadingMore;
    return ListView.separated(
      key: ValueKey(_searchToken),
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: _searchResults.length + (showFooter ? 1 : 0),
      separatorBuilder: (context, index) => const Divider(height: 24),
      itemBuilder: (context, index) {
        if (index < _searchResults.length) {
          final item = _searchResults[index];
          return _buildResultItem(item);
        }
        if (_isLoadingMore) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return Center(
          child: TextButton(
            onPressed: _loadMore,
            child: const Text("加载更多"),
          ),
        );
      },
    );
  }

  Widget _buildHistoryItem(String text) {
    return ListTile(
      leading: const Icon(Icons.history, color: Colors.grey),
      title: Text(text),
      trailing: IconButton(
        icon: const Icon(Icons.close, size: 18),
        onPressed: () => _removeHistoryItem(text),
      ),
      onTap: () => _onHistorySelected(text),
    );
  }

  Widget _buildHistoryList() {
    return Column(
      children:
          _searchHistory.map((history) => _buildHistoryItem(history)).toList(),
    );
  }

  void _onTagSelected(String tag) {
    _searchController.text = tag;
    _performSearch();
  }

  void _onHistorySelected(String text) {
    _searchController.text = text;
    _performSearch();
  }

  void _removeHistoryItem(String text) {
    setState(() => _searchHistory.remove(text));
  }

  Future<void> _playSong(SearchSong song) async {
    song.selected = !song.selected!;
    if (song.selected!) {
      int idx = songlist.proPlaySongList.indexOf(song.proSong!);
      final storedUrl =
          idx >= 0 ? (songlist.proPlaySongList[idx].url ?? "") : "";
      // 已存在但地址为空（如旧版本残留），重新解析并原地更新
      if (storedUrl.isEmpty) {
        idx = await song.getPlaySong();
      }
      if (idx < 0) {
        _showToast("无法获取播放地址", position: FlutterToastr.center);
        return;
      }
      await PlayUtils.toPlay(idx: idx);
    }
  }

  Widget _buildBodyContent() {
    if (_isSearching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_searchResults.isNotEmpty) {
      return _buildSearchResults();
    }
    if (_lastQuery != null) {
      return _buildEmptyResult();
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildSectionTitle("热门搜索"),
        _buildTagList(_hotSearches),
        const SizedBox(height: 24),
        _buildSectionTitle("搜索历史"),
        _buildHistoryList(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _buildSearchBar(),
        actions: [
          _buildPlatformSelector(),
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: _clearSearch,
          )
        ],
      ),
      body: _buildBodyContent(),
    );
  }
}