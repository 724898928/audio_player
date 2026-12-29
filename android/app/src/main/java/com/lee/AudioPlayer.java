package com.lee;

import android.content.Context;
import android.net.Uri;
import android.util.Log;

import androidx.annotation.OptIn;
import androidx.media3.common.ForwardingPlayer;
import androidx.media3.common.MediaItem;
import androidx.media3.common.MediaMetadata;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.datasource.DefaultDataSource;
import androidx.media3.datasource.okhttp.OkHttpDataSource;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import androidx.media3.session.MediaSession;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Random;

import okhttp3.Call;
import okhttp3.OkHttpClient;

public class AudioPlayer {
    private final String TAG = AudioPlayer.class.getSimpleName();
    private final Context context;
    private ExoPlayer player;
    private MediaSession mediaSession;
    // 播放列表及状态
    private final ArrayList<String> playlist = new ArrayList<>();
    private int currentIndex = -1;
    private PlayMode playMode = PlayMode.LOOP;
    private boolean isPlaying = false;
    private boolean isPressBut = false;
    private float playSpeed = 1.0f;
    private float volume = 1.0f;
    private int consecutiveFailures = 0;
    private PlaybackListener playbackListener;

    public interface PlaybackListener {
        void onPlaybackStateChanged();
    }

    public void setPlaybackListener(PlaybackListener listener) {
        this.playbackListener = listener;
    }

    private void notifyPlaybackStateChanged() {
        if (null != playbackListener) {
            playbackListener.onPlaybackStateChanged();
        }
    }

    public AudioPlayer(Context context) {
        this.context = context;
        initializePlayer();
    }

    @OptIn(markerClass = UnstableApi.class)
    private void initializePlayer() {
        // 1. 创建 OkHttpClient（可添加拦截器、日志等）
        OkHttpClient okHttpClient = new OkHttpClient.Builder().build();
// 2. 用 OkHttpClient 构建 OkHttpDataSource.Factory
        OkHttpDataSource.Factory okFactory = new OkHttpDataSource.Factory((Call.Factory) okHttpClient);
// 3. 包装为 DefaultDataSource.Factory，以便内部混合缓存和其他协议
        DefaultDataSource.Factory dataSourceFactory =
                new DefaultDataSource.Factory(context, okFactory);
// 4. 构建 ExoPlayer 并使用自定义 Factory
        player = new ExoPlayer.Builder(context)
                .setMediaSourceFactory(new DefaultMediaSourceFactory(dataSourceFactory))
                .setHandleAudioBecomingNoisy(true) // 耳机断开自动暂停
                .build();

        // 初始化 MediaSession（用于通知与锁屏控制）
        // 通过 ForwardingPlayer 暴露上一首/下一首命令，否则锁屏和通知栏媒体控件不会显示切歌按钮
        Player sessionPlayer = new ForwardingPlayer(player) {
            @Override
            public Player.Commands getAvailableCommands() {
                return super.getAvailableCommands().buildUpon()
                        .add(Player.COMMAND_SEEK_TO_NEXT)
                        .add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                        .add(Player.COMMAND_SEEK_TO_NEXT_WINDOW)
                        .add(Player.COMMAND_SEEK_TO_PREVIOUS)
                        .add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
                        .add(Player.COMMAND_SEEK_TO_PREVIOUS_WINDOW)
                        .build();
            }

            @Override
            public boolean isCommandAvailable(int command) {
                return getAvailableCommands().contains(command);
            }

            @Override
            public void play() {
                AudioPlayer.this.resume();
            }

            @Override
            public void pause() {
                AudioPlayer.this.pause();
            }

            @Override
            public void setPlayWhenReady(boolean playWhenReady) {
                if (playWhenReady) {
                    AudioPlayer.this.resume();
                } else {
                    AudioPlayer.this.pause();
                }
            }

            @Override
            public void seekToNext() {
                AudioPlayer.this.next();
            }

            @Override
            public void seekToNextMediaItem() {
                AudioPlayer.this.next();
            }

            @Override
            public void seekToNextWindow() {
                AudioPlayer.this.next();
            }

            @Override
            public void seekToPrevious() {
                AudioPlayer.this.previous();
            }

            @Override
            public void seekToPreviousMediaItem() {
                AudioPlayer.this.previous();
            }

            @Override
            public void seekToPreviousWindow() {
                AudioPlayer.this.previous();
            }
        };
        mediaSession = new MediaSession.Builder(context, sessionPlayer)
                .setCallback(new MediaSession.Callback() { /* 处理媒体按钮事件 */
                })
                .build();

        // 监听播放状态
        player.addListener(new Player.Listener() {
            @Override
            public void onPlaybackStateChanged(int state) {
                switch (state) {
                    case Player.STATE_READY:
                        Log.i(TAG, "onPlaybackStateChanged  Player.STATE_READY: currentIndex = " + currentIndex + " isPressBut = "+isPressBut);
                        consecutiveFailures = 0;
                        isPlaying = true;
                        updateNotification();
                        break;
                   case Player.STATE_ENDED:
                        Log.i(TAG, "onPlaybackStateChanged  Player.STATE_ENDED: currentIndex = " + currentIndex + " isPressBut = "+isPressBut);
                        isPlaying = false;
                        isPressBut = false;
                        nextStep();
                        break;
                }
            }

            @Override
            public void onPlayerError(PlaybackException error) {
                Log.e(TAG, "onPlayerError: currentIndex = " + currentIndex + ", error = " + error);
                isPlaying = false;
                handlePlaybackFailure();
            }
        });
    }

// —— 私有方法 —— //

