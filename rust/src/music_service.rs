use std::{
    fmt::Debug,
    io::{BufReader, Cursor},
    sync::{
        mpsc::{self, Sender},
        Arc, Mutex, RwLock, RwLockReadGuard, RwLockWriteGuard,
    },
    thread,
    time::Duration as TDuration,
};
#[cfg(not(target_os = "android"))]
use crate::{api::Result, frb_generated::StreamSink};

use lazy_static::lazy_static;
use rand::Rng;
use rodio::{Decoder, OutputStream, OutputStreamHandle, Sink, Source};

lazy_static! {
    pub static ref Player_instance: Arc<RwLock<Player>> = Arc::new(RwLock::new(Player::new().unwrap()));
}

#[cfg(not(target_os = "android"))]
impl<T> Debug for StreamSink<T> {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("StreamSink").field("base", &self).finish()
    }
}

#[derive(Debug, Clone)]
pub enum PlayerCommand {
    Play(usize),
    Pause,
    Resume,
    Stop,
    SetPlayMode(PlayMode),
    NextTrack,
    PreviousTrack,
    Seek(f64),
    Position,
    Speed(f32),
    Volume(f32), // 音量
    /// 在线曲目下载完成，等待播放（由后台下载线程回传，携带曲目地址用于匹配）
    TrackLoaded(String, Vec<u8>),
    /// 删除指定索引的曲目，自动修正 current_track
    DelSong(usize),
    /// 整体替换播放列表，按地址保持当前播放曲目并修正 current_track
    SetPlaylist(Vec<String>),
    /// 追加曲目（去重、跳过空地址），与 SetPlaylist 在工作线程内串行执行
    AddSongs(Vec<String>),
}

#[derive(Debug, Clone, Copy)]
pub enum PlayMode {
    Normal,
    Loop,
    SingleLoop,
    Random,
}

impl PlayMode {
    fn get_id(&self) -> u8 {
        match &self {
            PlayMode::Normal => 0,
            PlayMode::Loop => 1,
            PlayMode::SingleLoop => 2,
            PlayMode::Random => 3,
        }
    }
}

const POSITION_INTERVAL: TDuration = TDuration::from_millis(300);
const DOWNLOAD_TIMEOUT: TDuration = TDuration::from_secs(60);

enum StartResult {
    Started,
    Pending,
    Failed,
}

/// 简单诊断日志：追加写入临时目录下的 audio_player_diag.log
fn log_diag(msg: &str) {
    use std::fs::OpenOptions;
    use std::io::Write;
    if let Ok(mut f) = OpenOptions::new()
        .create(true)
        .append(true)
        .open(std::env::temp_dir().join("audio_player_diag.log"))
    {
        let _ = writeln!(f, "[{}] {}", chrono::Local::now().format("%H:%M:%S%.3f"), msg);
    }
}

fn read_playlist(pl: &RwLock<Vec<String>>) -> RwLockReadGuard<'_, Vec<String>> {
    pl.read().unwrap_or_else(|e| e.into_inner())
}

fn write_playlist(pl: &RwLock<Vec<String>>) -> RwLockWriteGuard<'_, Vec<String>> {
    pl.write().unwrap_or_else(|e| e.into_inner())
}

fn read_total_len(len: &RwLock<TDuration>) -> TDuration {
    len.read().unwrap_or_else(|e| e.into_inner()).clone()
}

fn write_total_len(len: &RwLock<TDuration>, d: TDuration) {
    *len.write().unwrap_or_else(|e| e.into_inner()) = d;
}

#[derive(Clone)]
pub struct Player {
    is_playing: bool,
    command_sender: mpsc::Sender<PlayerCommand>,
    play_mode: PlayMode,
    flutter_sink: Arc<Mutex<Option<StreamSink<String>>>>,
    total_len: Arc<RwLock<TDuration>>,
}

