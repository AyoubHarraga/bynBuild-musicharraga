import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'core.dart';
import 'library.dart';

void openPlayer(BuildContext context) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NowPlaying(), fullscreenDialog: true),
    );

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final s = lib.current;
          if (s == null) return const SizedBox.shrink();
          final p = lib.player;
          return Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: SafeArea(
              top: false,
              child: InkWell(
                onTap: () => openPlayer(context),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  StreamBuilder<Duration>(
                    stream: p.positionStream,
                    builder: (_, sn) {
                      final total = (p.duration ?? Duration(milliseconds: s.ms)).inMilliseconds;
                      final v = total > 0
                          ? ((sn.data ?? Duration.zero).inMilliseconds / total).clamp(0.0, 1.0).toDouble()
                          : 0.0;
                      return LinearProgressIndicator(value: v, minHeight: 2);
                    },
                  ),
                  ListTile(
                    leading: Art(s.path, size: 44),
                    title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      StreamBuilder<bool>(
                        stream: p.playingStream,
                        initialData: p.playing,
                        builder: (_, sn) => IconButton(
                          icon: Icon((sn.data ?? false) ? Icons.pause : Icons.play_arrow),
                          onPressed: lib.toggle,
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.skip_next), onPressed: () => p.seekToNext()),
                    ]),
                  ),
                ]),
              ),
            ),
          );
        },
      );
}

