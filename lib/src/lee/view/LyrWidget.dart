import 'dart:collection';

import 'package:audio_player/src/lee/common/PlayStatus.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:flutter/material.dart';

class LyrWidget extends StatefulWidget {
  const LyrWidget({super.key});

  @override
  State<LyrWidget> createState() => LyrWidgetState();
}

class LyrWidgetState extends State<LyrWidget> {
  static const double _itemHeight = 47;
  static const double _normalFontSize = 18;
  static const double _currentFontSize = 24;
  static const Duration _tick = Duration(milliseconds: 500);

  final ScrollController _scrollController = ScrollController();
  PlayStatus playState = PlayStatus.getInstance();

  int _currentLyricIndex = -1;
  double _viewHeight = 0;

  LinkedHashMap<int, List<Lyric>>? _cachedLyrics;
  List<int>? _lyricKeys;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 由外部（播放器）触发歌词同步更新
  void update() {
    if (!mounted) return;
    final lyrics = playState.lyrics;
    if (lyrics == null || lyrics.isEmpty) return;

    final newIndex = _resolveCurrentIndex();
    if (newIndex == _currentLyricIndex) return;

    _currentLyricIndex = newIndex;
    setState(_scrollToCurrentLyric);
  }

  Future<void> clear() async {
    _cachedLyrics = null;
    _lyricKeys = null;
    _currentLyricIndex = -1;
    if (mounted) {
      setState(() {
        playState.setLyrics = null;
        playState.setCurrentlrcUrl = null;
      });
    }
  }

  int _resolveCurrentIndex() {
    final lyrics = playState.lyrics;
    if (lyrics == null || lyrics.isEmpty) return -1;

    // 换歌了重新建立缓存
    if (!identical(_cachedLyrics, lyrics) || _lyricKeys == null) {
      _cachedLyrics = lyrics;
      _lyricKeys = lyrics.keys.toList();
      _currentLyricIndex = -1;
    }

    final keys = _lyricKeys!;
    final playTime = playState.playTime;
    if (playTime == null) return _currentLyricIndex;

    final currentTick = playTime.inMilliseconds ~/ _tick.inMilliseconds;

    // 找到最后一个时间戳 <= 当前播放时间的歌词行
    int index = 0;
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] <= currentTick) {
        index = i;
      } else {
        break;
      }
    }
    return index;
  }

  void _scrollToCurrentLyric() {
    // 视图尚未布局或尚未挂载滚动条，等下一次更新再滚动
    if (_viewHeight <= 0 || !_scrollController.hasClients) return;

    final topPadding = MediaQuery.of(context).padding.top;
    // 目标位置：让当前歌词行居中偏上（下方留两行预览），补偿刘海安全区
    final targetPosition = _currentLyricIndex * _itemHeight;
    final target = (targetPosition - (_viewHeight / 2 - 2 * _itemHeight) + topPadding / 2)
        .clamp(0.0, double.infinity);

    // 切歌/首行时直接定位，避免不必要的滚动动画
    if (_currentLyricIndex <= 1) {
      _scrollController.jumpTo(target);
      return;
    }

    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
    );
  }

  Widget _buildLyricsList() {
    final lyrics = playState.lyrics;
    if (lyrics == null || lyrics.isEmpty) {
      return const Center(
        child: Text(
          "暂无歌词",
          style: TextStyle(color: Colors.white54, fontSize: 16),
        ),
      );
    }

    final topPadding = MediaQuery.of(context).padding.top;

    return ListView.builder(
      controller: _scrollController,
      padding: EdgeInsets.symmetric(horizontal: 20).copyWith(
        top: _viewHeight / 2 + topPadding / 2,
        bottom: _viewHeight / 2,
      ),
      itemCount: lyrics.length,
      itemBuilder: (context, index) {
        final isCurrent = index == _currentLyricIndex;
        final text = lyrics.values.elementAt(index).first.text;
        return Center(
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            style: TextStyle(
              fontSize: isCurrent ? _currentFontSize : _normalFontSize,
              color: isCurrent ? Colors.white : Colors.white70,
              fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: Text(text),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, constraints) {
      _viewHeight = constraints.maxHeight;
      return _buildLyricsList();
    });
  }
}