impl Player {
    pub fn new() -> Result<Self> {
        let (command_sender, command_receiver) = mpsc::channel();
        let playlist: Arc<RwLock<Vec<String>>> = Arc::new(RwLock::new(vec![]));
        let flutter_sink = Arc::new(Mutex::new(None::<StreamSink<String>>));
        let flutter_sink2 = flutter_sink.clone();
        let total_len = Arc::new(RwLock::new(TDuration::ZERO));
        let total_duration = total_len.clone();

        // 独立的进度上报线程：定期间主循环发送 Position，避免阻塞在命令处理上
        let position_tx = command_sender.clone();
        thread::spawn(move || {
            loop {
                thread::sleep(POSITION_INTERVAL);
                if position_tx.send(PlayerCommand::Position).is_err() {
                    break;
                }
            }
        });

        let worker_tx = command_sender.clone();
        thread::spawn(move || {
            let (_stream, handle) = match OutputStream::try_default() {
                Ok(v) => v,
                Err(e) => {
                    log_diag(&format!("audio output init failed: {e}"));
                    return;
                }
            };
            log_diag("audio output init OK");
            let mut sink: Option<Sink> = None;
            let mut current_track: usize = 0;
            let mut play_mode = PlayMode::Loop;
            let mut play_speed: f32 = 1.0;
            let mut paused = false;
            let mut awaiting_data = false;
            // 当前曲目是否已成功开始播放（防止解码失败导致的自动连跳风暴）
            let mut track_started = false;
            // 连续失败次数：用于失败自动下一曲时避免所有曲目都失败导致死循环
            let mut consecutive_failures: usize = 0;
            // 下载线程回传通道
            let download_tx = worker_tx.clone();

            while let Ok(command) = command_receiver.recv() {
                // 只在 Position（定时心跳）和 TrackLoaded（网络曲目就绪）后检查自动切歌，
                // 避免 Seek/Stop 等命令造成 sink 瞬空触发误切
                let mut should_check_advance = false;
                match command {
                    PlayerCommand::Play(i) => {
                        let len = read_playlist(&playlist).len();
                        if len == 0 {
                            log_diag("Play ignored: playlist empty");
                            continue;
                        }
                        log_diag(&format!("Play(command) idx={i}, total={len}"));
                        current_track = i.min(len - 1);
                        consecutive_failures = 0;
                        Self::start_track_with_auto_next(
                            &handle,
                            &mut sink,
                            &mut current_track,
                            &playlist,
                            &download_tx,
                            play_speed,
                            &total_duration,
                            &flutter_sink2,
                            play_mode,
                            &mut paused,
                            &mut awaiting_data,
                            &mut track_started,
                            &mut consecutive_failures,
                        );
                    }

                    PlayerCommand::Pause => {
                        if let Some(s) = &sink {
                            paused = true;
                            s.pause();
                        }
                    }

                    PlayerCommand::Resume => {
                        if let Some(s) = &sink {
                            paused = false;
                            s.play();
                        }
                    }

                    PlayerCommand::Speed(v) => {
                        if let Some(s) = &sink {
                            play_speed = v;
                            s.set_speed(v);
                        }
                    }

                    PlayerCommand::Volume(v) => {
                        if let Some(s) = &sink {
                            s.set_volume(v);
                        }
                    }

                    PlayerCommand::Stop => {
                        paused = false;
                        awaiting_data = false;
                        track_started = false;
                        consecutive_failures = 0;
                        if let Some(s) = sink.take() {
                            s.stop();
                        }
                        write_total_len(&total_duration, TDuration::ZERO);
                    }

                    PlayerCommand::SetPlayMode(mode) => {
                        play_mode = mode;
                    }

                    PlayerCommand::NextTrack => {
                        consecutive_failures = 0;
                        Self::next_track(
                            &handle,
                            &mut sink,
                            &mut current_track,
                            &playlist,
                            play_mode,
                            &download_tx,
                            play_speed,
                            &total_duration,
                            &flutter_sink2,
                            &mut paused,
                            &mut awaiting_data,
                            &mut track_started,
                            &mut consecutive_failures,
                        );
                    }

                    PlayerCommand::PreviousTrack => {
                        consecutive_failures = 0;
                        Self::previous_track(
                            &handle,
                            &mut sink,
                            &mut current_track,
                            &playlist,
                            play_mode,
                            &download_tx,
                            play_speed,
                            &total_duration,
                            &flutter_sink2,
                            &mut paused,
                            &mut awaiting_data,
                            &mut track_started,
                            &mut consecutive_failures,
                        );
                    }

                    PlayerCommand::Seek(t) => {
                        if let Some(s) = &sink {
                            println!("PlayerCommand::Seek {}",t);
                            //  0.22413793103448262
                            //  Dart 端传入毫秒，用 from_millis 而非 from_secs_f64
                            let _ = s.try_seek(TDuration::from_millis(t as u64));
                        }
                    }

                    PlayerCommand::Position => {
                        should_check_advance = true;
                        Self::report_position(
                            &flutter_sink2,
                            &sink,
                            &total_duration,
                            !paused && sink.is_some(),
                            play_speed,
                            play_mode,
                            current_track,
                        );
                    }

                    PlayerCommand::TrackLoaded(url, bytes) => {
                        let is_current = {
                            let pl = read_playlist(&playlist);
                            pl.get(current_track)
                                .map(|item| item == &url)
                                .unwrap_or(false)
                        };
                        if !is_current {
                            continue; // 过期下载（当前曲目已切换或列表已变更），丢弃
                        }
                        should_check_advance = true;
                        let started = Self::on_track_loaded(
                            &handle,
                            &mut sink,
                            bytes,
                            play_speed,
                            &total_duration,
                            &flutter_sink2,
                            play_mode,
                            current_track,
                            &mut paused,
                            &mut awaiting_data,
                            &mut track_started,
                        );
                        if started {
                            consecutive_failures = 0;
                        } else {
                            // 网络下载/解码失败：自动尝试下一曲
                            let len = read_playlist(&playlist).len();
                            if len > 0 {
                                consecutive_failures += 1;
                                log_diag(&format!(
                                    "track {} load failed ({}/{})",
                                    current_track, consecutive_failures, len
                                ));
                                if consecutive_failures >= len {
                                    log_diag("all tracks failed, stop");
                                    consecutive_failures = 0;
                                    paused = false;
                                    awaiting_data = false;
                                    track_started = false;
                                    if let Some(s) = sink.take() {
                                        s.stop();
                                    }
                                    write_total_len(&total_duration, TDuration::ZERO);
                                    Self::report_position(
                                        &flutter_sink2,
                                        &sink,
                                        &total_duration,
                                        false,
                                        play_speed,
                                        play_mode,
                                        current_track,
                                    );
                                } else {
                                    current_track = (current_track + 1) % len;
                                    Self::start_track_with_auto_next(
                                        &handle,
                                        &mut sink,
                                        &mut current_track,
                                        &playlist,
                                        &download_tx,
                                        play_speed,
                                        &total_duration,
                                        &flutter_sink2,
                                        play_mode,
                                        &mut paused,
                                        &mut awaiting_data,
                                        &mut track_started,
                                        &mut consecutive_failures,
                                    );
                                }
                            }
                        }
                    }

                    PlayerCommand::DelSong(i) => {
                        let mut pl = write_playlist(&playlist);
                        let len = pl.len();
                        if len == 0 || i >= len {
                            continue;
                        }
                        pl.remove(i);
                        let new_len = pl.len();
                        drop(pl);
                        if new_len == 0 {
                            // 列表清空，停止播放
                            current_track = 0;
                            paused = false;
                            awaiting_data = false;
                            track_started = false;
                            consecutive_failures = 0;
                            if let Some(s) = sink.take() {
                                s.stop();
                            }
                            write_total_len(&total_duration, TDuration::ZERO);
                        } else if i < current_track {
                            // 删的是当前曲之前的，索引前移
                            current_track -= 1;
                        } else if i == current_track {
                            // 删的是当前正在播的，索引不变（指向下一首），但需 clamp
                            if current_track >= new_len {
                                current_track = new_len - 1;
                            }
                            consecutive_failures = 0;
                            // 停掉旧 sink，触发重新播放当前索引
                            Self::start_track_with_auto_next(
                                &handle,
                                &mut sink,
                                &mut current_track,
                                &playlist,
                                &download_tx,
                                play_speed,
                                &total_duration,
                                &flutter_sink2,
                                play_mode,
                                &mut paused,
                                &mut awaiting_data,
                                &mut track_started,
                                &mut consecutive_failures,
                            );
                        }
                        // i > current_track 的情况无需调整
                    }

                    PlayerCommand::SetPlaylist(new_playlist) => {
                        let old_url = {
                            let pl = read_playlist(&playlist);
                            pl.get(current_track).cloned()
                        };
                        let new_len = new_playlist.len();
                        {
                            let mut pl = write_playlist(&playlist);
                            *pl = new_playlist;
                        }
                        if new_len == 0 {
                            current_track = 0;
                            continue;
                        }
                        let has_old_url = old_url.is_some();
                        let new_index = match &old_url {
                            Some(url) => read_playlist(&playlist)
                                .iter()
                                .position(|item| item == url),
                            None => None,
                        };
                        match new_index {
                            Some(i) => {
                                // 当前曲目仍在新列表中：仅修正索引，不打断播放
                                current_track = i;
                            }
                            None => {
                                if current_track >= new_len {
                                    current_track = new_len - 1;
                                }
                                if has_old_url && (awaiting_data || sink.is_some()) {
                                    // 当前曲目已被移除，重新开始播放当前索引
                                    consecutive_failures = 0;
                                    Self::start_track_with_auto_next(
                                        &handle,
                                        &mut sink,
                                        &mut current_track,
                                        &playlist,
                                        &download_tx,
                                        play_speed,
                                        &total_duration,
                                        &flutter_sink2,
                                        play_mode,
                                        &mut paused,
                                        &mut awaiting_data,
                                        &mut track_started,
                                        &mut consecutive_failures,
                                    );
                                }
                            }
                        }
                    }

                    PlayerCommand::AddSongs(mut new_songs) => {
                        let mut wl = write_playlist(&playlist);
                        for s in new_songs.drain(..) {
                            if s.is_empty() {
                                continue; // 无真实地址的占位不进入播放列表
                            }
                            if wl.contains(&s) {
                                continue; // 已存在，去重
                            }
                            // 若列表里恰好有空地址占位（旧版本残留），原地替换以保持索引一致
                            if let Some(slot) = wl.iter_mut().find(|e| e.is_empty()) {
                                *slot = s;
                            } else {
                                wl.push(s);
                            }
                        }
                    }
                }

                if should_check_advance {
                    Self::maybe_advance(
                        &handle,
                        &mut sink,
                        &mut current_track,
                        &playlist,
                        play_mode,
                        &download_tx,
                        play_speed,
                        &total_duration,
                        &flutter_sink2,
                        &mut paused,
                        &mut awaiting_data,
                        &mut track_started,
                        &mut consecutive_failures,
                    );
                }
            }
        });

        Ok(Player {
            is_playing: false,
            command_sender,
            play_mode: PlayMode::Normal,
            flutter_sink,
            total_len,
        })
    }

