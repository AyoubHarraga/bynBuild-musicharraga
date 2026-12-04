import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

final lib = Lib();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

const unknown = 'غير معروف';
const _exts = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus'};
const _skipDirs = {'Android', 'Ringtones', 'Notifications', 'Alarms'};

String fmt(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '${d.inMinutes}:$ss';
}

class Song {
  final String path, title, artist, album;
  final int ms, added;
  const Song(this.path, this.title, this.artist, this.album, this.ms, this.added);

  factory Song.fromJson(Map j) => Song(j['p'] as String, j['t'] as String,
      j['a'] as String, j['l'] as String, j['d'] as int, j['m'] as int);
}

List<Map<String, dynamic>> _scan(List<String> roots) {
  final out = <Map<String, dynamic>>[];
  final seen = <String>{};
  void walk(Directory d) {
    List<FileSystemEntity> items;
    try {
      items = d.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final e in items) {
      final name = e.path.split('/').last;
      if (name.startsWith('.')) continue;
      if (e is Directory) {
        if (!_skipDirs.contains(name)) walk(e);
      } else if (e is File) {
        final dot = name.lastIndexOf('.');
        if (dot <= 0 || !_exts.contains(name.substring(dot + 1).toLowerCase())) continue;
        try {
          final st = e.statSync();
          if (st.size < 100 * 1024 || !seen.add(e.path)) continue;
          var title = name.substring(0, dot);
          var artist = unknown;
          var album = unknown;
          var ms = 0;
          try {
            final m = readMetadata(e, getImage: false);
            if ((m.title ?? '').trim().isNotEmpty) title = m.title!.trim();
            if ((m.artist ?? '').trim().isNotEmpty) artist = m.artist!.trim();
            if ((m.album ?? '').trim().isNotEmpty) album = m.album!.trim();
            ms = m.duration?.inMilliseconds ?? 0;
          } catch (_) {}
          out.add({
            'p': e.path,
            't': title,
            'a': artist,
            'l': album,
            'd': ms,
            'm': st.modified.millisecondsSinceEpoch,
          });
        } catch (_) {}
      }
    }
  }

  for (final r in roots) {
    walk(Directory(r));
  }
  return out;
}

Uint8List? _cover(String path) {
  try {
    final m = readMetadata(File(path), getImage: true);
    if (m.pictures.isNotEmpty) return m.pictures.first.bytes;
  } catch (_) {}
  return null;
}

enum SortBy { title, artist, album, recent }

class Lib extends ChangeNotifier {
  final eq = AndroidEqualizer();
  final loud = AndroidLoudnessEnhancer();
  late final AudioPlayer player =
      AudioPlayer(audioPipeline: AudioPipeline(androidAudioEffects: [loud, eq]));
  late SharedPreferences _sp;

  final dark = ValueNotifier<bool>(true);
  List<Song> songs = [], view = [], queue = [];
  Map<String, Song> byPath = {};
  Map<String, List<Song>> albums = {}, artists = {};
  Set<String> favs = {};
  Map<String, List<String>> playlists = {};
  SortBy sort = SortBy.title;
  bool scanning = false, permDenied = false, eqOn = false;
  double boost = 0;
  List<double> eqGains = [];
  DateTime? sleepEnd;

  ConcatenatingAudioSource? _src;
  Timer? _sleep;
  bool _fx = false;
  final _covers = <String, Future<Uint8List?>>{};

