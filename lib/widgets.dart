import 'package:flutter/material.dart';

import 'data.dart';

class Pill extends StatelessWidget {
  final String label;
  final IconData? icon;
  const Pill({super.key, required this.label, this.icon});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: cs.primary), const SizedBox(width: 4)],
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// Network thumbnail with a fallback URL and a neutral placeholder; decoded at display size to save RAM.
class VideoThumb extends StatelessWidget {
  final Video video;
  final double? width;
  final bool wide; // 16:9 thumbnail without letterbox bars, for vertical crops
  const VideoThumb(this.video, {super.key, this.width, this.wide = false});

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest;
    final cacheW = ((width ?? MediaQuery.sizeOf(context).width) * MediaQuery.devicePixelRatioOf(context)).round();
    Widget img(String url, Widget Function() onError) => Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: cacheW,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : ColoredBox(color: bg),
      errorBuilder: (_, _, _) => onError(),
    );
    if (video.thumbUrl case final u?) return img(u, () => ColoredBox(color: bg));
    if (video.tiktok) {
      return Image.asset(
        'assets/thumbs/${video.id}.jpg',
        fit: BoxFit.cover,
        cacheWidth: cacheW,
        errorBuilder: (_, _, _) => ColoredBox(color: bg),
      );
    }
    if (wide && !video.short) {
      return img(
        'https://i.ytimg.com/vi/${video.id}/maxresdefault.jpg',
        () => img('https://i.ytimg.com/vi/${video.id}/mqdefault.jpg', () => ColoredBox(color: bg)),
      );
    }
    return img(video.thumb, () => video.thumb == video.thumbFallback ? ColoredBox(color: bg) : img(video.thumbFallback, () => ColoredBox(color: bg)));
  }
}

class LengthBadge extends StatelessWidget {
  final Video video;
  const LengthBadge(this.video, {super.key});
  @override
  Widget build(BuildContext context) => video.duration == 0
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.all(6),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)),
          child: Text(
            video.length,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        );
}

/// Follow / Following toggle for a video's creator.
class SubscribeButton extends StatelessWidget {
  final Store store;
  final Creator creator;
  const SubscribeButton({super.key, required this.store, required this.creator});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store, // pushed routes aren't rebuilt by the root builder
    builder: (_, _) => store.isSubscribed(creator.id)
        ? OutlinedButton(onPressed: () => store.unsubscribe(creator.id), child: const Text('Following'))
        : FilledButton(onPressed: () => store.subscribe(creator), child: const Text('Follow')),
  );
}

String views(int n) => n >= 1000000 ? '${(n / 1e6).toStringAsFixed(1)}M views' : (n >= 1000 ? '${n ~/ 1000}K views' : '$n views');

/// Large YouTube-style card for the home feed.
class VideoCard extends StatelessWidget {
  final Video video;
  final VoidCallback onTap;
  const VideoCard({super.key, required this.video, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  VideoThumb(video),
                  Align(alignment: Alignment.bottomRight, child: LengthBadge(video)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: cs.primaryContainer,
                    child: Text(video.channel[0], style: TextStyle(color: cs.onPrimaryContainer)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          video.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${video.channel} · ${views(video.views)} · ${video.level}${video.auto ? ' · Auto subs' : ''}',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact row used for "Up next", history and search results.
class VideoRow extends StatelessWidget {
  final Video video;
  final VoidCallback onTap;
  const VideoRow({super.key, required this.video, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 160,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      VideoThumb(video, width: 160),
                      Align(alignment: Alignment.bottomRight, child: LengthBadge(video)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(video.channel, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  Text('${video.short ? 'Short' : video.level} · ${video.topics.first}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
