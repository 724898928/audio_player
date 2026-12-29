import 'dart:async';
import 'dart:io';

import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../model/Song.dart';

class DatabaseHelper {
  // 数据库表名和字段
  final String dbName = 'songs.db';
  final String tableName = 'songs';
  final String id = 'id';
  final String title = 'title';
  final String artist = 'artist';
  final String album = 'album';
  final String imgItems = 'imgItems';
  final String lyrics = 'lyrics';
  final String url = 'url';
  final String year = 'year';
  final String track = 'track';
  final String genre = 'genre';
  final String isFavorite = 'isFavorite';
  final String orderIndex = 'orderIndex';
  static const int _dbVersion = 2;

  static final DatabaseHelper instance = DatabaseHelper._internal();

  factory DatabaseHelper() => DatabaseHelper._internal();
  static Database? _database;

  DatabaseHelper._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    if (Platform.isAndroid) {
      String path = join(await getDatabasesPath(), dbName);
      return await openDatabase(path,
          version: _dbVersion, onCreate: _onCreate, onUpgrade: _onUpgrade);
    } else if (Platform.isWindows) {
      final supportDir = await getApplicationSupportDirectory();
      final dbPath = join(supportDir.path, dbName);
      return await databaseFactoryFfi.openDatabase(dbPath,
          options: OpenDatabaseOptions(
            version: _dbVersion,
            onCreate: _onCreate,
            onUpgrade: _onUpgrade,
          ));
    } else {
      throw Exception('Unsupported platform');
    }
  }

  FutureOr<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableName(
        $id INTEGER PRIMARY KEY AUTOINCREMENT,
        $title TEXT NOT NULL,
        $artist TEXT,
        $album  TEXT,
        $imgItems TEXT,
        $lyrics TEXT,
        $url TEXT,
        $track TEXT,
        $year CHAR(10),
        $genre INTEGER DEFAULT 0,
        $isFavorite INTEGER DEFAULT 0,
        $orderIndex INTEGER DEFAULT 0
      )
    ''');
  }

  FutureOr<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
          'ALTER TABLE $tableName ADD COLUMN $orderIndex INTEGER DEFAULT 0');
      await db.execute('UPDATE $tableName SET $orderIndex = rowid');
    }
  }

  Future<int> _nextOrderIndex(DatabaseExecutor db) async {
    final rows = await db
        .rawQuery('SELECT MAX($orderIndex) AS maxOrder FROM $tableName');
    final max = rows.isEmpty ? null : rows.first['maxOrder'];
    return (max is int ? max : -1) + 1;
  }

  // 查询收藏的歌曲
  Future<List<ProSong>> getFavorites() async {
    final db = await database;
    final maps = await db.query(
      tableName,
      where: 'isFavorite = ?',
      whereArgs: [1],
      orderBy: '$orderIndex ASC, rowid ASC',
    );
    return List.generate(maps.length, (i) => ProSong.fromJson(maps[i]));
  }

// 模糊搜索标题
  Future<List<ProSong>> searchSongs(String keyword) async {
    final db = await database;
    final maps = await db.query(
      tableName,
      where: 'title LIKE ?',
      whereArgs: ['%$keyword%'],
      orderBy: '$orderIndex ASC, rowid ASC',
    );
    return List.generate(maps.length, (i) => ProSong.fromJson(maps[i]));
  }

  Future<void> batchInsert(List<ProSong> songs) async {
    final db = await database;
    await db.transaction((txn) async {
      var nextOrder = await _nextOrderIndex(txn);
      for (var song in songs) {
        final values = song.toSqlMap()..[orderIndex] = nextOrder++;
        final newId = await txn.insert(tableName, values);
        if (song.id == null && newId > 0) {
          song.id = newId.toString();
        }
      }
    });
  }

  Future<int> addSong(ProSong song) async {
    final db = await database;
    final values = song.toSqlMap()
      ..[orderIndex] = await _nextOrderIndex(db);
    final newId = await db.insert(tableName, values);
    if (song.id == null && newId > 0) {
      song.id = newId.toString();
    }
    return newId;
  }

  Future<int> delSong(ProSong song) async {
    final db = await database;
    var deleted = 0;
    if (song.id != null) {
      deleted = await db.delete(
        tableName,
        where: 'id = ?',
        whereArgs: [song.id],
      );
    }
    if (deleted == 0 && (song.url ?? '').isNotEmpty) {
      deleted = await db.delete(
        tableName,
        where: '$url = ?',
        whereArgs: [song.url],
      );
    }
    return deleted;
  }

  Future<int> updateSongByUrl(ProSong song) async {
    final db = await database;
    final values = song.toSqlMap()..remove(id);
    return await db.update(
      tableName,
      values,
      where: '$url = ?',
      whereArgs: [song.url],
    );
  }

  Future<int> upsertSong(ProSong song) async {
    final db = await database;
    final values = song.toSqlMap()..remove(id);
    var updated = 0;
    if (song.id != null) {
      updated = await db.update(tableName, values,
          where: '$id = ?', whereArgs: [song.id]);
    }
    if (updated == 0 && (song.url ?? '').isNotEmpty) {
      updated = await db.update(tableName, values,
          where: '$url = ?', whereArgs: [song.url]);
    }
    if (updated == 0) {
      final insertValues = song.toSqlMap()
        ..[orderIndex] = await _nextOrderIndex(db);
      final newId = await db.insert(tableName, insertValues);
      if (song.id == null && newId > 0) {
        song.id = newId.toString();
      }
      return newId;
    }
    return updated;
  }

  Future<void> updateOrder(List<ProSong> songs) async {
    final db = await database;
    await db.transaction((txn) async {
      for (var i = 0; i < songs.length; i++) {
        final song = songs[i];
        final values = {orderIndex: i};
        var updated = 0;
        if ((song.url ?? '').isNotEmpty) {
          updated = await txn.update(tableName, values,
              where: '$url = ?', whereArgs: [song.url]);
        }
        if (updated == 0 && song.id != null) {
          await txn.update(tableName, values,
              where: '$id = ?', whereArgs: [song.id]);
        }
      }
    });
  }

  Future<List<ProSong>> getSongs({bool? favorite}) async {
    final db = await database;
    List<Map<String, dynamic>> maps;
    if (favorite != null) {
      maps = await db.query(tableName,
          where: '$isFavorite = ?',
          whereArgs: [favorite ? 1 : 0],
          orderBy: '$orderIndex ASC, rowid ASC');
    } else {
      maps = await db.query(tableName, orderBy: '$orderIndex ASC, rowid ASC');
    }
    return maps.map((e) => ProSong.fromJson(e)).toList();
  }
}