    // 真正执行播放的逻辑
    private void playTrack(String audioUrl) {
        Log.i(TAG, "playTrack: audioUrl=>" + audioUrl);
        if (null != player) {
            try {
                String title = getTitleForIndex(currentIndex);
                MediaMetadata metadata = new MediaMetadata.Builder()
                        .setTitle(title)
                        .build();
                MediaItem mediaItem = new MediaItem.Builder()
                        .setUri(Uri.parse(audioUrl))
                        .setMediaMetadata(metadata)
                        .build();
                player.setMediaItem(mediaItem);
                player.prepare();
                player.seekTo(0); // 强制重置初始位置
                player.play();
                isPlaying = true;
                notifyPlaybackStateChanged();
            } catch (Exception e) {
                Log.e(TAG, "playTrack: Exception e=>" + e);
                isPlaying = false;
                handlePlaybackFailure();
            }
        }
    }

    // 播放失败（加载/解码出错）时自动播放下一曲，全部失败则停止，避免无限快速切歌
    private void handlePlaybackFailure() {
        int size = playlist.size();
        if (size == 0 || null == player) {
            isPlaying = false;
            notifyPlaybackStateChanged();
            return;
        }
        consecutiveFailures++;
        Log.w(TAG, "handlePlaybackFailure: consecutiveFailures = " + consecutiveFailures + "/" + size);
        if (consecutiveFailures >= size) {
            Log.e(TAG, "handlePlaybackFailure: all tracks failed, stop");
            consecutiveFailures = 0;
            isPlaying = false;
            try {
                player.stop();
            } catch (Exception e) {
                Log.e(TAG, "handlePlaybackFailure: stop error => " + e);
            }
            notifyPlaybackStateChanged();
            return;
        }
        currentIndex = (currentIndex + 1) % size;
        playTrack(playlist.get(currentIndex));
    }

    // 根据模式前进或后退索引
    private void advanceIndex(boolean forward) {
        int size = playlist.size();
        if (size == 0) return;
        switch (playMode) {
            case NORMAL:
                if (forward) {
                    if (currentIndex + 1 < size) {
                        currentIndex = currentIndex + 1;
                    }
                } else {
                    if (currentIndex > 0) {
                        currentIndex = currentIndex - 1;
                    }
                }
                break;
            case LOOP:
                if (forward) {
                    currentIndex = (currentIndex + 1) % size;
                } else {
                    currentIndex = (currentIndex - 1 + size) % size;
                }
                Log.i(TAG, "advanceIndex=> "+forward+" currentIndex: "+currentIndex + " playlist.size() =>"+size);
                break;
            case SINGLE:
                // 不变
                break;
            case RANDOM:
                currentIndex = new Random().nextInt(size);
                break;
        }
    }

    // 控制播放
    public void play(int index) {
        Log.i(TAG, "AudioPlayer play index: "+index+" playlist.size():"+playlist.size());
        if (player != null && !playlist.isEmpty()) {
            if (index < playlist.size()) {
                isPressBut = true;
                consecutiveFailures = 0;
                currentIndex = index < 0 ? 0 : index;
                playTrack(playlist.get(currentIndex));
            }
        }
    }

    public void pause() {
        if (player != null) {
            player.pause();
            isPressBut = true;
            //   abandonAudioFocus(); // 释放音频焦点
            isPlaying = false;
            notifyPlaybackStateChanged();
        }
    }

    public void stop() {
        if (player != null) {
            isPressBut = true;
            consecutiveFailures = 0;
            player.stop();
            //  abandonAudioFocus();
            isPlaying = false;
            notifyPlaybackStateChanged();
        }
    }

    // 释放资源
    public void releasePlayer() {
        Log.i(TAG, "AudioPlayer releasePlayer: ");
        if (player != null) {
            //isPressBut = true;
            player.release();
            player = null;
            mediaSession.release();
        }
    }

    // 音频焦点管理
    private void requestAudioFocus() {
        // 使用 AudioManager 请求焦点（需实现）
    }

    private void abandonAudioFocus() {
        // 释放音频焦点（需实现）
    }

    // 更新通知栏（需结合 NotificationManager 实现）
    private void updateNotification() {
        // 创建 MediaStyle 通知
    }

    public void addSongs(ArrayList<String> list){
        if(null != playlist){
            playlist.addAll(list);
        }
    }

