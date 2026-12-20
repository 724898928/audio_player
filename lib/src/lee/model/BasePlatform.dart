import 'package:flutter/material.dart';

import 'Song.dart';

/// 歌曲平台统一抽象。
/// 实现类：MiGu、Kuwo、Kugou、Netease。
abstract class BasePlatform {
  /// 平台标识（用于标记、持久化）
  String get platformTag;

  /// 平台显示名称（用于 UI 展示）
  String get platformName;

  /// 搜索歌曲，返回平台解析后的搜索结果列表。
  Future<List<SearchSong>> doGetSongs(String songName, int pageNo, int pageSize);

  /// 解析真实播放地址（直链 / 302 重定向最终地址）。
  /// 失败或受限时返回 null。
  Future<String?> getPlayUrl(SearchSong song);

  /// 解析歌词（LRC 文本），不支持返回 null。
  Future<String?> getLyric(SearchSong song);

  /// 获取封面图地址。
  String? getSongPic(SearchSong song, {String? size});

  /// 默认的结果列表控件。
  Widget getWidget(
      BuildContext ctx, Function(int, dynamic) callback, List<SearchSong> results);
}