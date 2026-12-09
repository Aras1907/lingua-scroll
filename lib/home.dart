import 'dart:async';

import 'package:flutter/material.dart';

import 'data.dart';
import 'discover.dart';
import 'live.dart';
import 'online.dart';
import 'shorts.dart';
import 'subs.dart';
import 'watch.dart';
import 'widgets.dart';

Future<void> openVideo(BuildContext context, Store store, Video v, {int startMs = 0}) => v.tiktok
    ? openTikTok(context, store, v)
    : Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(store: store, video: v, startMs: startMs)));

class HomePage extends StatefulWidget {
  final Store store;
  final void Function(Clip clip) openShort;
  const HomePage({super.key, required this.store, required this.openShort});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static String? _chip; // survives tab switches
  List<Clip>? _shelf;
  Store get store => widget.store;

  List<Video> get feed {
    final chip = _chip ?? (store.recommend ? 'For you' : 'All');
    final long = store.videos.where((v) => !v.short);
    return switch (chip) {
      'For you' => store.recommended(),
      'All' => diversify(long.toList()),
      'Easy' => diversify(long.where((v) => v.level == 'Easy').toList()),
      'Watched' => store.history.map(store.byId).whereType<Video>().where((v) => !v.short).toList(),
      final t when store.customInterests.contains(t) && !store.topics.contains(t) => () {
          final words = interestWords(t, store.dict);
          return diversify([...long.where((v) => words.hasMatch(fold('${v.title} ${v.channel} ${v.topics.join(' ')}'))), if (store.showAuto) ...?store.interestVideos[t]]);
        }(),
      final t => diversify([...long.where((v) => v.topics.contains(t)), if (store.showAuto) ...?store.interestVideos[t]]),
    };
  }

  @override
  Widget build(BuildContext context) {
    final chips = {
      if (store.recommend) 'For you', 'All', 'Easy',
      ...store.customInterests, // the user's own interests, any keyword
      ...store.topics.where((t) => store.interests.contains(t)), ...store.topics.where((t) => !store.interests.contains(t)),
    }.toList();
    final active = _chip ?? chips.first;
    final items = feed;
    final shorts = _shelf ??= store.shortsFeed().take(12).toList();
    final cs = Theme.of(context).colorScheme;

    return CustomScrollView(key: const PageStorageKey('home'), slivers: [
      SliverAppBar(
        floating: true,
        snap: true,
        titleSpacing: 12,
        title: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(6)),
            child: Icon(Icons.play_arrow_rounded, color: cs.onPrimary, size: 22),
          ),
          const SizedBox(width: 6),
          const Text('LinguaScroll', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.5)),
          const SizedBox(width: 6),
          const Text('🇵🇹', style: TextStyle(fontSize: 16)),
        ]),
        actions: [
          IconButton(tooltip: 'Live TV', icon: const Icon(Icons.live_tv), onPressed: () => openLive(context, store)),
          IconButton(
            tooltip: 'Search',
            icon: const Icon(Icons.search),
            onPressed: () => showSearch(context: context, delegate: _Search(store)),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              itemCount: chips.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ChoiceChip(
                label: Text(chips[i]),
                selected: chips[i] == active,
                showCheckmark: false,
                onSelected: (_) => setState(() => _chip = chips[i]),
              ),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: ValueListenableBuilder<double?>(
          valueListenable: interestSync,
          builder: (_, p, _) => p == null
              ? const SizedBox.shrink()
              : Column(children: [
                  LinearProgressIndicator(value: p),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                    child: Text('Finding European Portuguese videos for your interests… ${(p * 100).round()}%',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ),
                ]),
        ),
      ),
      if (store.customInterests.contains(active) && !store.topics.contains(active)) ...[
        // the user's own interest: what the app has, then the same search as Home's, for it and similar ideas
        SliverList.builder(itemCount: items.length, itemBuilder: (_, i) => VideoCard(video: items[i], onTap: () => openVideo(context, store, items[i]).then((_) => setState(() {})))),
        // not synced yet (just added, or offline): search live
        if (store.interestVideos[active]?.isNotEmpty != true)
          SliverToBoxAdapter(
            child: _Results(store, active, const [], related: relatedTerms(active, store.dict).take(3).toList(), embedded: true, key: ValueKey(active)),
          ),
      ] else if (items.isEmpty)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: Text('Nothing here yet')),
        )
      else
        SliverList.builder(
          itemCount: items.length + (shorts.isEmpty ? 0 : 1),
          itemBuilder: (_, i) {
            const shelfAt = 2;
            if (shorts.isNotEmpty && i == shelfAt) return _ShortsShelf(shorts: shorts, onTap: widget.openShort);
            final v = items[shorts.isNotEmpty && i > shelfAt ? i - 1 : i];
            return VideoCard(video: v, onTap: () => openVideo(context, store, v).then((_) => setState(() {})));
          },
        ),
    ]);
  }
}