class SeekBar extends StatefulWidget {
  const SeekBar({super.key});

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final p = lib.player;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: StreamBuilder<Duration>(
        stream: p.positionStream,
        builder: (_, sn) {
          final dur = p.duration ?? Duration(milliseconds: lib.current?.ms ?? 0);
          final total = max(dur.inMilliseconds, 1).toDouble();
          final pos = (sn.data ?? Duration.zero).inMilliseconds.toDouble();
          final v = (_drag ?? pos).clamp(0.0, total).toDouble();
          return Column(children: [
            Slider(
              value: v,
              max: total,
              onChanged: (x) => setState(() => _drag = x),
              onChangeEnd: (x) {
                p.seek(Duration(milliseconds: x.round()));
                setState(() => _drag = null);
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(fmt(Duration(milliseconds: v.round()))),
                Text(fmt(dur)),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

void sleepSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('مؤقت النوم')),
          for (final m in const [10, 15, 30, 45, 60, 90])
            ListTile(
              leading: const Icon(Icons.bedtime_outlined),
              title: Text('بعد $m دقيقة'),
              onTap: () {
                lib.setSleep(m);
                Navigator.pop(c);
              },
            ),
          if (lib.sleepEnd != null)
            ListTile(
              leading: const Icon(Icons.timer_off_outlined),
              title: const Text('إلغاء المؤقت'),
              onTap: () {
                lib.setSleep(null);
                Navigator.pop(c);
              },
            ),
        ]),
      ),
    );

class NowPlaying extends StatelessWidget {
  const NowPlaying({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final s = lib.current;
          final p = lib.player;
          final cs = Theme.of(context).colorScheme;
          return Scaffold(
            appBar: AppBar(
              title: const Text('قيد التشغيل'),
              actions: [
                IconButton(
                    icon: Icon(lib.sleepEnd != null ? Icons.bedtime : Icons.bedtime_outlined),
                    tooltip: 'مؤقت النوم',
                    onPressed: () => sleepSheet(context)),
                IconButton(
                    icon: const Icon(Icons.queue_music),
                    tooltip: 'قائمة التشغيل',
                    onPressed: () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => const QueuePage()))),
                IconButton(
                    icon: const Icon(Icons.equalizer),
                    tooltip: 'الصوت والمعادل',
                    onPressed: () =>
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const EqPage()))),
              ],
            ),
            body: s == null
                ? const Center(child: Text('لا توجد أغنية قيد التشغيل'))
                : SafeArea(
                    child: LayoutBuilder(builder: (context, c) {
                      final art = min(c.maxWidth - 64, c.maxHeight * 0.38).clamp(120.0, 420.0).toDouble();
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                        child: Column(children: [
                          const SizedBox(height: 8),
                          Art(s.path, size: art, radius: 20),
                          const SizedBox(height: 20),
                          Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(s.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                                if (s.album != unknown)
                                  Text(s.album,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: cs.onSurfaceVariant)),
                              ]),
                            ),
                            IconButton(
                              icon: Icon(lib.isFav(s) ? Icons.favorite : Icons.favorite_border,
                                  color: lib.isFav(s) ? Colors.redAccent : null),
                              onPressed: () => lib.toggleFav(s),
                            ),
                          ]),
                          const SizedBox(height: 8),
                          const SeekBar(),
                          const SizedBox(height: 4),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              StreamBuilder<bool>(
                                stream: p.shuffleModeEnabledStream,
                                initialData: p.shuffleModeEnabled,
                                builder: (_, sn) {
                                  final on = sn.data ?? false;
                                  return IconButton(
                                    icon: const Icon(Icons.shuffle),
                                    color: on ? cs.primary : cs.onSurfaceVariant,
                                    onPressed: () async {
                                      await p.setShuffleModeEnabled(!on);
                                      if (!on) await p.shuffle();
                                    },
                                  );
                                },
                              ),
                              IconButton(
                                  iconSize: 40, icon: const Icon(Icons.skip_previous), onPressed: lib.prev),
                              StreamBuilder<PlayerState>(
                                stream: p.playerStateStream,
                                builder: (_, sn) {
                                  final st = sn.data;
                                  final busy = st != null &&
                                      (st.processingState == ProcessingState.loading ||
                                          st.processingState == ProcessingState.buffering);
                                  final playing = st?.playing ?? false;
                                  return SizedBox(
                                    width: 84,
                                    height: 84,
                                    child: Stack(alignment: Alignment.center, children: [
                                      if (busy)
                                        const SizedBox(
                                            width: 84,
                                            height: 84,
                                            child: CircularProgressIndicator(strokeWidth: 3)),
                                      IconButton.filled(
                                        iconSize: 44,
                                        icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                                        onPressed: lib.toggle,
                                      ),
                                    ]),
                                  );
                                },
                              ),
                              IconButton(
                                  iconSize: 40,
                                  icon: const Icon(Icons.skip_next),
                                  onPressed: () => p.seekToNext()),
                              StreamBuilder<LoopMode>(
                                stream: p.loopModeStream,
                                initialData: p.loopMode,
                                builder: (_, sn) {
                                  final m = sn.data ?? LoopMode.off;
                                  return IconButton(
                                    icon: Icon(m == LoopMode.one ? Icons.repeat_one : Icons.repeat),
                                    color: m == LoopMode.off ? cs.onSurfaceVariant : cs.primary,
                                    onPressed: () => p.setLoopMode(
                                        LoopMode.values[(m.index + 1) % LoopMode.values.length]),
                                  );
                                },
                              ),
                            ]),
                          ),
                          const SizedBox(height: 12),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                            StreamBuilder<double>(
                              stream: p.speedStream,
                              initialData: p.speed,
                              builder: (_, sn) => PopupMenuButton<double>(
                                tooltip: 'السرعة',
                                initialValue: sn.data,
                                onSelected: p.setSpeed,
                                itemBuilder: (_) => [
                                  for (final v in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                                    PopupMenuItem(value: v, child: Text('${v}x')),
                                ],
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(children: [
                                    const Icon(Icons.speed),
                                    const SizedBox(width: 6),
                                    Text('${sn.data ?? 1.0}x'),
                                  ]),
                                ),
                              ),
                            ),
                            if (lib.sleepEnd != null)
                              Chip(
                                avatar: const Icon(Icons.bedtime, size: 18),
                                label: Text(
                                    'يتوقف ${TimeOfDay.fromDateTime(lib.sleepEnd!).format(context)}'),
                              ),
                          ]),
                        ]),
                      );
                    }),
                  ),
          );
        },
      );
}

class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('قائمة التشغيل')),
        body: ListenableBuilder(
          listenable: lib,
          builder: (context, _) {
            if (lib.queue.isEmpty) return const Center(child: Text('القائمة فارغة'));
            final cur = lib.player.currentIndex;
            return ReorderableListView.builder(
              itemCount: lib.queue.length,
              onReorder: (a, b) {
                if (b > a) b--;
                if (a != b) lib.moveInQueue(a, b);
              },
              itemBuilder: (_, i) {
                final s = lib.queue[i];
                return ListTile(
                  key: ValueKey('$i${s.path}'),
                  selected: i == cur,
                  leading: Art(s.path, size: 44),
                  title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                      icon: const Icon(Icons.close), onPressed: () => lib.removeFromQueue(i)),
                  onTap: () => lib.player.seek(Duration.zero, index: i),
                );
              },
            );
          },
        ),
      );
}

