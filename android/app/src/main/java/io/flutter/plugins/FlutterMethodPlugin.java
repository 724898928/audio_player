package io.flutter.plugins;

import android.os.Build;
import android.util.Log;

import androidx.annotation.RequiresApi;

import com.lee.MusicService;
import com.lee.MusicUtils;

import java.util.ArrayList;
import java.util.List;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public class FlutterMethodPlugin implements MethodChannel.MethodCallHandler, CallBack {

    private static final String TAG = FlutterMethodPlugin.class.getSimpleName();

    static String CALL_NATIVE_CHANNEL = "com.lee/call_native";

    private static MethodChannel methodChannel;

    private MusicService musicService;

    private static class PendingCall {
        final MethodCall call;
        final MethodChannel.Result result;

        PendingCall(MethodCall call, MethodChannel.Result result) {
            this.call = call;
            this.result = result;
        }
    }

    private final List<PendingCall> pendingCalls = new ArrayList<>();

    private FlutterMethodPlugin() {
    }

    public void setMusicService(MusicService musicService) {
        this.musicService = musicService;
        if (null != musicService && !pendingCalls.isEmpty()) {
            List<PendingCall> calls = new ArrayList<>(pendingCalls);
            pendingCalls.clear();
            for (PendingCall pending : calls) {
                handleCall(pending.call, pending.result);
            }
        }
    }

    // 调用Flutter端方法, 无返回值
    public void invokeMethod(String method, Object o) {
        methodChannel.invokeMethod(method, o);
    }

    //android调用FLutter端方法, 有返回值
    public void invokeMethod(String method, Object o, MethodChannel.Result result) {
        methodChannel.invokeMethod(method, o, result);
    }


    @RequiresApi(api = Build.VERSION_CODES.GINGERBREAD_MR1)
    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        Log.d(TAG, "onMethodCall call: " + call);
        if (null == musicService) {
            Log.w(TAG, "onMethodCall: musicService not connected yet, queue " + call.method);
            pendingCalls.add(new PendingCall(call, result));
            return;
        }
        handleCall(call, result);
    }

    @RequiresApi(api = Build.VERSION_CODES.GINGERBREAD_MR1)
    private void handleCall(MethodCall call, MethodChannel.Result result) {
        Object res = null;
        Log.i(TAG, "configureFlutterEngine onMethodCall come from flutter reqPara: call.method: " + call.method + ", arguments : " + call.arguments);
        if (null != musicService) {
            if (call.method.equals("SetPlayList")) {
                ArrayList<String> arguments = (ArrayList<String>) call.arguments;
                Log.i(TAG, "来自flutter songs : " + arguments);
                if (null != musicService) {
                    musicService.setPlaylist(arguments);
                } else {
                    Log.e(TAG, "onMethodCall: musicService==null");
                }
                // res = "这个是来自native的问候! SetPlayList";
            }else   if (call.method.equals("AddSongs")) {
                ArrayList<String> arguments = (ArrayList<String>) call.arguments;
                Log.i(TAG, "来自flutter songs : " + arguments);
                if (null != musicService) {
                    musicService.addSongs(arguments);
                } else {
                    Log.e(TAG, "onMethodCall: musicService==null");
                }
                // res = "这个是来自native的问候! SetPlayList";
            } else if (call.method.equals("UpdateSong")) {
                List<Object> para = call.arguments();
                if (para.size() >= 2) {
                    int idx = (int) para.get(0);
                    String url = (String) para.get(1);
                    musicService.updateSong(idx, url);
                }
            } else if (call.method.equals("Play")) {
                List<Object> para = call.arguments();
                if (para.size() > 0) {
                    int idx = (int) para.get(0);
                    if (null != musicService) {
                        musicService.play(idx);
                    } else {
                        Log.e(TAG, "onMethodCall: musicService==null");
                    }
                    //    res = "这个是来自native的问候!  play idx:" + idx;
                } else {
                    Log.e(TAG, "idx == null");
                }

            }else if (call.method.equals("DelSong")) {
                List<Object> para = call.arguments();
                if (para.size() > 0) {
                    int idx = (int) para.get(0);
                    if (null != musicService) {
                        musicService.delSong(idx);
                    } else {
                        Log.e(TAG, "onMethodCall: musicService==null");
                    }
                    //    res = "这个是来自native的问候!  play idx:" + idx;
                } else {
                    Log.e(TAG, "idx == null");
                }

            } else if (call.method.equals("SongMetadata")) {
                List<Object> para = call.arguments();
                if (para.size() > 0) {
                    String path = (String) para.get(0);
                    if (null != musicService) {
                       //res = MusicUtils.getSongMetadata(path);
                       res = musicService.getSongMetadata(path);
                    } else {
                        Log.e(TAG, "onMethodCall: musicService==null");
                    }
                    //    res = "这个是来自native的问候!  play idx:" + idx;
                } else {
                    Log.e(TAG, "idx == null");
                }

            } else if (call.method.equals("GetCurrentInfo")) {
                res = musicService.getCurrentInfo();
            } else if (call.method.equals("Next")) {
                musicService.next();
            } else if (call.method.equals("Previous")) {
                musicService.previous();
            } else if (call.method.equals("Pause")) {
                musicService.pause();
            } else if (call.method.equals("Stop")) {
                musicService.stop();
            } else if (call.method.equals("ClearPlaylist")) {
                musicService.clearPlaylist();
            } else if (call.method.equals("PlayMode")) {
                List<Object> para = call.arguments();
                if (para.size() > 0) {
                    int idx = (int) para.get(0);
                    musicService.setMode(idx);
                } else {
                    Log.e(TAG, "PlayMode == null");
                }
            }else if (call.method.equals("Seek")) {
                List<Object> para = call.arguments();
                if (para.size() > 0) {
                    Object arg = para.get(0);
                    long pross;
                    if (arg instanceof Number) {
                        pross = ((Number) arg).longValue();
                    } else {
                        pross = (long) Double.parseDouble(String.valueOf(arg));
                    }
                    musicService.seek(pross);
                } else {
                    Log.e(TAG, "Seek == null");
                }
            }else if (call.method.equals("Speed")) {
                List<Object> para = call.arguments();
                if (para.size() > 0) {
                    float pross = ((Number) para.get(0)).floatValue();
                    musicService.setSpeed(pross);
                } else {
                    Log.e(TAG, "Speed == null");
                }
            }else if (call.method.equals("Volume")) {
                List<Object> para = call.arguments();
                if (para.size() > 0) {
                    float pross = ((Number) para.get(0)).floatValue();
                    musicService.setVolume(pross);
                } else {
                    Log.e(TAG, "Volume == null");
                }
            }else if (call.method.equals("TotalLen")) {
                res = musicService.totalLen();
            }
        } else {
            Log.e(TAG, "onMethodCall: musicService==null");
        }
        result.success(res);
    }

    public static FlutterMethodPlugin registerWith(FlutterEngine flutterEngine) {
        methodChannel = new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CALL_NATIVE_CHANNEL);
        FlutterMethodPlugin myFlutterPlugin = new FlutterMethodPlugin();
        methodChannel.setMethodCallHandler(myFlutterPlugin);
        return myFlutterPlugin;
    }

    @Override
    public void call(Object obj) {
        Log.d(TAG, "callByAndroid obj" + obj.toString());
        //  this.invokeMethod("callByAndroid",obj);
    }
}
