import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_player/src/lee/common/Utils.dart';
import 'package:audio_player/src/lee/model/Song.dart';

import '../../rust/api/simple.dart';
import '../../rust/music_service.dart';
import 'InteractUtil.dart';

typedef AsyncValueChanged = Future<dynamic> Function(dynamic);

class PlayUtils {
  // 控制是否使用android库
  static bool isChange = true;

  static bool _positionStreamStarted = false;
  static Timer? _positionTimer;

  static bool get _usePullMode => Platform.isAndroid && isChange;

  static Future<dynamic> hget(String url) async {
    return jsonDecode(await Utils.get(url));
  }

  /// 启动播放进度推送。
  /// - Android：原生播放器只能轮询，使用定时器定时拉取。
  /// - 桌面端：Rust 端内置定时推送，这里只需订阅一次，避免每 500ms
  ///   重复创建 StreamSink 造成的不必要开销。
  static void startPositionFeed({required AsyncValueChanged onPosition}) {
    if (_usePullMode) {
      _positionTimer ??= Timer.periodic(Duration(milliseconds: 500), (_) async {
        await getPosition(callback: (v) async {
          if (null != v && v.toString().isNotEmpty) {
            await onPosition(v);
          }
        });
      });
    } else if (!_positionStreamStarted) {
      _positionStreamStarted = true;
      getPos().listen((v) async {
        if (null != v && v.toString().isNotEmpty) {
          await onPosition(v);
        }
      });
    }
  }

  static Future<dynamic> getPosition({AsyncValueChanged? callback}) async {
    if (_usePullMode) {
      return await InteractUtil.instance
          .androidExe("GetCurrentInfo", []).then((v) async {
        await callback?.call(v);
      });
    } else {
      // 桌面端进度由 Rust 主动推送，不需要再次创建订阅
      return null;
    }
  }

  static Future<dynamic> playerThread(
      {required List<String> songs,
      required BigInt idx,
      AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      // InteractUtil.instance.addListener();
    } else {
      return await playerThreadRun(songs: songs, idx: idx).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toNext({AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Next", []);
    } else {
      return await nextSong().listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toPrevious({AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Previous", []);
    } else {
      return await previousSong().listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> setList2Player(
      {required List<String> songs, AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("SetPlayList", songs);
    } else {
      return await setPlaylist(songs: songs).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> addSongList(
      {required List<String> songs, AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("AddSongs", songs);
    } else {
      return await addSongs(songs: songs).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> updateSong(
      {required int idx, required String url}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("UpdateSong", [idx, url]);
    } else {
      return null;
    }
  }

  static Future<dynamic> removeSong(int idx) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("DelSong", [idx]);
    } else {
      return await delSong(idx: BigInt.from(idx));
    }
  }

  static Future<dynamic> toPause({AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Pause", []);
    } else {
      return await pause().listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toStop(AsyncValueChanged callback) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Stop", []);
    } else {
      return await stop().listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toPlay(
      {required int idx, AsyncValueChanged? callback}) async {
    if (idx < 0) idx = 0;
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Play", [idx]);
    } else {
      return await play(idx: BigInt.from(idx)).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toPlayMode(
      {required PlayMode mode, AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("PlayMode", [mode.index]);
    } else {
      return await setPlayMode(mode: mode).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toSeek(
      {required double tm, AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Seek", [tm]);
    } else {
      print("toSeek :$tm");
      return await seek(tm: tm).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toSpeed(
      {required double s, AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Speed", [s]);
    } else {
      return await setSpeed(v: s).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> toVolume(
      {required double s, AsyncValueChanged? callback}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("Volume", [s]);
    } else {
      return await setVolume(v: s).listen((v) async {
        await callback?.call(v);
      });
    }
  }

  static Future<dynamic> totalLen() async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("TotalLen", []);
    } else {
      return await getTotalLen();
    }
  }

  static Future<String> songMetadata({required String filePath}) async {
    if (Platform.isAndroid && isChange) {
      return await InteractUtil.instance.androidExe("SongMetadata", [filePath]);
    } else {
      return await getSongMetadata(filePath: filePath);
    }
  }
}
