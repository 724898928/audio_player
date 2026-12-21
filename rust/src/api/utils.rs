use std::path::Path;

use crate::api::Result;
use id3::{Tag, TagLike};
use lazy_static::lazy_static;
use serde_json::json;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::{MetadataRevision, StandardTagKey, Value};
use symphonia::core::probe::{Hint, ProbeResult};

lazy_static! {
    pub static ref MUSIC_EXTS: Vec<&'static str> = vec![".flac", ".mp3", ".wav", ".m4a", ".ogg"];
}

#[derive(Default)]
struct BasicTags {
    title: Option<String>,
    artist: Option<String>,
    album_artist: Option<String>,
    album: Option<String>,
    year: Option<String>,
    track: Option<String>,
    genre: Option<String>,
}

impl BasicTags {
    fn merge_missing(&mut self, other: BasicTags) {
        if self.title.is_none() {
            self.title = other.title;
        }
        if self.artist.is_none() {
            self.artist = other.artist;
        }
        if self.album_artist.is_none() {
            self.album_artist = other.album_artist;
        }
        if self.album.is_none() {
            self.album = other.album;
        }
        if self.year.is_none() {
            self.year = other.year;
        }
        if self.track.is_none() {
            self.track = other.track;
        }
        if self.genre.is_none() {
            self.genre = other.genre;
        }
    }
}

fn clean_tag(value: Option<&str>) -> Option<String> {
    let value = value?;
    let text = value.replace('\0', "");
    let text = text.trim();
    if text.is_empty() || text.eq_ignore_ascii_case("null") {
        return None;
    }
    Some(text.to_string())
}

fn clean_string(value: &str) -> Option<String> {
    let text = value.replace('\0', "");
    let text = text.trim();
    if text.is_empty() || text.eq_ignore_ascii_case("null") {
        return None;
    }
    Some(text.to_string())
}

fn is_dash(c: char) -> bool {
    matches!(c, '-' | '–' | '—' | '−' | '－' | '﹣')
}

fn strip_track_prefix(name: &str) -> &str {
    let mut idx = 0usize;
    let mut digits = 0usize;
    for (i, ch) in name.char_indices() {
        if ch.is_ascii_digit() && digits < 3 {
            digits += 1;
            idx = i + ch.len_utf8();
        } else {
            break;
        }
    }
    if digits == 0 || idx >= name.len() {
        return name;
    }
    let rest = &name[idx..];
    if rest.chars().next().map_or(false, |c| c.is_ascii_digit()) {
        return name;
    }
    let rest_trimmed = rest.trim_start_matches(|c: char| c.is_whitespace());
    if rest_trimmed.is_empty() {
        return name;
    }
    let had_space = rest_trimmed.len() != rest.len();
    let first = rest_trimmed.chars().next().unwrap();
    let is_separator = matches!(first, '.' | '_' | '、' | '．' | '＿' | '。') || is_dash(first);
    if is_separator {
        let after = &rest_trimmed[first.len_utf8()..];
        let after = after.trim_start_matches(|c: char| {
            c.is_whitespace() || matches!(c, '.' | '_' | '、' | '．' | '＿' | '。') || is_dash(c)
        });
        if !after.is_empty() {
            return after;
        }
    } else if had_space {
        return rest_trimmed;
    }
    name
}

fn looks_like_internal_ascii_hyphen(left: &str, right: &str) -> bool {
    let mut left_chars = left.chars();
    if let Some(ch) = left_chars.next() {
        if ch.is_ascii_alphabetic() && left_chars.next().is_none() {
            return true;
        }
    }
    let next_token = right
        .split(|c: char| c.is_whitespace() || is_dash(c))
        .next()
        .unwrap_or("");
    let mut token_chars = next_token.chars();
    if let Some(ch) = token_chars.next() {
        return ch.is_ascii_alphabetic() && token_chars.next().is_none();
    }
    false
}

fn split_artist_title(name: &str) -> Option<(&str, &str)> {
    for (idx, ch) in name.char_indices() {
        if !is_dash(ch) {
            continue;
        }
        let left = name[..idx].trim();
        let right = name[idx + ch.len_utf8()..].trim();
        if left.is_empty() || right.is_empty() {
            continue;
        }
        if ch == '-' {
            let prev = name[..idx].chars().next_back();
            let next = name[idx + ch.len_utf8()..].chars().next();
            if let (Some(prev), Some(next)) = (prev, next) {
                if prev.is_ascii_alphanumeric()
                    && next.is_ascii_alphanumeric()
                    && looks_like_internal_ascii_hyphen(left, right)
                {
                    continue;
                }
            }
        }
        return Some((left, right));
    }
    None
}

