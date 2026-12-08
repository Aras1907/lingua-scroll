import 'package:flutter/material.dart';
import 'package:flutter/material.dart' as material show Clip;

import 'data.dart';
import 'home.dart';
import 'online.dart';
import 'widgets.dart';

/// Avatar from the creator's logo URL, falling back to the first letter (TikTok logo URLs expire).
class CreatorAvatar extends StatelessWidget {
  final Creator c;
  final double radius;
  const CreatorAvatar(this.c, {super.key, this.radius = 20});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final letter = c.name.replaceFirst('@', '');
    return CircleAvatar(
      radius: radius,
      backgroundColor: cs.primaryContainer,
      foregroundImage: c.logo == null ? null : NetworkImage(c.logo!),
      onForegroundImageError: c.logo == null ? null : (_, _) {},
      child: Text(letter.isEmpty ? '?' : letter[0].toUpperCase(), style: TextStyle(color: cs.onPrimaryContainer)),
    );
  }
}

/// Subscriptions tab: followed creators on top, their videos below. Videos in the bundled catalog come
/// first (checked European Portuguese subtitles); then their latest uploads, fetched live.
class SubscriptionsPage extends StatefulWidget {
  final Store store;
  const SubscriptionsPage({super.key, required this.store});
  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  static final Map<String, List<Video>> _latest = {}; // per creator, kept across tab switches for this session
  String? only; // selected creator id
  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh({bool force = false}) async {
    await Future.wait([
      for (final c in store.subscriptions)
        if (force || !_latest.containsKey(c.id))
          Online.latest(store, c).then((l) => _latest[c.id] = l, onError: (_) => _latest[c.id] = const <Video>[]),
    ]);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final subs = store.subscriptions;
    final ids = only == null ? {for (final c in subs) c.id} : {only!};
    final bundled = store.videos.where((v) => ids.contains(v.creatorId)).toList()..sort((a, b) => b.date.compareTo(a.date));
    final have = {for (final v in bundled) v.id};
    final live = [
      for (final id in ids)
        for (final v in _latest[id] ?? const <Video>[])
          if (!have.contains(v.id)) v,
    ];
    final loading = subs.any((c) => !_latest.containsKey(c.id));

    return RefreshIndicator(
      onRefresh: () => _refresh(force: true),
      child: CustomScrollView(key: const PageStorageKey('subs'), slivers: [
        SliverAppBar(
          floating: true,
          title: const Text('Subscriptions', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            IconButton(
              tooltip: 'Find creators',
              icon: const Icon(Icons.person_search),
              onPressed: () => openCreators(context, store).then((_) => _refresh()),
            ),
          ],
        ),
        if (subs.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.subscriptions_outlined, size: 56, color: cs.onSurfaceVariant),
                const SizedBox(height: 12),
                const Text('Follow Portuguese creators', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('Search YouTube channels, add TikTok accounts by @handle, or pick from the creators already in the app.',
                    textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  icon: const Icon(Icons.person_search),
                  label: const Text('Find creators'),
                  onPressed: () => openCreators(context, store).then((_) => _refresh()),
                ),
              ]),
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: SizedBox(
              height: 92,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
                for (final c in subs)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => only = only == c.id ? null : c.id),
                    child: Opacity(
                      opacity: only == null || only == c.id ? 1 : 0.45,
                      child: SizedBox(
                        width: 72,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Stack(clipBehavior: material.Clip.none, children: [
                            CreatorAvatar(c, radius: 26),
                            if (c.tiktok) const Positioned(right: -4, bottom: -2, child: Icon(Icons.music_note, size: 16)),
                          ]),
                          const SizedBox(height: 4),
                          Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          if (bundled.isNotEmpty) ...[
            const SliverToBoxAdapter(child: _Section('In LinguaScroll · checked Portuguese subtitles')),
            SliverList.builder(
              itemCount: bundled.length,
              itemBuilder: (_, i) => VideoRow(video: bundled[i], onTap: () => openVideo(context, store, bundled[i])),
            ),
          ],
          SliverToBoxAdapter(
            child: _Section(loading ? 'Latest uploads · loading…' : 'Latest uploads'),
          ),
          if (!loading && live.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('Nothing new found (offline, or the creator has no public videos). Pull to refresh.', style: TextStyle(color: cs.onSurfaceVariant)),
              ),
            ),
          SliverList.builder(
            itemCount: live.length,
            itemBuilder: (_, i) => VideoRow(video: live[i], onTap: () => openVideo(context, store, live[i])),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  final String t;
  const _Section(this.t);
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)));
}

/// [query]: start with this search (e.g. from a custom interest with nothing in the catalog yet).
Future<void> openCreators(BuildContext context, Store store, {String? query}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => CreatorsPage(store: store, query: query)));

/// Find and manage creators: the ones you follow, search (bundled + YouTube), and TikTok by @handle or link.
/// Also reachable from You → Creators.
class CreatorsPage extends StatefulWidget {
  final Store store;
  final String? query;
  const CreatorsPage({super.key, required this.store, this.query});
  @override
  State<CreatorsPage> createState() => _CreatorsPageState();
}

class _CreatorsPageState extends State<CreatorsPage> {
  late final _q = TextEditingController(text: widget.query);
  List<Creator>? _online;

