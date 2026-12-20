package com.lee;

import android.Manifest;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Message;
import android.util.Log;

import java.util.ArrayList;
import java.util.List;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugins.Api;
import io.flutter.plugins.FlutterEventPlugin;
import io.flutter.plugins.FlutterMethodPlugin;

public class MainActivity extends FlutterActivity{
    private final static String TAG = MainActivity.class.getSimpleName();
    private Handler handler;
    private MusicService myService;

    private boolean isBound = false;
    private FlutterEventPlugin eventPlugin;
    private FlutterMethodPlugin methodPlugin;

    // 定义 ServiceConnection
    private ServiceConnection connection = new ServiceConnection(){
        @Override
        public void onServiceConnected(ComponentName name, IBinder service) {
            Log.d(TAG, "MainActivity onServiceConnected Service 已绑定");
            myService = ((MusicService.LocalBinder) service).getService();
            isBound = true;
            // 绑定成功后调用 Service 方法
           // myService.doTask("来自 Activity 的请求");
            if (null != methodPlugin){
                methodPlugin.setMusicService(myService);
            }else{
                Log.e(TAG, "onCreate: methodPlugin==null");
            }
            if (null != eventPlugin){
                eventPlugin.setMusicService(myService);
            }else{
                Log.e(TAG, "onCreate: eventPlugin==null");
            }
        }

        @Override
        public void onServiceDisconnected(ComponentName name) {
            isBound = false;
            Log.d("MainActivity", "Service 解绑");
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Log.d(TAG,"MainActivity onCreate");
        requestRuntimePermissions();
        Intent intent = new Intent(this, MusicService.class);
        // 启动服务，保证 Activity 销毁/退到后台后播放不被中断
        startService(intent);
        bindService(intent,connection, Context.BIND_AUTO_CREATE);

    }

    private void requestRuntimePermissions() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return;
        List<String> permissions = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 33) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) {
                permissions.add(Manifest.permission.POST_NOTIFICATIONS);
            }
            if (checkSelfPermission(Manifest.permission.READ_MEDIA_AUDIO)
                    != PackageManager.PERMISSION_GRANTED) {
                permissions.add(Manifest.permission.READ_MEDIA_AUDIO);
            }
        } else {
            if (checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE)
                    != PackageManager.PERMISSION_GRANTED) {
                permissions.add(Manifest.permission.READ_EXTERNAL_STORAGE);
            }
        }
        if (!permissions.isEmpty()) {
            requestPermissions(permissions.toArray(new String[0]), 1001);
        }
    }

    @Override
    public void configureFlutterEngine(FlutterEngine flutterEngine) {
        Log.d(TAG,"MainActivity configureFlutterEngine");
        super.configureFlutterEngine(flutterEngine);
        methodPlugin = FlutterMethodPlugin.registerWith(flutterEngine);
        eventPlugin = FlutterEventPlugin.registerWith(flutterEngine);
       // extracted();
    }

    private void extracted() {
        handler = new Handler(Looper.myLooper()){
            @Override
            public void handleMessage(Message msg) {
                //super.handleMessage(msg);
                Api api = Api.getApi(msg.what);
                Log.d(TAG,"handleMessage Api=" + api.toString());
                if (null != methodPlugin){
                    methodPlugin.invokeMethod(api.name(),msg.obj);
                    if (null != eventPlugin){
                        eventPlugin.eventSink.success(msg.obj);
                    }else {
                        Log.d(TAG,"eventChannel == null");
                    }
                }else {
                    Log.d(TAG,"methodPlugin == null");
                }
                if (null != myService){

                }
            }
        };

    }

    @Override
    protected void onDestroy() {
        Log.d(TAG,"MainActivity onDestroy");
        super.onDestroy();
        // 解绑 service
        if(isBound){
            unbindService(connection);
            isBound = false;
        }
    }

    // UI 按钮点击示例
    public void onPlayClicked(int index) {
        if (isBound) {
       //     myService.player.play(index);
        }
    }

    public void onPauseClicked() {
        if (isBound) {
     //       myService.player.pause();
        }
    }
}
