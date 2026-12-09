import 'package:flutter/material.dart';

import 'data.dart';
import 'discover.dart';
import 'home.dart';
import 'shorts.dart';
import 'subs.dart';
import 'sync.dart';
import 'vocab.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const App());
}

class App extends StatefulWidget {
  const App({super.key});
  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  final _store = Store.load().then((s) => s
  ..startAutoSync()
  ..startInterestSync());

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0B8A4A);
    final dark = ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark, surface: const Color(0xFF0F0F0F));
    final light = ColorScheme.fromSeed(seedColor: seed, surface: Colors.white);
    return MaterialApp(
      title: 'LinguaScroll',
      debugShowCheckedModeBanner: false,
      // follows the phone's light/dark setting
      themeMode: ThemeMode.system,
      theme: ThemeData(colorScheme: light, scaffoldBackgroundColor: Colors.white, appBarTheme: const AppBarTheme(backgroundColor: Colors.white)),
      darkTheme: ThemeData(colorScheme: dark, scaffoldBackgroundColor: const Color(0xFF0F0F0F), appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF0F0F0F))),
      home: FutureBuilder<Store>(
        future: _store,
        builder: (_, snap) {
          if (snap.hasError) return Scaffold(body: Center(child: Text('Could not load content: ${snap.error}')));
          if (!snap.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
          final store = snap.data!;
          return ListenableBuilder(
            listenable: store,
            builder: (_, _) => store.onboarded && store.language != null ? Shell(store: store) : Onboarding(store: store),
          );
        },
      ),
    );
  }
}

class Shell extends StatefulWidget {
  final Store store;
  const Shell({super.key, required this.store});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  String? shortId;

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    // tabs are rebuilt on switch on purpose: Shorts must release its WebView when hidden
    final body = switch (tab) {
      0 => HomePage(store: s, openShort: (v) => setState(() {
            tab = 1;
            shortId = v.key;
          })),
      1 => ShortsPage(key: ValueKey(shortId), store: s, startId: shortId),
      2 => SubscriptionsPage(store: s),
      3 => VocabPage(store: s),
      _ => ProfilePage(store: s),
    };
    return Scaffold(
      body: SafeArea(bottom: false, child: body),
      bottomNavigationBar: NavigationBar(
        height: 56,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide, // icons only: long labels made the bar shift
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          const NavigationDestination(icon: Icon(Icons.bolt_outlined), selectedIcon: Icon(Icons.bolt), label: 'Shorts'),
          const NavigationDestination(icon: Icon(Icons.subscriptions_outlined), selectedIcon: Icon(Icons.subscriptions), label: 'Subscriptions'),
          NavigationDestination(
            icon: Badge(isLabelVisible: s.due.isNotEmpty, label: Text('${s.due.length}'), child: const Icon(Icons.bookmarks_outlined)),
            selectedIcon: const Icon(Icons.bookmarks),
            label: 'Words',
          ),
          const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'You'),
        ],
      ),
    );
  }
}