fn parse_file_name(name: &str) -> (Option<String>, String) {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return (None, String::new());
    }
    let cleaned = strip_track_prefix(trimmed).trim();
    if cleaned.is_empty() {
        return (None, trimmed.to_string());
    }
    if let Some((artist, title)) = split_artist_title(cleaned) {
        return (
            clean_string(artist),
            clean_string(title).unwrap_or_else(|| cleaned.to_string()),
        );
    }
    (
        None,
        clean_string(cleaned).unwrap_or_else(|| trimmed.to_string()),
    )
}

fn collect_metadata_tags(revision: &MetadataRevision, tags: &mut BasicTags) {
    for tag in revision.tags() {
        let value = match &tag.value {
            Value::String(v) => clean_string(v),
            Value::UnsignedInt(v) => Some(v.to_string()),
            Value::SignedInt(v) => Some(v.to_string()),
            Value::Float(v) => Some(v.to_string()),
            _ => None,
        };
        let Some(value) = value else { continue };
        let key = tag.key.to_ascii_lowercase();
        match tag.std_key {
            Some(StandardTagKey::TrackTitle) => {
                if tags.title.is_none() {
                    tags.title = Some(value);
                }
            }
            Some(StandardTagKey::Artist) => {
                if tags.artist.is_none() {
                    tags.artist = Some(value);
                }
            }
            Some(StandardTagKey::AlbumArtist) => {
                if tags.album_artist.is_none() {
                    tags.album_artist = Some(value);
                }
            }
            Some(StandardTagKey::Album) => {
                if tags.album.is_none() {
                    tags.album = Some(value);
                }
            }
            Some(StandardTagKey::Date) | Some(StandardTagKey::OriginalDate) => {
                if tags.year.is_none() {
                    tags.year = Some(value);
                }
            }
            Some(StandardTagKey::TrackNumber) => {
                if tags.track.is_none() {
                    tags.track = Some(value.split('/').next().unwrap_or("").trim().to_string());
                }
            }
            Some(StandardTagKey::Genre) => {
                if tags.genre.is_none() {
                    tags.genre = Some(value);
                }
            }
            _ => match key.as_str() {
                "title" => {
                    if tags.title.is_none() {
                        tags.title = Some(value);
                    }
                }
                "artist" => {
                    if tags.artist.is_none() {
                        tags.artist = Some(value);
                    }
                }
                "albumartist" | "album_artist" | "album artist" => {
                    if tags.album_artist.is_none() {
                        tags.album_artist = Some(value);
                    }
                }
                "album" => {
                    if tags.album.is_none() {
                        tags.album = Some(value);
                    }
                }
                "date" | "year" => {
                    if tags.year.is_none() {
                        tags.year = Some(value);
                    }
                }
                "tracknumber" | "track" => {
                    if tags.track.is_none() {
                        tags.track = Some(value.split('/').next().unwrap_or("").trim().to_string());
                    }
                }
                "genre" => {
                    if tags.genre.is_none() {
                        tags.genre = Some(value);
                    }
                }
                _ => {}
            },
        }
    }
}

fn read_symphonia_tags(path: &Path) -> Option<BasicTags> {
    let file = std::fs::File::open(path).ok()?;
    let mss = MediaSourceStream::new(Box::new(file), Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(ext);
    }
    let probe_result = symphonia::default::get_probe()
        .format(&hint, mss, &Default::default(), &Default::default())
        .ok()?;
    let ProbeResult {
        mut format,
        mut metadata,
    } = probe_result;

    let mut tags = BasicTags::default();
    if let Some(meta) = metadata.get() {
        if let Some(revision) = meta.current() {
            collect_metadata_tags(revision, &mut tags);
        }
    }
    {
        let meta = format.metadata();
        if let Some(revision) = meta.current() {
            collect_metadata_tags(revision, &mut tags);
        }
    }
    Some(tags)
}

fn read_mp4_box(file: &mut std::fs::File, pos: u64, end: u64) -> Option<([u8; 4], u64, u64)> {
    use std::io::{Read, Seek, SeekFrom};
    if pos + 8 > end {
        return None;
    }
    file.seek(SeekFrom::Start(pos)).ok()?;
    let mut header = [0u8; 8];
    file.read_exact(&mut header).ok()?;
    let mut size = u32::from_be_bytes([header[0], header[1], header[2], header[3]]) as u64;
    let typ = [header[4], header[5], header[6], header[7]];
    let mut header_len = 8u64;
    if size == 1 {
        let mut large = [0u8; 8];
        file.read_exact(&mut large).ok()?;
        size = u64::from_be_bytes(large);
        header_len = 16;
    } else if size == 0 {
        size = end.saturating_sub(pos);
    }
    if size < header_len {
        return None;
    }
    let box_end = pos.saturating_add(size).min(end);
    Some((typ, pos + header_len, box_end))
}