class EqPage extends StatefulWidget {
  const EqPage({super.key});

  @override
  State<EqPage> createState() => _EqPageState();
}

class _EqPageState extends State<EqPage> {
  static const presets = <String, List<double>>{
    'مسطح': [0, 0, 0, 0, 0],
    'باس': [0.9, 0.6, 0, 0, 0],
    'حاد': [0, 0, 0, 0.6, 0.9],
    'أصوات': [-0.3, 0, 0.6, 0.4, -0.2],
    'روك': [0.6, 0.3, -0.2, 0.3, 0.6],
    'بوب': [-0.2, 0.3, 0.6, 0.3, -0.2],
  };

  late final Future<AndroidEqualizerParameters> _params = lib.eq.parameters;

  String _hz(double f) =>
      f >= 1000 ? '${(f / 1000).toStringAsFixed(f >= 10000 ? 0 : 1)}k' : f.round().toString();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الصوت والمعادل')),
        body: ListenableBuilder(
          listenable: lib,
          builder: (context, _) {
            if (lib.queue.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('شغّل أغنية أولًا ثم عدّل إعدادات الصوت', textAlign: TextAlign.center),
                ),
              );
            }
            final p = lib.player;
            return ListView(padding: const EdgeInsets.all(16), children: [
              SwitchListTile(
                title: const Text('تفعيل المعادل'),
                value: lib.eqOn,
                onChanged: lib.setEqOn,
              ),
              FutureBuilder<AndroidEqualizerParameters>(
                future: _params,
                builder: (_, snap) {
                  if (snap.hasError) {
                    return const Padding(
                        padding: EdgeInsets.all(16), child: Text('المعادل غير مدعوم على هذا الجهاز'));
                  }
                  final ps = snap.data;
                  if (ps == null) {
                    return const Padding(
                        padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                  }
                  return Column(children: [
                    Wrap(spacing: 8, children: [
                      for (final e in presets.entries)
                        ActionChip(
                          label: Text(e.key),
                          onPressed: () async {
                            if (!lib.eqOn) await lib.setEqOn(true);
                            await lib.applyPreset(e.value, ps);
                          },
                        ),
                    ]),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 250,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Row(children: [
                          for (final b in ps.bands)
                            Expanded(
                              child: Column(children: [
                                Text('${lib.gainOf(b.index, ps).toStringAsFixed(0)} dB',
                                    style: const TextStyle(fontSize: 11)),
                                Expanded(
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: Slider(
                                      value: lib.gainOf(b.index, ps),
                                      min: ps.minDecibels,
                                      max: ps.maxDecibels,
                                      onChanged: lib.eqOn ? (v) => lib.setBand(b, ps, v) : null,
                                      onChangeEnd: (_) => lib.saveFx(),
                                    ),
                                  ),
                                ),
                                Text(_hz(b.centerFrequency), style: const TextStyle(fontSize: 11)),
                              ]),
                            ),
                        ]),
                      ),
                    ),
                  ]);
                },
              ),
              const Divider(height: 32),
              Text('تعزيز الصوت: +${lib.boost.toStringAsFixed(1)} dB'),
              Slider(
                value: lib.boost,
                min: 0,
                max: 10,
                divisions: 20,
                onChanged: lib.setBoost,
                onChangeEnd: (_) => lib.saveFx(),
              ),
              StreamBuilder<double>(
                stream: p.pitchStream,
                initialData: p.pitch,
                builder: (_, sn) {
                  final v = (sn.data ?? 1.0).clamp(0.5, 1.5).toDouble();
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('درجة الصوت: ${v.toStringAsFixed(2)}x')),
                      TextButton(onPressed: () => p.setPitch(1.0), child: const Text('إعادة ضبط')),
                    ]),
                    Slider(value: v, min: 0.5, max: 1.5, divisions: 20, onChanged: p.setPitch),
                  ]);
                },
              ),
              StreamBuilder<bool>(
                stream: p.skipSilenceEnabledStream,
                initialData: p.skipSilenceEnabled,
                builder: (_, sn) => SwitchListTile(
                  title: const Text('تخطي الصمت'),
                  value: sn.data ?? false,
                  onChanged: p.setSkipSilenceEnabled,
                ),
              ),
            ]);
          },
        ),
      );
}