class Onboarding extends StatefulWidget {
  final Store store;
  const Onboarding({super.key, required this.store});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int step = 0;
  late Set<String> picked = widget.store.interests.toSet();
  late bool rec = widget.store.recommend;

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final cs = Theme.of(context).colorScheme;
    final pages = [
      // 1. language
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Which language do you want to watch?', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('Every video is in this language only, with subtitles you can tap.', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 20),
        for (final (code, native, english, flag, ready) in languages)
          Card(
            color: s.language == code ? cs.primaryContainer : null,
            child: ListTile(
              enabled: ready,
              leading: Text(flag, style: const TextStyle(fontSize: 28)),
              title: Text(native, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(ready ? english : '$english · coming soon'),
              trailing: s.language == code ? Icon(Icons.check_circle, color: cs.primary) : null,
              onTap: () => s.language = code,
            ),
          ),
      ]),
      // 2. interests
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('What do you like watching?', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('Pick a few. You can change this later in "You".', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 20),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in s.topics)
            FilterChip(label: Text(t), selected: picked.contains(t), onSelected: (v) => setState(() => v ? picked.add(t) : picked.remove(t))),
        ]),
        const SizedBox(height: 20),
        InterestField(store: s),
      ]),
      // 3. recommendations
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Recommendations', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('With recommendations on, your feed and Shorts are ranked by your interests and what you watch. '
            'It all runs on your phone; nothing is sent anywhere.', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 20),
        SwitchListTile(value: rec, onChanged: (v) => setState(() => rec = v), title: const Text('Recommend related videos')),
      ]),
    ];
    final canNext = step != 0 || s.language != null;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Row(children: [for (var i = 0; i < 3; i++) Expanded(child: Container(height: 4, margin: const EdgeInsets.symmetric(horizontal: 2), color: i <= step ? cs.primary : cs.surfaceContainerHighest))]),
            const SizedBox(height: 32),
            Expanded(child: SingleChildScrollView(child: pages[step])),
            Row(children: [
              if (step > 0) TextButton(onPressed: () => setState(() => step--), child: const Text('Back')),
              const Spacer(),
              FilledButton(
                onPressed: !canNext
                    ? null
                    : () {
                        if (step < 2) return setState(() => step++);
                        s.interests = picked.toList();
                        s.recommend = rec;
                        s.onboarded = true;
                      },
                child: Text(step < 2 ? 'Next' : 'Start watching'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class ProfilePage extends StatelessWidget {
  final Store store;
  const ProfilePage({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hist = store.history.map(store.byId).whereType<Video>().take(30).toList();
    final lang = languages.firstWhere((l) => l.$1 == store.language);
    return ListView(key: const PageStorageKey('profile'), children: [
      ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        leading: CircleAvatar(radius: 26, child: Text(lang.$4, style: const TextStyle(fontSize: 26))),
        title: Text(lang.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        subtitle: Text('${store.history.length} watched · ${store.words.length} word${store.words.length == 1 ? '' : 's'} saved'),
        trailing: TextButton(onPressed: () => store.onboarded = false, child: const Text('Change')),
      ),
      const Divider(),
      const _Header('Interests'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in store.topics)
            FilterChip(
              label: Text(t),
              selected: store.interests.contains(t),
              onSelected: (v) => store.interests = v ? [...store.interests, t] : store.interests.where((i) => i != t).toList(),
            ),
        ]),
      ),
      ListTile(
        leading: const Icon(Icons.subscriptions_outlined),
        title: const Text('Creators you follow'),
        subtitle: Text('${store.subscriptions.length} followed · search YouTube, add TikTok by @handle'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openCreators(context, store),
      ),
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: InterestField(store: store)),
      SwitchListTile(
        title: const Text('Recommended content'),
        subtitle: const Text('Rank feed and Shorts by interests and watch history'),
        value: store.recommend,
        onChanged: (v) => store.recommend = v,
      ),
      SwitchListTile(
        title: const Text('Include auto-subtitled videos'),
        subtitle: const Text('More videos, real Shorts and TikToks, but their subtitles come from speech recognition (Whisper) and can contain mistakes'),
        value: store.showAuto,
        onChanged: (v) => store.showAuto = v,
      ),
      SwitchListTile(
        title: const Text('Highlight words as they are spoken'),
        subtitle: const Text('Word-by-word sync on subtitles'),
        value: store.karaoke,
        onChanged: (v) => store.karaoke = v,
      ),
      ListTile(
        title: const Text('Subtitle size'),
        subtitle: Slider(min: 14, max: 30, divisions: 8, value: store.subtitleSize, label: store.subtitleSize.round().toString(), onChanged: (v) => store.subtitleSize = v),
      ),
      const Divider(),
      Row(children: [
        const Expanded(child: _Header('History')),
        if (hist.isNotEmpty) TextButton(onPressed: store.clearHistory, child: const Text('Clear')),
        const SizedBox(width: 8),
      ]),
      if (hist.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('Nothing watched yet', style: TextStyle(color: cs.onSurfaceVariant))),
      for (final v in hist) VideoRow(video: v, onTap: () => openVideo(context, store, v)),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.info_outline),
        title: const Text('About & sources'),
        onTap: () => showAboutDialog(
          context: context,
          applicationName: 'LinguaScroll',
          applicationVersion: '1.9.1',
          children: const [
            Text('Videos are streamed from YouTube with the official embedded player and belong to their creators. '
                'Most videos have human-made European Portuguese subtitles; videos marked "Auto subtitles" use YouTube speech recognition and can contain mistakes.\n\n'
                'Definitions: Wiktionary (CC BY-SA 4.0) via kaikki.org.'),
          ],
        ),
      ),
      const SizedBox(height: 24),
    ]);
  }
}

/// The user's own interests: type any genre or keyword ("memes", "anime", "Benfica", "true crime") and add it.
/// Each one ranks matching videos up and gets its own chip on Home.
class InterestField extends StatefulWidget {
  final Store store;
  const InterestField({super.key, required this.store});
  @override
  State<InterestField> createState() => _InterestFieldState();
}

class _InterestFieldState extends State<InterestField> {
  final _c = TextEditingController();

  void _add() {
    final s = widget.store;
    final have = s.customInterests.map((x) => x.toLowerCase()).toSet();
    final add = [for (final t in _c.text.split(',')) if (t.trim().isNotEmpty && have.add(t.trim().toLowerCase())) t.trim()];
    if (add.isNotEmpty) s.customInterests = [...s.customInterests, ...add];
    _c.clear();
    setState(() {});
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: _c,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _add(),
        decoration: InputDecoration(
          labelText: 'Add your own interests',
          hintText: 'anything: memes, anime, Benfica, true crime…',
          prefixIcon: const Icon(Icons.edit_note),
          suffixIcon: IconButton(tooltip: 'Add', icon: const Icon(Icons.add), onPressed: _add),
          border: const OutlineInputBorder(),
        ),
      ),
      if (s.customInterests.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in s.customInterests)
            InputChip(
              label: Text(t),
              onDeleted: () {
                s.customInterests = s.customInterests.where((x) => x != t).toList();
                setState(() {});
              },
            ),
        ]),
      ],
    ]);
  }
}

class _Header extends StatelessWidget {
  final String t;
  const _Header(this.t);
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)));
}
