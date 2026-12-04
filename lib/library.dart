import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'core.dart';
import 'player.dart';

class Art extends StatelessWidget {
  final String path;
  final double size, radius;
  const Art(this.path, {super.key, this.size = 48, this.radius = 8});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ph = Container(
      color: cs.primaryContainer,
      alignment: Alignment.center,
      child: Icon(Icons.music_note, size: size * 0.5, color: cs.onPrimaryContainer),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: FutureBuilder<Uint8List?>(
          future: lib.cover(path),
          builder: (_, snap) {
            final b = snap.data;
            if (b == null) return ph;
            return Image.memory(
              b,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              cacheWidth: (size * 2).round().clamp(64, 900).toInt(),
              errorBuilder: (_, __, ___) => ph,
            );
          },
        ),
      ),
    );
  }
}

Future<String?> askName(BuildContext context) async {
  final c = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('اسم القائمة'),
      content: TextField(controller: c, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ')),
      ],
    ),
  );
  return (r == null || r.isEmpty) ? null : r;
}

Future<void> pickPlaylist(BuildContext context, Song s) async {
  const newKey = '\u0000new';
  final names = lib.playlists.keys.toList();
  final r = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        ListTile(
            leading: const Icon(Icons.add),
            title: const Text('قائمة جديدة'),
            onTap: () => Navigator.pop(c, newKey)),
        for (final n in names)
          ListTile(
              leading: const Icon(Icons.queue_music),
              title: Text(n),
              onTap: () => Navigator.pop(c, n)),
      ]),
    ),
  );
  if (r == null) return;
  if (r == newKey) {
    if (!context.mounted) return;
    final n = await askName(context);
    if (n == null) return;
    lib.createPlaylist(n);
    lib.addToPlaylist(n, s);
  } else {
    lib.addToPlaylist(r, s);
  }
}

class SongMenu extends StatelessWidget {
  final Song s;
  final String? playlist;
  const SongMenu(this.s, {super.key, this.playlist});

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        onSelected: (v) {
          switch (v) {
            case 'next':
              lib.playNext(s);
            case 'queue':
              lib.addToQueue(s);
            case 'fav':
              lib.toggleFav(s);
            case 'pl':
              pickPlaylist(context, s);
            case 'rm':
              lib.removeFromPlaylist(playlist!, s);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'next', child: Text('تشغيل بعد الحالية')),
          const PopupMenuItem(value: 'queue', child: Text('إضافة إلى قائمة التشغيل')),
          PopupMenuItem(
              value: 'fav',
              child: Text(lib.isFav(s) ? 'إزالة من المفضلة' : 'إضافة إلى المفضلة')),
          const PopupMenuItem(value: 'pl', child: Text('إضافة إلى قائمة')),
          if (playlist != null) const PopupMenuItem(value: 'rm', child: Text('إزالة من هذه القائمة')),
        ],
      );
}

class SongList extends StatelessWidget {
  final List<Song> songs;
  final String? playlist;
  final Widget? empty;
  const SongList(this.songs, {super.key, this.playlist, this.empty});

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) return Center(child: empty ?? const Text('لا توجد أغانٍ'));
    final cur = lib.current?.path;
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 12, 0),
        child: Row(children: [
          Expanded(child: Text('${songs.length} أغنية')),
          TextButton.icon(
            icon: const Icon(Icons.shuffle),
            label: const Text('عشوائي'),
            onPressed: () => lib.play(songs, Random().nextInt(songs.length), shuffle: true),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: const Text('تشغيل'),
            onPressed: () => lib.play(songs, 0, shuffle: false),
          ),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          itemExtent: 72,
          itemCount: songs.length,
          itemBuilder: (_, i) {
            final s = songs[i];
            final on = s.path == cur;
            return ListTile(
              leading: Art(s.path),
              title: Text(s.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: on ? TextStyle(color: cs.primary, fontWeight: FontWeight.bold) : null),
              subtitle: Text(
                  '${s.artist}${s.ms > 0 ? ' • ${fmt(Duration(milliseconds: s.ms))}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              trailing: SongMenu(s, playlist: playlist),
              onTap: () => lib.play(songs, i),
            );
          },
        ),
      ),
    ]);
  }
}

class GroupPage extends StatelessWidget {
  final String title;
  final List<Song> Function() get;
  final String? playlist;
  const GroupPage({super.key, required this.title, required this.get, this.playlist});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListenableBuilder(
          listenable: lib,
          builder: (_, __) => SongList(get(), playlist: playlist, empty: const Text('لا توجد أغانٍ هنا')),
        ),
        bottomNavigationBar: const MiniPlayer(),
      );
}

class GroupList extends StatelessWidget {
  final Map<String, List<Song>> groups;
  final List<Song> Function(String) get;
  final bool round;
  const GroupList({super.key, required this.groups, required this.get, required this.round});

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const Center(child: Text('لا يوجد شيء لعرضه'));
    final names = groups.keys.toList();
    return ListView.builder(
      itemExtent: 72,
      itemCount: names.length,
      itemBuilder: (_, i) {
        final n = names[i];
        final l = groups[n]!;
        return ListTile(
          leading: Art(l.first.path, size: 52, radius: round ? 26 : 8),
          title: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${l.length} أغنية'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => GroupPage(title: n, get: () => get(n))),
          ),
        );
      },
    );
  }
}

class PlaylistsTab extends StatelessWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final names = lib.playlists.keys.toList();
          return ListView(children: [
            ListTile(
              leading: const Icon(Icons.add_circle_outline),
              title: const Text('قائمة تشغيل جديدة'),
              onTap: () async {
                final n = await askName(context);
                if (n != null) lib.createPlaylist(n);
              },
            ),
            for (final n in names)
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: Text(n),
                subtitle: Text('${lib.playlistSongs(n).length} أغنية'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: Text('حذف "$n"؟'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
                          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف')),
                        ],
                      ),
                    );
                    if (ok == true) lib.deletePlaylist(n);
                  },
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GroupPage(title: n, playlist: n, get: () => lib.playlistSongs(n)),
                  ),
                ),
              ),
          ]);
        },
      );
}