  Future<void> init() async {
    _sp = await SharedPreferences.getInstance();
    dark.value = _sp.getBool('dark') ?? true;
    sort = SortBy.values[(_sp.getInt('sort') ?? 0).clamp(0, SortBy.values.length - 1).toInt()];
    favs = (_sp.getStringList('favs') ?? []).toSet();
    eqOn = _sp.getBool('eqOn') ?? false;
    boost = _sp.getDouble('boost') ?? 0;
    eqGains = (_sp.getStringList('eqG') ?? []).map((e) => double.tryParse(e) ?? 0.0).toList();
    try {
      final pl = _sp.getString('pls');
      if (pl != null) {
        playlists = (jsonDecode(pl) as Map)
            .map((k, v) => MapEntry(k.toString(), List<String>.from(v as List)));
      }
      final cs = _sp.getString('songs');
      if (cs != null) {
        songs = (jsonDecode(cs) as List).map((e) => Song.fromJson(e as Map)).toList();
      }
    } catch (_) {}
    _resort();
    player.currentIndexStream.listen((_) => notifyListeners());
    player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace s) {
      toast('تعذّر تشغيل هذا الملف');
      if (player.hasNext) player.seekToNext();
    });
    unawaited(_boot());
  }

  Future<void> _boot() async {
    if (await grant()) await scan();
  }

  void toast(String m) => messengerKey.currentState
    ?..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<bool> grant({bool user = false}) async {
    try {
      final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      final p = sdk >= 33 ? Permission.audio : Permission.storage;
      var s = await p.status;
      if (!s.isGranted) s = await p.request();
      if (sdk >= 33) await Permission.notification.request();
      if (user && s.isPermanentlyDenied) await openAppSettings();
      permDenied = !s.isGranted;
      notifyListeners();
      return s.isGranted;
    } catch (_) {
      permDenied = true;
      notifyListeners();
      return false;
    }
  }

  Future<void> refresh() async {
    if (await grant(user: true)) await scan();
  }

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    try {
      final roots = <String>['/storage/emulated/0'];
      try {
        for (final e in Directory('/storage').listSync()) {
          final n = e.path.split('/').last;
          if (e is Directory && n != 'emulated' && n != 'self') roots.add(e.path);
        }
      } catch (_) {}
      final res = await compute(_scan, roots);
      songs = res.map((e) => Song.fromJson(e)).toList();
      await _sp.setString('songs', jsonEncode(res));
      _resort();
    } catch (_) {
      toast('تعذّر فحص الملفات');
    }
    scanning = false;
    notifyListeners();
  }

  void _resort() {
    int c(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    final l = [...songs];
    switch (sort) {
      case SortBy.title:
        l.sort((a, b) => c(a.title, b.title));
      case SortBy.artist:
        l.sort((a, b) {
          final r = c(a.artist, b.artist);
          return r != 0 ? r : c(a.title, b.title);
        });
      case SortBy.album:
        l.sort((a, b) {
          final r = c(a.album, b.album);
          return r != 0 ? r : c(a.title, b.title);
        });
      case SortBy.recent:
        l.sort((a, b) => b.added.compareTo(a.added));
    }
    view = l;
    byPath = {for (final s in songs) s.path: s};
    albums = _group(l, (s) => s.album);
    artists = _group(l, (s) => s.artist);
  }

  Map<String, List<Song>> _group(List<Song> l, String Function(Song) k) {
    final m = <String, List<Song>>{};
    for (final s in l) {
      (m[k(s)] ??= []).add(s);
    }
    final keys = m.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final k in keys) k: m[k]!};
  }

  void setSort(SortBy s) {
    sort = s;
    _sp.setInt('sort', s.index);
    _resort();
    notifyListeners();
  }

  void toggleTheme() {
    dark.value = !dark.value;
    _sp.setBool('dark', dark.value);
    notifyListeners();
  }

  // ---------- التشغيل ----------
  Song? get current {
    final i = player.currentIndex;
    return (i != null && i < queue.length) ? queue[i] : null;
  }

  AudioSource _source(Song s) => AudioSource.uri(
        Uri.file(s.path),
        tag: MediaItem(
          id: s.path,
          title: s.title,
          artist: s.artist,
          album: s.album,
          duration: s.ms > 0 ? Duration(milliseconds: s.ms) : null,
        ),
      );

  Future<void> play(List<Song> list, int index, {bool? shuffle}) async {
    if (list.isEmpty) return;
    try {
      queue = [...list];
      _src = ConcatenatingAudioSource(children: queue.map(_source).toList());
      if (shuffle != null) await player.setShuffleModeEnabled(shuffle);
      await player.setAudioSource(_src!, initialIndex: index, initialPosition: Duration.zero);
      if (shuffle == true) await player.shuffle();
      unawaited(player.play());
      if (!_fx) {
        _fx = true;
        unawaited(_applyFx());
      }
      notifyListeners();
    } catch (_) {
      toast('تعذّر تشغيل الملف');
    }
  }

  Future<void> playNext(Song s) => _enqueue(s, next: true);
  Future<void> addToQueue(Song s) => _enqueue(s, next: false);

  Future<void> _enqueue(Song s, {required bool next}) async {
    if (_src == null || queue.isEmpty) {
      await play([s], 0);
      return;
    }
    final i = next ? (player.currentIndex ?? -1) + 1 : queue.length;
    queue.insert(i, s);
    await _src!.insert(i, _source(s));
    toast(next ? 'ستُشغَّل بعد الأغنية الحالية' : 'أُضيفت إلى قائمة التشغيل');
    notifyListeners();
  }

  Future<void> moveInQueue(int a, int b) async {
    final s = queue.removeAt(a);
    queue.insert(b, s);
    await _src!.move(a, b);
    notifyListeners();
  }

  Future<void> removeFromQueue(int i) async {
    queue.removeAt(i);
    await _src!.removeAt(i);
    if (queue.isEmpty) await player.stop();
    notifyListeners();
  }

  void toggle() {
    if (player.playing) {
      player.pause();
      return;
    }
    if (player.processingState == ProcessingState.completed) {
      player.seek(Duration.zero, index: 0);
    }
    player.play();
  }

  void prev() {
    if (player.position.inSeconds > 3 || !player.hasPrevious) {
      player.seek(Duration.zero);
    } else {
      player.seekToPrevious();
    }
  }

  void setSleep(int? min) {
    _sleep?.cancel();
    sleepEnd = null;
    if (min != null) {
      sleepEnd = DateTime.now().add(Duration(minutes: min));
      _sleep = Timer(Duration(minutes: min), () {
        player.pause();
        sleepEnd = null;
        notifyListeners();
      });
      toast('سيتوقف التشغيل بعد $min دقيقة');
    }
    notifyListeners();
  }

  Future<Uint8List?> cover(String path) {
    final c = _covers[path];
    if (c != null) return c;
    if (_covers.length > 60) _covers.remove(_covers.keys.first);
    return _covers[path] = compute(_cover, path);
  }

  // ---------- المفضلة والقوائم ----------
  bool isFav(Song s) => favs.contains(s.path);

  void toggleFav(Song s) {
    if (!favs.remove(s.path)) favs.add(s.path);
    _sp.setStringList('favs', favs.toList());
    notifyListeners();
  }

  void _savePl() {
    _sp.setString('pls', jsonEncode(playlists));
    notifyListeners();
  }

  void createPlaylist(String n) {
    playlists.putIfAbsent(n, () => []);
    _savePl();
  }

  void deletePlaylist(String n) {
    playlists.remove(n);
    _savePl();
  }

  void addToPlaylist(String n, Song s) {
    final l = playlists.putIfAbsent(n, () => []);
    if (l.contains(s.path)) {
      toast('الأغنية موجودة في "$n"');
      return;
    }
    l.add(s.path);
    _savePl();
    toast('أُضيفت إلى "$n"');
  }

  void removeFromPlaylist(String n, Song s) {
    playlists[n]?.remove(s.path);
    _savePl();
  }

  List<Song> playlistSongs(String n) =>
      (playlists[n] ?? []).map((p) => byPath[p]).whereType<Song>().toList();

  // ---------- المعادل ----------
  Future<void> _applyFx() async {
    try {
      await eq.setEnabled(eqOn);
      final ps = await eq.parameters;
      for (var i = 0; i < ps.bands.length && i < eqGains.length; i++) {
        await ps.bands[i]
            .setGain(eqGains[i].clamp(ps.minDecibels, ps.maxDecibels).toDouble());
      }
      await loud.setEnabled(boost > 0);
      await loud.setTargetGain(boost);
    } catch (_) {}
  }

  double gainOf(int i, AndroidEqualizerParameters ps) =>
      (i < eqGains.length ? eqGains[i] : 0.0).clamp(ps.minDecibels, ps.maxDecibels).toDouble();

  Future<void> setEqOn(bool v) async {
    eqOn = v;
    notifyListeners();
    await eq.setEnabled(v);
    saveFx();
  }

  Future<void> setBand(AndroidEqualizerBand b, AndroidEqualizerParameters ps, double v) async {
    while (eqGains.length < ps.bands.length) {
      eqGains.add(0);
    }
    v = v.clamp(ps.minDecibels, ps.maxDecibels).toDouble();
    eqGains[b.index] = v;
    notifyListeners();
    await b.setGain(v);
  }

  Future<void> applyPreset(List<double> p, AndroidEqualizerParameters ps) async {
    final n = ps.bands.length;
    for (var i = 0; i < n; i++) {
      final t = n == 1 ? 0.0 : i / (n - 1) * (p.length - 1);
      final a = t.floor();
      final b = min(a + 1, p.length - 1);
      final v = (p[a] + (p[b] - p[a]) * (t - a)) * ps.maxDecibels * 0.7;
      await setBand(ps.bands[i], ps, v);
    }
    saveFx();
  }

  Future<void> setBoost(double v) async {
    boost = v;
    notifyListeners();
    await loud.setEnabled(v > 0);
    await loud.setTargetGain(v);
  }

  void saveFx() {
    _sp.setBool('eqOn', eqOn);
    _sp.setDouble('boost', boost);
    _sp.setStringList('eqG', eqGains.map((e) => e.toString()).toList());
  }
}