    /// 开始播放指定索引的曲目。本地文件同步解码；网络曲目在后台下载，完成后回传
    /// `TrackLoaded` 再真正播放，命令循环不会被网络阻塞。
    #[allow(clippy::too_many_arguments)]
    fn start_track(
        handle: &OutputStreamHandle,
        sink: &mut Option<Sink>,
        idx: usize,
        playlist: &RwLock<Vec<String>>,
        data_tx: &Sender<PlayerCommand>,
        play_speed: f32,
        total_duration: &Arc<RwLock<TDuration>>,
        flu_sink: &Arc<Mutex<Option<StreamSink<String>>>>,
        mode: PlayMode,
        paused: &mut bool,
        awaiting_data: &mut bool,
        track_started: &mut bool,
    ) -> StartResult {
        *track_started = false;
        let pl = read_playlist(playlist);
        let Some(path) = pl.get(idx) else {
            return StartResult::Failed;
        };
        let path = path.clone();
        drop(pl);

        // 替换 Sink，立即停止旧音源
        if let Some(old) = sink.take() {
            old.stop();
        }
        let Ok(new_sink) = Sink::try_new(handle) else {
            *awaiting_data = false;
            return StartResult::Failed;
        };
        *sink = Some(new_sink);
        *paused = false;

        if path.starts_with("http") {
            // 后台下载，不阻塞命令循环
            *awaiting_data = true;
            log_diag(&format!("start_track(idx={idx}) http: {path}"));
            let tx = data_tx.clone();
            thread::spawn(move || {
                let bytes = Self::download_bytes(&path);
                let _ = tx.send(PlayerCommand::TrackLoaded(path, bytes));
            });
            StartResult::Pending
        } else {
            *awaiting_data = false;
            match std::fs::File::open(&path) {
                Ok(file) => match Decoder::new(BufReader::new(file)) {
                    Ok(source) => {
                        let d = source.total_duration().unwrap_or(TDuration::ZERO);
                        write_total_len(total_duration, d);
                        if let Some(s) = sink.as_mut() {
                            s.append(source);
                            s.set_speed(play_speed);
                            s.play();
                            *track_started = true;
                        } else {
                            return StartResult::Failed;
                        }
                        Self::report_position(
                            flu_sink,
                            sink,
                            total_duration,
                            true,
                            play_speed,
                            mode,
                            idx,
                        );
                        StartResult::Started
                    }
                    Err(e) => {
                        log_diag(&format!("decode local track failed: {path} -> {e}"));
                        eprintln!("decode local track failed: {path} -> {e}");
                        StartResult::Failed
                    }
                },
                Err(e) => {
                    log_diag(&format!("open local track failed: {path} -> {e}"));
                    eprintln!("open local track failed: {path} -> {e}");
                    StartResult::Failed
                }
            }
        }
    }

