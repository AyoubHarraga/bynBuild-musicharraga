import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'core.dart';
import 'library.dart';
import 'player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.mp.music_player.audio',
    androidNotificationChannelName: 'تشغيل الموسيقى',
    androidNotificationOngoing: true,
  );
  await lib.init();
  runApp(const App());
}

ThemeData _theme(Brightness b) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF7C4DFF), brightness: b),
    );

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: lib.dark,
        builder: (_, d, __) => MaterialApp(
          scaffoldMessengerKey: messengerKey,
          debugShowCheckedModeBanner: false,
          title: 'مشغل الموسيقى',
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: d ? ThemeMode.dark : ThemeMode.light,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          home: const Home(),
        ),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final _c = TextEditingController();
  bool _search = false;
  String _q = '';

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool _match(Song s) =>
      s.title.toLowerCase().contains(_q) ||
      s.artist.toLowerCase().contains(_q) ||
      s.album.toLowerCase().contains(_q);

  Widget _songsEmpty() {
    if (_q.isNotEmpty) return const Text('لا توجد نتائج');
    if (lib.scanning) {
      return const Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('جارٍ البحث عن الأغاني…'),
      ]);
    }
    if (lib.permDenied) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lock_outline, size: 48),
          const SizedBox(height: 12),
          const Text('نحتاج إذن الوصول إلى ملفات الصوت لعرض أغانيك', textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: lib.refresh, child: const Text('منح الإذن')),
        ]),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('لم يُعثر على أغانٍ في الجهاز'),
      const SizedBox(height: 12),
      FilledButton.tonal(onPressed: lib.refresh, child: const Text('إعادة الفحص')),
    ]);
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 5,
        child: ListenableBuilder(
          listenable: lib,
          builder: (context, _) {
            final songs = _q.isEmpty ? lib.view : lib.view.where(_match).toList();
            final favs = songs.where(lib.isFav).toList();
            return Scaffold(
              appBar: AppBar(
                title: _search
                    ? TextField(
                        controller: _c,
                        autofocus: true,
                        decoration: const InputDecoration(
                            hintText: 'ابحث عن أغنية أو فنان أو ألبوم', border: InputBorder.none),
                        onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                      )
                    : const Text('مشغل الموسيقى'),
                actions: [
                  IconButton(
                    icon: Icon(_search ? Icons.close : Icons.search),
                    onPressed: () => setState(() {
                      _search = !_search;
                      _q = '';
                      _c.clear();
                    }),
                  ),
                  PopupMenuButton<SortBy>(
                    icon: const Icon(Icons.sort),
                    tooltip: 'ترتيب',
                    onSelected: lib.setSort,
                    itemBuilder: (_) => [
                      for (final e in const {
                        SortBy.title: 'الاسم',
                        SortBy.artist: 'الفنان',
                        SortBy.album: 'الألبوم',
                        SortBy.recent: 'الأحدث',
                      }.entries)
                        CheckedPopupMenuItem(
                            value: e.key, checked: lib.sort == e.key, child: Text(e.value)),
                    ],
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'theme') lib.toggleTheme();
                      if (v == 'scan') lib.refresh();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'theme',
                          child: Text(lib.dark.value ? 'الوضع الفاتح' : 'الوضع الداكن')),
                      const PopupMenuItem(value: 'scan', child: Text('إعادة فحص الأغاني')),
                    ],
                  ),
                ],
                bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
                  Tab(text: 'الأغاني'),
                  Tab(text: 'الألبومات'),
                  Tab(text: 'الفنانون'),
                  Tab(text: 'القوائم'),
                  Tab(text: 'المفضلة'),
                ]),
              ),
              body: Column(children: [
                if (lib.scanning) const LinearProgressIndicator(),
                Expanded(
                  child: TabBarView(children: [
                    SongList(songs, empty: _songsEmpty()),
                    GroupList(groups: lib.albums, get: (n) => lib.albums[n] ?? const [], round: false),
                    GroupList(groups: lib.artists, get: (n) => lib.artists[n] ?? const [], round: true),
                    const PlaylistsTab(),
                    SongList(favs, empty: Text(_q.isEmpty ? 'لا توجد أغانٍ مفضلة بعد' : 'لا توجد نتائج')),
                  ]),
                ),
              ]),
              bottomNavigationBar: const MiniPlayer(),
            );
          },
        ),
      );
}
