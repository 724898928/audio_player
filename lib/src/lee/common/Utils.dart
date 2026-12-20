import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audio_player/src/lee/common/DatabaseHelper.dart';
import 'package:audio_player/src/lee/common/PlayUtils.dart';
import 'package:audio_player/src/lee/model/Song.dart';
import 'package:audio_player/src/lee/model/SongList.dart';
import 'package:chinese_codec/chinese_codec.dart' as chinese;
import 'package:dio/io.dart';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';

class Utils {
  static final dio = Dio(BaseOptions(
    contentType: "application/x-www-form-urlencoded; charset=utf-8",
  ))
    ..httpClientAdapter = IOHttpClientAdapter(createHttpClient: () {
      final HttpClient client =
          HttpClient(context: SecurityContext(withTrustedRoots: false));
      client.badCertificateCallback = (cert, host, port) => true;
      return client;
    }, validateCertificate: (cert, host, port) {
      return true;
    });

  static final option = Options(
    headers: {
      "contentType":
          "application/x-www-form-urlencoded; charset=utf-8", // set content-type
    },
  );

  static Future<dynamic> get(String url, {Map<String, dynamic>? qp}) async {
    try {
      var response = await dio.get(url);
      //  print("response: " + response.toString());
      return '$response';
    } catch (e) {
      print(e);
    }
  }

  static String _decodeTextBytes(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes.sublist(2), true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes.sublist(2), false);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      try {
        return const chinese.GbkCodec(allowInvalid: true).decode(bytes);
      } catch (_) {
        return utf8.decode(bytes, allowMalformed: true);
      }
    }
  }

  static String _decodeUtf16(List<int> bytes, bool littleEndian) {
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add(littleEndian
          ? bytes[i] | (bytes[i + 1] << 8)
          : (bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  /// 获取原始响应文本（ResponseType.plain，不校验状态码）。
  /// 同时支持读取本地文本文件（如本地歌曲的 .lrc 歌词）。
  static Future<String?> getRaw(String url, {Map<String, String>? headers}) async {
    final lower = url.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      try {
        final filePath = lower.startsWith('file://')
            ? Uri.parse(url).toFilePath()
            : url;
        final file = File(filePath);
        if (await file.exists()) {
          return _decodeTextBytes(await file.readAsBytes());
        }
      } catch (e) {
        print("getRaw local file error: $url -> $e");
        return null;
      }
    }
    try {
      final response = await dio.get<String>(
        url,
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      return response.data;
    } catch (e) {
      print("getRaw error: $url -> $e");
      return null;
    }
  }

  /// GET 并解析 JSON 对象，失败返回 null。
  static Future<Map<String, dynamic>?> getJson(String url,
      {Map<String, String>? headers}) async {
    final raw = await getRaw(url, headers: headers);
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map<String, dynamic> ? value : null;
    } catch (e) {
      print("getJson decode error: $url -> $e");
      return null;
    }
  }

  /// 手动跟踪 302/301 重定向链路，返回最终可达 URL（不放行跟临时跳转）。
  /// 用于网易云等"外链需重定向"的播放地址。
  static Future<String?> resolveRedirect(String url,
      {Map<String, String>? headers}) async {
    var current = url;
    for (var i = 0; i < 12; i++) {
      try {
        final response = await dio.get(
          current,
          options: Options(
            headers: headers,
            followRedirects: false,
            validateStatus: (_) => true,
          ),
        );
        final location = response.headers.value('location');
        if (location == null || location.isEmpty) return current;
        current = location.startsWith('http')
            ? location
            : Uri.parse(current).resolve(location).toString();
      } catch (e) {
        print("resolveRedirect error: $current -> $e");
        return null;
      }
    }
    return current;
  }

  static Future<dynamic> download(String? url, String? path, String fileName,
      {ValueChanged? callBack}) async {
    final savePath = '${path}/$fileName.mp3';
    print("download url: $url, savePath :$savePath");
    if (null != url && null != savePath) {
      try {
        var response = await dio.download(
          url!,
          savePath,
          onReceiveProgress: (received, total) {
            if (total <= 0) return;
            var pross = (received / total * 100).toStringAsFixed(0);
            print("Downloading: $pross% , total:${total}, received:$received");
            if ('$pross' == '100') {
              callBack?.call(true);
            }
          },
        );
        //  print("response: " + response.toString());
        return '$response';
      } catch (e) {
        print(e);
      }
    }
    return callBack?.call(false);
  }

  static Future<T?> fastDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
  }) {
    return Navigator.of(context).push<T>(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black54,
        // 背景遮罩颜色
        pageBuilder: (BuildContext context, _, __) {
          return builder(context);
        },
        transitionDuration: Duration(milliseconds: 0),
        // 打开动画时间 0
        reverseTransitionDuration: Duration(milliseconds: 0), // 关闭动画时间 0
      ),
    );
  }

  static Future<void> cancelDialog(BuildContext context,
      {required children}) async {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => AlertDialog(
        content: children,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
            child: Text("Ok"),
          ),
        ],
      ),
    );
  }

  static Future<void> toShowDialog(BuildContext context,
      {required children}) async {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return SimpleDialog(
          backgroundColor: Colors.blueAccent,
          children: children,
        );
      },
    );
  }

  static Future<void> showListDialog(BuildContext context, List<ProSong> songs,
      AsyncValueChanged callback) async {
    toShowDialog(context, children: [
      StatefulBuilder(builder: (context, setState) {
        return Container(
            height: 500,
            width: 300,
            child: ListView.separated(
                shrinkWrap: true,
                itemBuilder: (ctx, idx) {
                  return Container(
                    height: 30,
                    padding:  EdgeInsets.only(left: 10.0,top: 0.0,right: 0.0,bottom: 0.0),
                    child: Row(
                    children: [
                      Expanded(flex: 6, child: GestureDetector(
                    onTap: () async {
                    await callback(idx);
                    },
                    child: Text(
                        '${songs[idx].title.toString()}  ${songs[idx].artist.toString()}',overflow: TextOverflow.ellipsis),)),
                     Expanded(flex: 1, child:  IconButton(
                         onPressed: () async{
                           songs[idx].isFavorite = !songs[idx].isFavorite!;
                           await DatabaseHelper.instance.upsertSong(songs[idx]);
                           setState(() {});
                         },
                         icon: Icon(songs[idx].isFavorite == true
                             ? Icons.favorite
                             : Icons.favorite_border))),
                      Expanded(flex: 1, child: IconButton(onPressed: ()async{
                        await Songlist.getInstance().remove(songs[idx]);
                        setState(() {});
                      }, icon: Icon(Icons.remove_circle_outline)))

                    ],
                  ),) ;
                },
                separatorBuilder: (ctx, i) {
                  return Divider();
                },
                itemCount: songs.length));
      })
    ]);
  }
//
// Future<List<dynamic>> getSongsMetaData(List<String> songs) async {
//   var metas = songs.map((e) async {
//     final metadata = await MetadataRetriever.fromFile(File(e));
//     return metadata;
//   }).toList();
//   return metas;
// }
}

extension DurationX on Duration {
  String toFormattedString() {
    return //'${inHours.toString().padLeft(2, '0')}:'
        '${(inMinutes % 60).toString().padLeft(2, '0')}:'
            '${(inSeconds % 60).toString().padLeft(2, '0')}';
  }
}