    /// 开始播放并在失败时自动切换到下一曲（全部失败则停止）
    #[allow(clippy::too_many_arguments)]
    fn start_track_with_auto_next(
        handle: &OutputStreamHandle,
        sink: &mut Option<Sink>,
        current_track: &mut usize,
        playlist: &RwLock<Vec<String>>,
        data_tx: &Sender<PlayerCommand>,
        play_speed: f32,
        total_duration: &Arc<RwLock<TDuration>>,
        flu_sink: &Arc<Mutex<Option<StreamSink<String>>>>,
        mode: PlayMode,
        paused: &mut bool,
        awaiting_data: &mut bool,
        track_started: &mut bool,
        consecutive_failures: &mut usize,
    ) {
        loop {
            match Self::start_track(
                handle,
                sink,
                *current_track,
                playlist,
                data_tx,
                play_speed,
                total_duration,
                flu_sink,
                mode,
                paused,
                awaiting_data,
                track_started,
            ) {
                StartResult::Started => {
                    *consecutive_failures = 0;
                    break;
                }
                StartResult::Pending => {
                    break;
                }
                StartResult::Failed => {
                    let len = read_playlist(playlist).len();
                    if len == 0 {
                        *track_started = false;
                        *consecutive_failures = 0;
                        break;
                    }
                    *consecutive_failures += 1;
                    log_diag(&format!(
                        "track {} failed ({}/{})",
                        *current_track, *consecutive_failures, len
                    ));
                    if *consecutive_failures >= len {
                        log_diag("all tracks failed, stop");
                        *consecutive_failures = 0;
                        *track_started = false;
                        *awaiting_data = false;
                        *paused = false;
                        if let Some(s) = sink.take() {
                            s.stop();
                        }
                        write_total_len(total_duration, TDuration::ZERO);
                        Self::report_position(
                            flu_sink,
                            sink,
                            total_duration,
                            false,
                            play_speed,
                            mode,
                            *current_track,
                        );
                        break;
                    }
                    *current_track = (*current_track + 1) % len;
                }
            }
        }
    }