fn read_mp4_data_payload(file: &mut std::fs::File, start: u64, end: u64) -> Option<Vec<u8>> {
    use std::io::{Read, Seek, SeekFrom};
    let mut pos = start;
    while let Some((typ, content_start, box_end)) = read_mp4_box(file, pos, end) {
        if &typ == b"data" {
            let data_start = content_start + 8;
            if data_start <= box_end {
                let mut buf = vec![0u8; (box_end - data_start) as usize];
                file.seek(SeekFrom::Start(data_start)).ok()?;
                file.read_exact(&mut buf).ok()?;
                return Some(buf);
            }
        }
        if box_end <= pos {
            break;
        }
        pos = box_end;
    }
    None
}

fn parse_mp4_ilst(file: &mut std::fs::File, start: u64, end: u64, tags: &mut BasicTags) {
    let mut pos = start;
    while let Some((typ, content_start, box_end)) = read_mp4_box(file, pos, end) {
        if let Some(payload) = read_mp4_data_payload(file, content_start, box_end) {
            if typ == *b"trkn" {
                if payload.len() >= 4 {
                    let n = u16::from_be_bytes([payload[2], payload[3]]);
                    if n > 0 && tags.track.is_none() {
                        tags.track = Some(n.to_string());
                    }
                }
            } else if let Ok(text) = String::from_utf8(payload) {
                if let Some(text) = clean_string(&text) {
                    if typ == *b"\xA9nam" {
                        if tags.title.is_none() {
                            tags.title = Some(text);
                        }
                    } else if typ == *b"\xA9ART" {
                        if tags.artist.is_none() {
                            tags.artist = Some(text);
                        }
                    } else if typ == *b"aART" {
                        if tags.album_artist.is_none() {
                            tags.album_artist = Some(text);
                        }
                    } else if typ == *b"\xA9alb" {
                        if tags.album.is_none() {
                            tags.album = Some(text);
                        }
                    } else if typ == *b"\xA9day" {
                        if tags.year.is_none() {
                            tags.year = Some(text);
                        }
                    } else if typ == *b"\xA9gen" {
                        if tags.genre.is_none() {
                            tags.genre = Some(text);
                        }
                    }
                }
            }
        }
        if box_end <= pos {
            break;
        }
        pos = box_end;
    }
}

fn find_mp4_ilst(file: &mut std::fs::File, start: u64, end: u64, tags: &mut BasicTags) -> bool {
    let mut pos = start;
    while let Some((typ, content_start, box_end)) = read_mp4_box(file, pos, end) {
        if &typ == b"ilst" {
            parse_mp4_ilst(file, content_start, box_end, tags);
            return true;
        } else if &typ == b"moov" || &typ == b"udta" || &typ == b"meta" {
            let child_start = if &typ == b"meta" {
                content_start + 4
            } else {
                content_start
            };
            if child_start < box_end && find_mp4_ilst(file, child_start, box_end, tags) {
                return true;
            }
        }
        if box_end <= pos {
            break;
        }
        pos = box_end;
    }
    false
}

fn read_mp4_tags(path: &Path) -> Option<BasicTags> {
    let mut file = std::fs::File::open(path).ok()?;
    let len = file.metadata().ok()?.len();
    let mut tags = BasicTags::default();
    if !find_mp4_ilst(&mut file, 0, len, &mut tags) {
        return None;
    }
    Some(tags)
}

fn fill_from_id3(tags: &mut BasicTags, tag: &Tag) {
    if tags.title.is_none() {
        tags.title = clean_tag(tag.title());
    }
    if tags.artist.is_none() {
        tags.artist = clean_tag(tag.artist());
    }
    if tags.album_artist.is_none() {
        tags.album_artist = clean_tag(tag.album_artist());
    }
    if tags.album.is_none() {
        tags.album = clean_tag(tag.album());
    }
    if tags.year.is_none() {
        tags.year = tag.year().map(|v| v.to_string());
    }
    if tags.track.is_none() {
        tags.track = tag.track().map(|v| v.to_string());
    }
    if tags.genre.is_none() {
        tags.genre = clean_tag(tag.genre());
    }
}

