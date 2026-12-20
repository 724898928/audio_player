package com.lee;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Binder;
import android.os.Build;
import android.os.IBinder;
import android.util.Log;

import androidx.annotation.RequiresApi;
import androidx.core.app.NotificationCompat;
import androidx.media3.session.MediaStyleNotificationHelper;

import com.lee.audio_player.R;

import java.util.ArrayList;
import java.util.List;

import io.flutter.embedding.engine.FlutterEngine;

public class MusicService extends Service {
    private final static String TAG = MusicService.class.getSimpleName();
    private final static String CHANNEL_ID = "music_playback";
    private final static int NOTIFICATION_ID = 1001;

    public final static String ACTION_TOGGLE_PLAY = "com.lee.action.TOGGLE_PLAY";
    public final static String ACTION_NEXT = "com.lee.action.NEXT";
    public final static String ACTION_PREVIOUS = "com.lee.action.PREVIOUS";

    private FlutterEngine mEngine;

    private AudioPlayer player;
    private boolean isForeground = false;
    private final IBinder binder = new LocalBinder();
    // Binder 子类，用于向 Activity 暴露 Service 实例

    public class LocalBinder extends Binder {
        public MusicService getService() {
            return MusicService.this;
        }
    }


    @Override
    public void onCreate() {
        super.onCreate();
        createNotificationChannel();
        player = new AudioPlayer(this);
        player.setPlaybackListener(new AudioPlayer.PlaybackListener() {
            @Override
            public void onPlaybackStateChanged() {
                updateNotification();
            }
        });
        Log.d(TAG, "MusicService onCreate ");
    }
    // 暴露给客户端的控制方法
    public void setPlaylist(ArrayList<String> list) {
        player.setPlaylist(list);
    }
    public void addSongs(ArrayList<String> list) {
        player.addSongs(list);
    }

    public void updateSong(int idx, String url) {
        player.updateSong(idx, url);
    }

    public void clearPlaylist() {
        player.clearPlaylist();
    }
    public void play(int idx) {
        player.play(idx);
    }
    public void delSong(int idx) {
        player.delSong(idx);
    }
    public void pause() {
        player.pause();
    }
    public void resume() {
        player.resume();
    }
    public void next() {
        player.next();
    }
    public void previous() {
        player.previous();
    }
    public void setMode(int mode) {
        player.setPlayMode(PlayMode.fromId(mode));
    }
    public void seek(long pos) {
        player.seek(pos);
    }
    public void stop() {
        player.stop();
    }
    public void setSpeed(float speed) {
        player.setSpeed(speed);
    }
    public void setVolume(float speed) {
        player.setVolume(speed);
    }
    public boolean isPlaying() {
        return player.isPlaying();
    }
    // 供 Activity 调用的方法

    public String getCurrentInfo(){
        return player.getCurrentInfo();
    }
    @RequiresApi(api = Build.VERSION_CODES.GINGERBREAD_MR1)
    public String getSongMetadata(String filePath){
        return MusicUtils.getSongMetadata(filePath);
    }
    public long totalLen() {
        return player.totalLen();
    }
    @Override
    public IBinder onBind(Intent intent) {
        return binder;
    }

    private void createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel channel = new NotificationChannel(
                    CHANNEL_ID, "音乐播放", NotificationManager.IMPORTANCE_LOW);
            channel.setDescription("后台音乐播放控制");
            channel.setShowBadge(false);
            NotificationManager manager = getSystemService(NotificationManager.class);
            if (null != manager) {
                manager.createNotificationChannel(channel);
            }
        }
    }

    private PendingIntent createActionPendingIntent(String action, int requestCode) {
        Intent intent = new Intent(this, MusicService.class);
        intent.setAction(action);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags |= PendingIntent.FLAG_IMMUTABLE;
        }
        return PendingIntent.getService(this, requestCode, intent, flags);
    }

    private Notification buildNotification() {
        boolean playing = player.isPlaying();
        String title = player.getCurrentTitle();
        if (null == title || title.isEmpty()) {
            title = "正在播放";
        }

        Intent contentIntent = new Intent(this, MainActivity.class);
        contentIntent.setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        int contentFlags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            contentFlags |= PendingIntent.FLAG_IMMUTABLE;
        }
        PendingIntent contentPendingIntent = PendingIntent.getActivity(
                this, 0, contentIntent, contentFlags);

        PendingIntent previousPendingIntent = createActionPendingIntent(ACTION_PREVIOUS, 1);
        PendingIntent togglePendingIntent = createActionPendingIntent(ACTION_TOGGLE_PLAY, 2);
        PendingIntent nextPendingIntent = createActionPendingIntent(ACTION_NEXT, 3);

        NotificationCompat.Builder builder = new NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(title)
                .setContentText(playing ? "正在播放" : "已暂停")
                .setContentIntent(contentPendingIntent)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setOngoing(true)
                .setSilent(true)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .addAction(android.R.drawable.ic_media_previous, "上一首", previousPendingIntent)
                .addAction(playing ? android.R.drawable.ic_media_pause : android.R.drawable.ic_media_play,
                        playing ? "暂停" : "播放", togglePendingIntent)
                .addAction(android.R.drawable.ic_media_next, "下一首", nextPendingIntent);
        if (null != player.getMediaSession()) {
            builder.setStyle(new MediaStyleNotificationHelper.MediaStyle(player.getMediaSession())
                    .setShowActionsInCompactView(0, 1, 2));
        }
        return builder.build();
    }

    private void updateNotification() {
        if (null == player) return;
        if (!player.hasTrack()) {
            if (isForeground) {
                stopForeground(true);
                isForeground = false;
            } else {
                NotificationManager manager = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
                if (null != manager) {
                    manager.cancel(NOTIFICATION_ID);
                }
            }
            return;
        }
        // 未处于前台且当前未播放时不要启动前台服务，避免后台启动限制
        if (!isForeground && !player.isPlaying()) {
            return;
        }
        Notification notification = buildNotification();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
        } else {
            startForeground(NOTIFICATION_ID, notification);
        }
        isForeground = true;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        super.onStartCommand(intent, flags, startId);
        Log.d(TAG, "onStartCommand: ");
        if (null != intent && null != intent.getAction() && null != player) {
            String action = intent.getAction();
            if (ACTION_TOGGLE_PLAY.equals(action)) {
                if (player.isPlaying()) {
                    player.pause();
                } else {
                    player.resume();
                }
            } else if (ACTION_NEXT.equals(action)) {
                player.next();
            } else if (ACTION_PREVIOUS.equals(action)) {
                player.previous();
            }
        }
        return START_STICKY;
    }

    @Override
    public void onTaskRemoved(Intent rootIntent) {
        Log.d(TAG, "onTaskRemoved: keep playback in background");
        if (null != player && player.hasTrack() && (isForeground || player.isPlaying())) {
            updateNotification();
        } else {
            stopSelf();
        }
        super.onTaskRemoved(rootIntent);
    }

    @Override
    public void onDestroy() {
        Log.d(TAG, "MusicService onDestroy: ");
        if (isForeground) {
            stopForeground(true);
            isForeground = false;
        }
        if (null != player) {
            player.releasePlayer();
        }
        super.onDestroy();
    }
}