    /// 网络曲目下载完成，解码并开始播放；返回是否成功开始
    #[allow(clippy::too_many_arguments)]
    fn on_track_loaded(
        handle: &OutputStreamHandle,
        sink: &mut Option<Sink>,
        bytes: Vec<u8>,
        play_speed: f32,
        total_duration: &Arc<RwLock<TDuration>>,
        flu_sink: &Arc<Mutex<Option<StreamSink<String>>>>,
        mode: PlayMode,
        idx: usize,
        paused: &mut bool,
        awaiting_data: &mut bool,
        track_started: &mut bool,
    ) -> bool {
        if sink.is_none() {
            if let Ok(s) = Sink::try_new(handle) {
                *sink = Some(s);
            }
        }
        *awaiting_data = false;
        let started;
        {
            let Some(s) = sink.as_mut() else {
                log_diag("on_track_loaded: sink none");
                return false;
            };
            let byte_len = bytes.len();
            if let Ok(source) = Decoder::new(Cursor::new(bytes)) {
                let d = source.total_duration().unwrap_or(TDuration::ZERO);
                write_total_len(total_duration, d);
                s.append(source);
                s.set_speed(play_speed);
                *track_started = true;
                if *paused {
                    // 下载期间用户已暂停，保持暂停状态
                    s.pause();
                } else {
                    s.play();
                }
                log_diag(&format!(
                    "on_track_loaded: decode OK, appended, len={:?}",
                    d
                ));
                started = true;
            } else {
                // 解码失败（如 CDN 拒绝后返回了 HTML）
                log_diag(&format!("on_track_loaded: DECODE FAILED bytes={}", byte_len));
                eprintln!("decode failed for track idx={idx}");
                *paused = false;
                *track_started = false;
                started = false;
            }
        }
        Self::report_position(
            flu_sink,
            sink,
            total_duration,
            started && !*paused,
            play_speed,
            mode,
            idx,
        );
        started
    }