pub fn get_song_metadata(file_path: &str) -> Result<String> {
    let path = Path::new(file_path);
    let file_stem = path
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .trim()
        .to_string();

    let mut tags = BasicTags::default();

    if let Ok(tag) = Tag::read_from_path(path) {
        fill_from_id3(&mut tags, &tag);
    }
    if tags.title.is_none() || tags.artist.is_none() {
        if let Ok(v1) = id3::v1::Tag::read_from_path(path) {
            let tag: Tag = v1.into();
            fill_from_id3(&mut tags, &tag);
        }
    }

    if tags.title.is_none() || tags.artist.is_none() {
        if let Some(extra) = read_symphonia_tags(path) {
            tags.merge_missing(extra);
        }
    }

    if tags.title.is_none() || tags.artist.is_none() {
        if let Some(extra) = read_mp4_tags(path) {
            tags.merge_missing(extra);
        }
    }

    let (file_artist, file_title) = parse_file_name(&file_stem);
    let title = tags
        .title
        .filter(|t| !t.eq_ignore_ascii_case("unknown"))
        .or_else(|| clean_string(&file_title))
        .unwrap_or_default();
    let artist = tags
        .artist
        .filter(|a| !a.eq_ignore_ascii_case("unknown"))
        .or_else(|| {
            tags.album_artist
                .filter(|a| !a.eq_ignore_ascii_case("unknown"))
        })
        .or(file_artist)
        .unwrap_or_default();

    Ok(json!({
        "title": title,
        "artist": artist,
        "album": tags.album.unwrap_or_default(),
        "year": tags.year.unwrap_or_default(),
        "track": tags.track.unwrap_or_default(),
        "genre": tags.genre.unwrap_or_default(),
    })
    .to_string())
}

pub fn http_get(url: &str) -> Result<String> {
    let response = reqwest::blocking::get(url)?;
    Ok(response.text()?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_artist_and_title_from_file_name() {
        assert_eq!(
            parse_file_name("01. 周杰伦 - 晴天"),
            (Some("周杰伦".to_string()), "晴天".to_string())
        );
        assert_eq!(
            parse_file_name("01 - 周杰伦 - 晴天"),
            (Some("周杰伦".to_string()), "晴天".to_string())
        );
        assert_eq!(
            parse_file_name("周杰伦－晴天"),
            (Some("周杰伦".to_string()), "晴天".to_string())
        );
        assert_eq!(
            parse_file_name("Tank-三国恋-电视剧《七剑下天山》主题曲"),
            (
                Some("Tank".to_string()),
                "三国恋-电视剧《七剑下天山》主题曲".to_string()
            )
        );
        assert_eq!(
            parse_file_name("S.H.E-Super Star-《独自等待》电影插曲"),
            (
                Some("S.H.E".to_string()),
                "Super Star-《独自等待》电影插曲".to_string()
            )
        );
        assert_eq!(
            parse_file_name("A-Lin - 歌名"),
            (Some("A-Lin".to_string()), "歌名".to_string())
        );
        assert_eq!(
            parse_file_name("A-Lin-歌名"),
            (Some("A-Lin".to_string()), "歌名".to_string())
        );
        assert_eq!(
            parse_file_name("Jay-Z-99 Problems"),
            (Some("Jay-Z".to_string()), "99 Problems".to_string())
        );
        assert_eq!(
            parse_file_name("01-Tank-三国恋"),
            (Some("Tank".to_string()), "三国恋".to_string())
        );
        assert_eq!(
            parse_file_name("The S#Arp - 눈물"),
            (Some("The S#Arp".to_string()), "눈물".to_string())
        );
        assert_eq!(parse_file_name("01、晴天"), (None, "晴天".to_string()));
        assert_eq!(
            parse_file_name("后来 (电视剧《真情》片尾曲)"),
            (None, "后来 (电视剧《真情》片尾曲)".to_string())
        );
        assert_eq!(
            parse_file_name("Mr. Brightside"),
            (None, "Mr. Brightside".to_string())
        );
    }

    #[test]
    fn metadata_json_is_valid_and_uses_file_fallback() {
        let raw = get_song_metadata("01. 周杰伦 - 晴天.flac").unwrap();
        let value: serde_json::Value = serde_json::from_str(&raw).unwrap();
        assert_eq!(value["title"], "晴天");
        assert_eq!(value["artist"], "周杰伦");

        let raw = get_song_metadata(
            "Sweety-樱花草-《米可，GO！》电视剧主题曲|《星苹果乐园》电视剧插曲.flac",
        )
        .unwrap();
        let value: serde_json::Value = serde_json::from_str(&raw).unwrap();
        assert_eq!(
            value["title"],
            "樱花草-《米可，GO！》电视剧主题曲|《星苹果乐园》电视剧插曲"
        );
        assert_eq!(value["artist"], "Sweety");
    }
}