    public void updateSong(int idx, String url) {
        if (null != playlist && idx >= 0 && idx < playlist.size() && null != url && !url.isEmpty()) {
            playlist.set(idx, url);
        }
    }
    public void delSong(int idx){
        if(null != playlist){
            playlist.remove(idx);
            if (playlist.isEmpty()) {
                currentIndex = -1;
            } else if (idx < currentIndex) {
                currentIndex--;
            } else if (currentIndex >= playlist.size()) {
                currentIndex = playlist.size() - 1;
            }
        }
    }
    public void setPlaylist(ArrayList<String> list) {
        if (!list.isEmpty() && null != playlist){
            if (playlist.equals(list)) {
                Log.i(TAG, "setPlaylist: playlist unchanged, keep current state");
                return;
            }
            String currentUrl = (currentIndex >= 0 && currentIndex < playlist.size())
                    ? playlist.get(currentIndex) : null;
            playlist.clear();
            playlist.addAll(list);
            Log.i(TAG, "setPlaylist: playlist => "+ Arrays.toString(playlist.toArray()));
            // 若当前播放曲目仍在新列表中（如重排序/置顶），保持其索引不打断播放
            int newIndex = currentUrl == null ? -1 : playlist.indexOf(currentUrl);
            if (newIndex >= 0) {
                currentIndex = newIndex;
            } else {
                currentIndex = 0;
            }
            consecutiveFailures = 0;
        }
    }
    public void clearPlaylist() {
        if (null != playlist){
            playlist.clear();
            currentIndex = -1;
            consecutiveFailures = 0;
            notifyPlaybackStateChanged();
        }
    }


    public void next() {
        Log.i(TAG, "next begin currentIndex" + currentIndex);
        if (null == player || playlist.isEmpty()) return;
        consecutiveFailures = 0;
        currentIndex = (currentIndex + 1) % playlist.size();
        playTrack(playlist.get(currentIndex));
        Log.i(TAG, "next end currentIndex" + currentIndex);
    }

    private void nextStep(){
        if (null == player || playlist.isEmpty()) return;
        if (playMode == PlayMode.NORMAL && currentIndex + 1 >= playlist.size()) {
            isPlaying = false;
            notifyPlaybackStateChanged();
            return;
        }
        advanceIndex(true);
        if (currentIndex < 0 || currentIndex >= playlist.size()) {
            currentIndex = 0;
        }
        playTrack(playlist.get(currentIndex));
    }

    public void previous() {
        if (null == player || playlist.isEmpty()) return;
        isPressBut = true;
        consecutiveFailures = 0;
        int size = playlist.size();
        currentIndex = currentIndex <= 0 ? size - 1 : currentIndex - 1;
        playTrack(playlist.get(currentIndex));
    }

    public void setPlayMode(PlayMode playMode) {
       this.playMode = playMode;
    }

    public void resume() {
        isPressBut = true;
        if (null != player) {
            if (player.getPlaybackState() == Player.STATE_IDLE && hasTrack()) {
                playTrack(playlist.get(currentIndex));
                return;
            }
            player.play();
            isPlaying = true;
            notifyPlaybackStateChanged();
        }
    }

    public void seek(long pos) {
        player.seekTo(pos);
    }

    // 设置音量（左、右一致）
    public void setVolume(final float vol) {
        volume = vol;
        player.setVolume(volume);
    }

    // 设置播放速度
    public void setSpeed(float pos) {
        player.setPlaybackSpeed(pos);
    }
    public long totalLen() {
      return player.getDuration();
    }
    public String getCurrentInfo() {
        String info = null;
        if (null != player){
           // long pos = player.getCurrentPosition() + 1000;
            long pos = player.getCurrentPosition();
            long len = player.getDuration() ;
            if (-1 == currentIndex){
                pos = len = 0;
            } else if (pos > len && len > 0){
               // pos = len = 0;
                nextStep();
            }
            info = "{\"pos\":" + pos +
                    ",\"len\":" + len +
                    ",\"playing\":" + isPlaying +
                    ",\"speed\":" + playSpeed +
                    ",\"mode\":" + playMode.getId() +
                    ",\"idx\":" + currentIndex +
                    "}";
            Log.i(TAG, "getCurrentInfo pos => "+ player.getCurrentPosition()+" info =>  " + info);

        }
           return info;
    }


    public boolean isPlaying() {
        return isPlaying;
    }

    public boolean hasTrack() {
        return currentIndex >= 0 && currentIndex < playlist.size();
    }

    public MediaSession getMediaSession() {
        return mediaSession;
    }

    public String getCurrentTitle() {
        if (!hasTrack()) return "";
        return getTitleForIndex(currentIndex);
    }

    private String getTitleForIndex(int index) {
        if (index < 0 || index >= playlist.size()) return "";
        String url = playlist.get(index);
        try {
            String s = url;
            int queryIndex = s.indexOf('?');
            if (queryIndex >= 0) s = s.substring(0, queryIndex);
            int slashIndex = Math.max(s.lastIndexOf('/'), s.lastIndexOf('\\'));
            if (slashIndex >= 0) s = s.substring(slashIndex + 1);
            int dotIndex = s.lastIndexOf('.');
            if (dotIndex > 0) s = s.substring(0, dotIndex);
            return Uri.decode(s);
        } catch (Exception e) {
            return url;
        }
    }

}