    /// 曲目播放完毕后自动切歌
    #[allow(clippy::too_many_arguments)]
    fn maybe_advance(
        handle: &OutputStreamHandle,
        sink: &mut Option<Sink>,
        current_track: &mut usize,
        playlist: &RwLock<Vec<String>>,
        mode: PlayMode,
        data_tx: &Sender<PlayerCommand>,
        play_speed: f32,
        total_duration: &Arc<RwLock<TDuration>>,
        flu_sink: &Arc<Mutex<Option<StreamSink<String>>>>,
        paused: &mut bool,
        awaiting_data: &mut bool,
        track_started: &mut bool,
        consecutive_failures: &mut usize,
    ) {
        // 下载中或暂停时不切换
        if *paused || *awaiting_data {
            return;
        }
        {
            let Some(s) = sink.as_ref() else {
                return;
            };
            if !s.empty() {
                return;
            }
        }
        // 当前曲目从未成功开始（加载/解码失败），不自动连跳，避免无限快速切歌
        if !*track_started {
            return;
        }
        let len = read_playlist(playlist).len();
        if len == 0 {
            return;
        }
        let next = match mode {
            PlayMode::Normal => {
                if *current_track + 1 < len {
                    *current_track + 1
                } else {
                    return; // 顺序播放到末尾停止
                }
            }
            PlayMode::Loop => (*current_track + 1) % len,
            PlayMode::SingleLoop => *current_track,
            PlayMode::Random => rand::thread_rng().gen_range(0..len),
        };
        *current_track = next;
        Self::start_track_with_auto_next(
            handle,
            sink,
            current_track,
            playlist,
            data_tx,
            play_speed,
            total_duration,
            flu_sink,
            mode,
            paused,
            awaiting_data,
            track_started,
            consecutive_failures,
        );
    }

    /// 向 Flutter 上报一次播放状态
    fn report_position(
        flu_sink: &Arc<Mutex<Option<StreamSink<String>>>>,
        sink: &Option<Sink>,
        total_duration: &Arc<RwLock<TDuration>>,
        playing: bool,
        speed: f32,
        mode: PlayMode,
        idx: usize,
    ) {
        let pos_ms = sink.as_ref().map(|s| s.get_pos().as_millis()).unwrap_or(0);
        let len_ms = read_total_len(total_duration).as_millis();
        let Ok(mut guard) = flu_sink.lock() else {
            return;
        };
        if let Some(f_s) = guard.as_mut() {
            let payload = format!(
                "{{\"pos\":{:?},\"len\":{:?},\"playing\":{:?},\"speed\":{:?},\"mode\":{:?},\"idx\":{:?}}}",
                pos_ms,
                len_ms,
                playing,
                speed,
                mode.get_id(),
                idx
            );
            let _ = f_s.add(payload);
        }
    }

