import 'package:flutter/material.dart';

import 'data.dart';
import 'live.dart';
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
          final words = interestWords(t);
          return diversify(long.where((v) => words.hasMatch(fold('${v.title} ${v.channel} ${v.topics.join(' ')}'))).toList());
        }(),
      final t => diversify(long.where((v) => v.topics.contains(t)).toList()),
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
      if (items.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(store.customInterests.contains(active) ? 'Nothing about "$active" in the app yet' : 'Nothing here yet'),
              if (store.customInterests.contains(active))
                TextButton.icon(
                  onPressed: () => openCreators(context, store, query: '$active tuga').then((_) => setState(() {})),
                  icon: const Icon(Icons.person_search),
                  label: const Text('Find Portuguese creators for it'),
                ),
            ]),
          ),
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
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final q = query.toLowerCase().trim();
    final r = q.isEmpty
        ? <Video>[]
        : store.videos.where((v) => v.title.toLowerCase().contains(q) || v.channel.toLowerCase().contains(q) || v.topics.any((t) => t.toLowerCase().contains(q))).toList();
    if (q.isNotEmpty && r.isEmpty) return const Center(child: Text('No videos found'));
    return ListView.builder(itemCount: r.length, itemBuilder: (_, i) => VideoRow(video: r[i], onTap: () => openVideo(context, store, r[i])));
  }
}