  @override
  void initState() {
    super.initState();
    if (widget.query != null) _search();
  }

  bool _busy = false;
  String? _error;
  Store get store => widget.store;

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    List<Creator> found = [];
    try {
      final link = q.contains('/') || q.startsWith('UC') || q.toLowerCase().startsWith('tiktok:');
      if (q.startsWith('@')) {
        // a bare @handle can be either platform
        final r = await Future.wait([Online.resolve(q).catchError((_) => null), Online.tiktokCreator(q)]);
        found = r.whereType<Creator>().toList();
      } else if (link) {
        found = [?await Online.resolve(q)];
      } else {
        found = await Online.searchYouTube(q);
      }
      if (found.isEmpty) _error = 'Nothing found for "$q".';
    } catch (_) {
      _error = 'Could not search right now (offline?).';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _online = found;
      });
    }
  }

  Widget _tile(Creator c, {String? sub}) => ListTile(
        leading: CreatorAvatar(c),
        title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(sub ?? (c.tiktok ? 'TikTok' : 'YouTube')),
        trailing: SubscribeButton(store: store, creator: c),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = _q.text.trim().toLowerCase();
    final local = store.catalogCreators.where((c) => q.isEmpty || c.name.toLowerCase().contains(q.replaceFirst('@', ''))).take(q.isEmpty ? 40 : 20).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Creators')),
      body: ListenableBuilder(
        listenable: store,
        builder: (_, _) => ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: TextField(
              controller: _q,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() => _online = null),
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'Name, @handle, or YouTube / TikTok link',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), tooltip: 'Search online', onPressed: _search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text('Searching by name looks on YouTube. For TikTok, type @handle or paste the profile link.',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
          ),
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
          if (_online case final l? when l.isNotEmpty) ...[
            const _Section('Online'),
            for (final c in l) _tile(c),
          ],
          if (q.isEmpty && store.subscriptions.isNotEmpty) ...[
            const _Section('Following'),
            for (final c in store.subscriptions) _tile(c),
          ],
          if (local.isNotEmpty) ...[
            _Section(q.isEmpty ? 'Portuguese creators in LinguaScroll' : 'In LinguaScroll'),
            for (final c in local) _tile(c, sub: c.tiktok ? 'TikTok · subtitled in the app' : 'Subtitled in the app'),
          ],
        ]),
      ),
    );
  }
}

/// A creator's latest YouTube uploads (live), e.g. one found by search.
class CreatorVideosPage extends StatelessWidget {
  final Store store;
  final Creator creator;
  const CreatorVideosPage({super.key, required this.store, required this.creator});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(creator.name), actions: [SubscribeButton(store: store, creator: creator), const SizedBox(width: 8)]),
        body: FutureBuilder(
          future: Online.latest(store, creator),
          builder: (_, s) => s.hasError
              ? const Center(child: Text('Could not load videos (offline?).'))
              : s.data == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(children: [for (final v in s.data!) VideoRow(video: v, onTap: () => openVideo(context, store, v))]),
        ),
      );
}