class _ShortsShelf extends StatelessWidget {
  final List<Clip> shorts;
  final void Function(Clip) onTap;
  const _ShortsShelf({required this.shorts, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Row(children: [
              Icon(Icons.bolt, color: Colors.redAccent),
              SizedBox(width: 6),
              Text('Shorts', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ]),
          ),
          SizedBox(
            height: 260,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: shorts.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => onTap(shorts[i]),
                child: SizedBox(
                  width: 146,
                  // clips come from 16:9 videos; the thumbnail is cropped to a vertical card
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(fit: StackFit.expand, children: [
                      VideoThumb(shorts[i].video, width: 146, wide: true),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]),
                        ),
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Text(shorts[i].hook,
                            maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
      );
}

class _Search extends SearchDelegate<void> {
  final Store store;
  _Search(this.store) : super(searchFieldLabel: 'Search videos and topics');

  @override
  List<Widget> buildActions(BuildContext context) => [if (query.isNotEmpty) IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear))];

  @override
  Widget buildLeading(BuildContext context) => BackButton(onPressed: () => close(context, null));

  @override
  Widget buildResults(BuildContext context) {
    final pt = store.dict.toPortuguese(query);
    return _Results(store, pt ?? query.trim(), _local(query), typed: pt == null ? null : query.trim());
  }

  /// Matches the words as typed and, for an English search, their Portuguese translation.
  List<Video> _local(String query) {
    final q = query.toLowerCase().trim();
    if (q.isEmpty) return <Video>[];
    final pt = [for (final w in (store.dict.toPortuguese(q) ?? '').split(' ')) if (w.length >= 3) fold(w)];
    bool hit(String s) => s.toLowerCase().contains(q) || (pt.isNotEmpty && pt.every(fold(s).contains));
    return store.videos.where((v) => hit(v.title) || hit(v.channel) || v.topics.any(hit)).toList();
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    final r = _local(query), pt = store.dict.toPortuguese(query);
    return ListView(children: [
      if (query.trim().isNotEmpty)
        ListTile(
          leading: const Icon(Icons.travel_explore),
          title: Text('Search all of YouTube for "${pt ?? query.trim()}"'),
          subtitle: Text(pt == null ? 'European Portuguese speakers only' : 'Portuguese for "${query.trim()}" · European Portuguese speakers only'),
          onTap: () => showResults(context),
        ),
      for (final v in r) VideoRow(video: v, onTap: () => openVideo(context, store, v)),
    ]);
  }
}

/// App videos first, then live YouTube results that pass the European Portuguese check ([PtSearch]).
class _Results extends StatefulWidget {
  final Store store;
  final String query;
  final List<Video> local;
  final List<String> related; // similar ideas searched too (interest chips)
  final bool embedded; // inside Home's own scroll view
  final String? typed; // the English words [query] translates
  const _Results(this.store, this.query, this.local, {this.related = const [], this.embedded = false, this.typed, super.key});

  @override
  State<_Results> createState() => _ResultsState();
}

class _ResultsState extends State<_Results> {
  static final _cache = <String, List<Object>>{}; // finished searches, this session
  final _found = <Object>[];
  var _done = 0, _total = -1;
  StreamSubscription<Object>? _sub;

  @override
  void initState() {
    super.initState();
    if (widget.query.isEmpty) return;
    if (_cache[widget.query] case final c?) {
      _found.addAll(c);
      _done = _total = 0;
      return;
    }
    _sub = PtSearch.run(widget.store, widget.query, related: widget.related, progress: (d, t) {
      if (d == t && _found.isNotEmpty) _cache[widget.query] = _found;
      if (mounted) {
        setState(() {
          _done = d;
          _total = t;
        });
      }
    }).listen((o) {
      if (mounted) setState(() => _found.add(o));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store, cs = Theme.of(context).colorScheme;
    final checking = _total < 0 || _done < _total;
    final creators = _found.whereType<Creator>().toList(), videos = _found.whereType<Video>().toList();
    final embedded = widget.embedded;
    Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)));
    return ListView(shrinkWrap: embedded, physics: embedded ? const NeverScrollableScrollPhysics() : null, padding: embedded ? EdgeInsets.zero : null, children: [
      if (widget.typed != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text('Searching in Portuguese: "${widget.query}" (${widget.typed})', style: TextStyle(color: cs.onSurfaceVariant)),
        ),
      if (widget.local.isNotEmpty) ...[
        head('In LinguaScroll (subtitled)'),
        for (final v in widget.local) VideoRow(video: v, onTap: () => openVideo(context, store, v)),
      ],
      if (creators.isNotEmpty) ...[
        head('European Portuguese creators'),
        for (final c in creators)
          ListTile(
            leading: CreatorAvatar(c),
            title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: const Text('YouTube · tap for videos'),
            trailing: SubscribeButton(store: store, creator: c),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CreatorVideosPage(store: store, creator: c))),
          ),
      ],
      head('On YouTube · European Portuguese only'),
      for (final v in videos) VideoRow(video: v, onTap: () => openVideo(context, store, v)),
      if (checking)
        ListTile(
          leading: const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
          title: Text(_total < 0 ? 'Searching YouTube…' : 'Checking who speaks European Portuguese… $_done/$_total'),
        )
      else if (_found.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(_total == 0 ? 'Could not search right now (offline?).' : 'No European Portuguese speakers found for "${widget.query}". Try other words, or add "tuga".',
              style: TextStyle(color: cs.onSurfaceVariant)),
        ),
    ]);
  }
}