    /// 后台下载网络曲目（阻塞，但只发生在下载线程中）
    fn download_bytes(url: &str) -> Vec<u8> {
        log_diag(&format!("download start: {url}"));
        let client = reqwest::blocking::Client::builder()
            .timeout(DOWNLOAD_TIMEOUT)
            .redirect(reqwest::redirect::Policy::limited(10))
            .user_agent(
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) \
                 AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
            )
            // 部分 CDN 证书链不完整/自签名，Java 端 dio 也放行了，这里保持一致
            .danger_accept_invalid_certs(true)
            .build();
        let Ok(client) = client else {
            log_diag("download client build failed");
            return Vec::new();
        };
        let referer = Self::referer_for(url);
        let mut req = client.get(url);
        if !referer.is_empty() {
            req = req.header("Referer", referer);
        }
        match req.send() {
            Ok(resp) => {
                let status = resp.status();
                let ct = resp
                    .headers()
                    .get("content-type")
                    .and_then(|v| v.to_str().ok())
                    .unwrap_or("")
                    .to_string();
                let bytes = resp.bytes().map(|b| b.to_vec()).unwrap_or_default();
                log_diag(&format!(
                    "download done: status={status} ct={ct} bytes={}",
                    bytes.len()
                ));
                bytes
            }
            Err(e) => {
                log_diag(&format!("download failed: {url} -> {e}"));
                Vec::new()
            }
        }
    }

    /// 为 CDN 直链挑选对应的来源站 Referer（部分站点无 Referer 会返回 403/HTML）
    fn referer_for(url: &str) -> &'static str {
        let lower = url.to_ascii_lowercase();
        if lower.contains("163") || lower.contains("126.net") {
            "https://music.163.com"
        } else if lower.contains("kuwo") {
            "https://www.kuwo.cn"
        } else if lower.contains("kugou") {
            "https://www.kugou.com"
        } else if lower.contains("migu") {
            "https://music.migu.cn"
        } else {
            ""
        }
    }

    fn next_track(
        handle: &OutputStreamHandle,
        sink: &mut Option<Sink>,
        current_track: &mut usize,
        playlist: &RwLock<Vec<String>>,
        play_mode: PlayMode,
        data_tx: &Sender<PlayerCommand>,
        play_speed: f32,
        total_duration: &Arc<RwLock<TDuration>>,
        flu_sink: &Arc<Mutex<Option<StreamSink<String>>>>,
        paused: &mut bool,
        awaiting_data: &mut bool,
        track_started: &mut bool,
        consecutive_failures: &mut usize,
    ) {
        let len = read_playlist(playlist).len();
        if len == 0 {
            return;
        }
        *current_track = (*current_track + 1) % len;
        Self::start_track_with_auto_next(
            handle,
            sink,
            current_track,
            playlist,
            data_tx,
            play_speed,
            total_duration,
            flu_sink,
            play_mode,
            paused,
            awaiting_data,
            track_started,
            consecutive_failures,
        );
    }

    fn previous_track(
        handle: &OutputStreamHandle,
        sink: &mut Option<Sink>,
        current_track: &mut usize,
        playlist: &RwLock<Vec<String>>,
        play_mode: PlayMode,
        data_tx: &Sender<PlayerCommand>,
        play_speed: f32,
        total_duration: &Arc<RwLock<TDuration>>,
        flu_sink: &Arc<Mutex<Option<StreamSink<String>>>>,
        paused: &mut bool,
        awaiting_data: &mut bool,
        track_started: &mut bool,
        consecutive_failures: &mut usize,
    ) {
        let len = read_playlist(playlist).len();
        if len == 0 {
            return;
        }
        *current_track = if *current_track == 0 {
            len - 1
        } else {
            *current_track - 1
        };
        Self::start_track_with_auto_next(
            handle,
            sink,
            current_track,
            playlist,
            data_tx,
            play_speed,
            total_duration,
            flu_sink,
            play_mode,
            paused,
            awaiting_data,
            track_started,
            consecutive_failures,
        );
    }

    pub fn play(&mut self, i: usize) -> Result<()> {
        self.command_sender.send(PlayerCommand::Play(i))?;
        self.is_playing = true;
        Ok(())
    }

    pub fn del_song(&mut self, i: usize) -> Result<()> {
        self.command_sender.send(PlayerCommand::DelSong(i))?;
        Ok(())
    }

    pub fn set_playlist(&mut self, playlist: Vec<String>) -> Result<()> {
        // 交给工作线程处理，以便根据当前曲目地址修正 current_track（支持重排序）
        self.command_sender.send(PlayerCommand::SetPlaylist(playlist))?;
        Ok(())
    }

    pub fn add_songs(&mut self, playlist: Vec<String>) -> Result<()> {
        // 交给工作线程处理，保证与 SetPlaylist 的先后顺序
        self.command_sender.send(PlayerCommand::AddSongs(playlist))?;
        Ok(())
    }

    pub fn pause(&mut self) -> Result<()> {
        self.command_sender.send(PlayerCommand::Pause)?;
        self.is_playing = false;
        Ok(())
    }

    pub fn resume(&mut self) -> Result<()> {
        self.command_sender.send(PlayerCommand::Resume)?;
        self.is_playing = true;
        Ok(())
    }

    pub fn stop(&mut self) -> Result<()> {
        self.command_sender.send(PlayerCommand::Stop)?;
        self.is_playing = false;
        Ok(())
    }

    pub fn set_play_mode(&mut self, mode: PlayMode) -> Result<()> {
        self.play_mode = mode;
        self.command_sender.send(PlayerCommand::SetPlayMode(mode))?;
        Ok(())
    }

    pub fn next_song(&mut self) -> Result<()> {
        self.command_sender.send(PlayerCommand::NextTrack)?;
        Ok(())
    }

    pub fn previous_song(&mut self) -> Result<()> {
        self.command_sender.send(PlayerCommand::PreviousTrack)?;
        Ok(())
    }

    pub fn seek(&mut self, t: f64) -> Result<()> {
        println!("rust play seek {t}");
        self.command_sender.send(PlayerCommand::Seek(t))?;
        Ok(())
    }

    pub fn set_speed(&mut self, t: f32) -> Result<()> {
        self.command_sender.send(PlayerCommand::Speed(t))?;
        Ok(())
    }

    pub fn set_volume(&mut self, t: f32) -> Result<()> {
        self.command_sender.send(PlayerCommand::Volume(t))?;
        Ok(())
    }

    pub fn get_total_len(&mut self) -> Result<TDuration> {
        Ok(read_total_len(&self.total_len))
    }

    pub fn get_pos(&mut self, sink: StreamSink<String>) -> Result<()> {
        self.flutter_sink.clear_poison();
        {
            let mut guard = self.flutter_sink.lock().unwrap_or_else(|p| p.into_inner());
            *guard = Some(sink);
        }
        // 注册后立即上报一次当前状态
        self.command_sender.send(PlayerCommand::Position)?;
        Ok(())
    }

    pub fn is_playing(&self) -> bool {
        self.is_playing
    }
}
//
// #[cfg(test)]
// mod tests {
//     use std::thread;
//     use std::time::Duration;
//
//     use super::PlayMode;
//     use super::Player;
//     use super::Result;
//     #[test]
//     fn test1() -> Result<()> {
//         let mut player = Player::new()?;
//         player.set_playlist(vec![
//             "D:\\flutter_pro\\audio_player\\rust\\src\\music\\夜的第七章.mp3".to_string(),
//             "D:\\flutter_pro\\audio_player\\rust\\src\\music\\118806715.mp3".to_string(),
//             "D:\\flutter_pro\\audio_player\\rust\\src\\music\\614252728.mp3".to_string(),
//         ]);
//
//         // 开始播放
//         player.play(0)?;
//
//         // 设置循环播放模式
//         player.set_play_mode(PlayMode::Loop)?;
//
//         player.seek(0.6);
//
//         // // 播放5秒后切换到下一首
//         // thread::sleep(Duration::from_secs(5));
//         // player.next_song()?;
//         //
//         // // 再播放5秒后切换到上一首
//         // thread::sleep(Duration::from_secs(5));
//         // player.previous_song()?;
//         //
//         // // 设置随机播放模式
//         // player.set_play_mode(PlayMode::Random)?;
//         //
//         // // 再播放10秒后停止
//         // thread::sleep(Duration::from_secs(10));
//        // player.stop()?;
//
//         Ok(())
//     }
// }
