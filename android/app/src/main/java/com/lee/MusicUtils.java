package com.lee;

import android.media.MediaMetadataRetriever;
import android.os.Build;
import android.util.Log;

import androidx.annotation.RequiresApi;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;

public class MusicUtils {
    private final static String TAG = MusicUtils.class.getSimpleName();
    private final static String TRACK_SEPARATORS = "._-、．－＿。–—−﹣";
    private final static String DASH_SEPARATORS = "-–—−－﹣";

    @RequiresApi(api = Build.VERSION_CODES.GINGERBREAD_MR1)
    public static String getSongMetadata(String filePath) {
        Log.i(TAG, "getSongMetadata  filePath: " + filePath);
        String title = null;
        String artist = null;
        String album = null;
        String year = null;
        String track = null;
        String genre = null;

        MediaMetadataRetriever retriever = null;
        try {
            retriever = createRetriever(filePath);
            if (retriever != null) {
                title = cleanText(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE));
                artist = cleanText(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST));
                if (!isUsable(artist)) {
                    artist = cleanText(retriever.extractMetadata(
                            MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST));
                }
                album = cleanText(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM));
                year = cleanText(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR));
                track = normalizeTrack(cleanText(
                        retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER)));
                genre = cleanText(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_GENRE));
            }
        } catch (Exception e) {
            Log.w(TAG, "getSongMetadata failed for " + filePath, e);
        } finally {
            if (retriever != null) {
                releaseRetriever(retriever);
            }
        }

        String[] fallback = parseFileName(filePath);
        if (!isUsable(title)) {
            title = fallback[1];
        }
        if (!isUsable(artist)) {
            artist = isUsable(fallback[0]) ? fallback[0] : "Unknown";
        }

        try {
            JSONObject json = new JSONObject();
            json.put("title", title == null ? "" : title);
            json.put("artist", artist == null ? "" : artist);
            json.put("album", album == null ? "" : album);
            json.put("year", year == null ? "" : year);
            json.put("track", track == null ? "" : track);
            json.put("genre", genre == null ? "" : genre);
            String res = json.toString();
            Log.i(TAG, "getSongMetadata  res: " + res);
            return res;
        } catch (Exception e) {
            Log.w(TAG, "getSongMetadata json failed", e);
            return "";
        }
    }

    private static String normalizeTrack(String value) {
        if (value == null) {
            return null;
        }
        String result = value.split("/")[0].trim();
        return result.isEmpty() ? null : result;
    }

    private static String cleanText(String value) {
        if (value == null) {
            return null;
        }
        String text = value.replace("\u0000", "").trim();
        if (text.isEmpty() || text.equalsIgnoreCase("null")) {
            return null;
        }
        return text;
    }

    private static boolean isUsable(String value) {
        String text = cleanText(value);
        return text != null && !text.equalsIgnoreCase("unknown");
    }

    private static void releaseRetriever(MediaMetadataRetriever retriever) {
        try {
            retriever.release();
        } catch (Exception e) {
            Log.w(TAG, "MediaMetadataRetriever release failed", e);
        }
    }

    private static MediaMetadataRetriever createRetriever(String filePath) {
        MediaMetadataRetriever retriever = new MediaMetadataRetriever();
        try {
            retriever.setDataSource(filePath);
            return retriever;
        } catch (Exception pathError) {
            Log.w(TAG, "setDataSource(path) failed for " + filePath, pathError);
            releaseRetriever(retriever);
        }

        File file = filePath == null ? null : new File(filePath);
        if (file == null || !file.isFile()) {
            return null;
        }

        retriever = new MediaMetadataRetriever();
        try (FileInputStream input = new FileInputStream(file)) {
            retriever.setDataSource(input.getFD());
            return retriever;
        } catch (Exception fdError) {
            Log.w(TAG, "setDataSource(fd) failed for " + filePath, fdError);
            releaseRetriever(retriever);
        }
        return null;
    }

    private static String stripTrackPrefix(String name) {
        int idx = 0;
        int digits = 0;
        while (idx < name.length() && digits < 3) {
            char c = name.charAt(idx);
            if (c >= '0' && c <= '9') {
                digits++;
                idx++;
            } else {
                break;
            }
        }
        if (digits == 0 || idx >= name.length()) {
            return name;
        }
        if (name.charAt(idx) >= '0' && name.charAt(idx) <= '9') {
            return name;
        }
        int restStart = idx;
        while (restStart < name.length() && Character.isWhitespace(name.charAt(restStart))) {
            restStart++;
        }
        if (restStart >= name.length()) {
            return name;
        }
        boolean hadSpace = restStart > idx;
        char first = name.charAt(restStart);
        if (TRACK_SEPARATORS.indexOf(first) >= 0) {
            int after = restStart + 1;
            while (after < name.length()) {
                char c = name.charAt(after);
                if (Character.isWhitespace(c) || TRACK_SEPARATORS.indexOf(c) >= 0) {
                    after++;
                } else {
                    break;
                }
            }
            if (after < name.length()) {
                return name.substring(after);
            }
        } else if (hadSpace) {
            return name.substring(restStart);
        }
        return name;
    }

    private static boolean isAsciiAlpha(char c) {
        return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
    }

    private static boolean isAsciiDigit(char c) {
        return c >= '0' && c <= '9';
    }

    private static boolean isAsciiAlnum(char c) {
        return isAsciiAlpha(c) || isAsciiDigit(c);
    }

    private static boolean looksLikeInternalAsciiHyphen(
            String name, int pos, String left, String right) {
        if (name.charAt(pos) != '-') {
            return false;
        }
        if (pos == 0 || pos + 1 >= name.length()) {
            return false;
        }
        char prev = name.charAt(pos - 1);
        char next = name.charAt(pos + 1);
        if (!isAsciiAlnum(prev) || !isAsciiAlnum(next)) {
            return false;
        }
        if (left.length() == 1 && isAsciiAlpha(left.charAt(0))) {
            return true;
        }
        int end = 0;
        while (end < right.length()) {
            char c = right.charAt(end);
            if (Character.isWhitespace(c) || DASH_SEPARATORS.indexOf(c) >= 0) {
                break;
            }
            end++;
        }
        return end == 1 && isAsciiAlpha(right.charAt(0));
    }

    private static String[] splitArtistTitle(String name) {
        for (int i = 1; i < name.length() - 1; i++) {
            if (DASH_SEPARATORS.indexOf(name.charAt(i)) < 0) {
                continue;
            }
            String left = name.substring(0, i).trim();
            String right = name.substring(i + 1).trim();
            if (left.isEmpty() || right.isEmpty()) {
                continue;
            }
            if (looksLikeInternalAsciiHyphen(name, i, left, right)) {
                continue;
            }
            return new String[]{left, right};
        }
        return null;
    }

    private static String[] parseFileName(String filePath) {
        if (filePath == null) {
            return new String[]{null, ""};
        }
        String name = filePath;
        int slash = Math.max(name.lastIndexOf('/'), name.lastIndexOf('\\'));
        if (slash >= 0) {
            name = name.substring(slash + 1);
        }
        int dot = name.lastIndexOf('.');
        if (dot > 0) {
            name = name.substring(0, dot);
        }
        name = name.trim();
        if (name.isEmpty()) {
            return new String[]{null, ""};
        }
        String cleaned = stripTrackPrefix(name).trim();
        if (cleaned.isEmpty()) {
            return new String[]{null, name};
        }
        String[] parts = splitArtistTitle(cleaned);
        if (parts != null) {
            String artist = cleanText(parts[0]);
            String title = cleanText(parts[1]);
            return new String[]{artist, title != null ? title : cleaned};
        }
        String onlyTitle = cleanText(cleaned);
        return new String[]{null, onlyTitle != null ? onlyTitle : name};
    }

    @RequiresApi(api = Build.VERSION_CODES.GINGERBREAD_MR1)
    public static String extractMetadata(String filePath) {
        return getSongMetadata(filePath);
    }
}
