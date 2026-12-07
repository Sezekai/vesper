import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Title;

import '../core/covers.dart';
import '../core/model.dart';
import 'widgets.dart';

IconData mediaIcon(String media) => switch (media) {
      'movie' => Icons.movie_outlined,
      'tv' => Icons.tv_outlined,
      'anime' => Icons.animation,
      'manga' => Icons.menu_book_outlined,
      'lightnovel' => Icons.auto_stories_outlined,
      'webnovel' => Icons.language,
      'book' => Icons.book_outlined,
      'comic' => Icons.collections_bookmark_outlined,
      'game' => Icons.sports_esports_outlined,
      _ => Icons.local_movies_outlined,
    };

/// A cover from the cache (downloading it the first time), or a placeholder
/// with the type's icon and the title.
class CoverImage extends StatefulWidget {
  const CoverImage(this.ref, {super.key, this.name = '', this.media = '', this.radius, this.fit = BoxFit.cover, this.small = false});
  final String ref;
  final String name;
  final String media;
  final double? radius;
  final BoxFit fit;

  /// A tiny cover (lists, relations): the placeholder skips the title.
  final bool small;

  @override
  State<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<CoverImage> {
  File? _file;
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CoverImage old) {
    super.didUpdateWidget(old);
    if (old.ref != widget.ref) {
      _file = null;
      _tried = false;
      _load();
    }
  }

  void _load() {
    final ref = widget.ref;
    if (ref.isEmpty) {
      _tried = true;
      return;
    }
    final path = Covers.I.cachedPath(ref);
    if (path != null && File(path).existsSync()) {
      _file = File(path);
      _tried = true;
      return;
    }
    Covers.I.get(ref).then((f) {
      if (!mounted || widget.ref != ref) return;
      setState(() {
        _file = f;
        _tried = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(widget.radius ?? (lk.rControl - 1).clamp(0, 20).toDouble());
    return LayoutBuilder(builder: (context, box) {
      final dpr = MediaQuery.of(context).devicePixelRatio;
      Widget child;
      if (_file != null) {
        child = Image.file(
          _file!,
          fit: widget.fit,
          width: box.maxWidth,
          height: box.maxHeight,
          cacheWidth: box.maxWidth.isFinite ? (box.maxWidth * dpr).round().clamp(32, 1600) : null,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _placeholder(),
        );
      } else {
        child = _placeholder(loading: !_tried);
      }
      return ClipRRect(borderRadius: r, child: SizedBox(width: box.maxWidth, height: box.maxHeight, child: child));
    });
  }

  Widget _placeholder({bool loading = false}) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [lk.tint(tk.raised, 0.10), tk.raised2],
        ),
      ),
      padding: const EdgeInsets.all(8),
      child: widget.small
          ? Center(child: Icon(mediaIcon(widget.media), size: 18 * sc, color: tk.faint))
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(mediaIcon(widget.media), size: 28 * sc, color: loading ? tk.line2 : tk.faint),
                if (widget.name.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(widget.name, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: ts(size: 12, c: tk.sec, w: FontWeight.w600)),
                ],
              ],
            ),
    );
  }
}

/// A title's cover with the usual badges (type, progress, rating) and a
/// progress line along the bottom.
class TitleCover extends StatelessWidget {
  const TitleCover(this.t, {super.key, this.badges = true, this.progressLine = true, this.rank});
  final Title t;
  final bool badges;
  final bool progressLine;

  /// A ranked list's number.
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final f = t.fraction;
    Widget badge(String text, {Color? bg, Color? fg, IconData? icon}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: bg ?? const Color(0xCC0B0C0F), borderRadius: BorderRadius.circular(5)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 11 * sc, color: fg ?? Colors.white), const SizedBox(width: 3)],
            Text(text, style: ts(size: 11, w: FontWeight.w700, c: fg ?? Colors.white, tab: true)),
          ]),
        );
    final prog = t.progressText();
    return Stack(fit: StackFit.expand, children: [
      CoverImage(t.coverUrl, name: t.name, media: t.media),
      if (badges) ...[
        Positioned(
          left: 5,
          top: 5,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (rank != null) ...[badge('#$rank', bg: lk.acc, fg: lk.onAcc), const SizedBox(width: 3)],
            badge('', icon: mediaIcon(t.media)),
          ]),
        ),
        Positioned(
          right: 5,
          top: 5,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (t.rating != null) badge('${t.rating}', icon: Icons.star_rounded, fg: const Color(0xFFFFD166)),
            if (t.favourite) ...[const SizedBox(height: 3), badge('', icon: Icons.favorite, fg: const Color(0xFFFF6B8B))],
            if (t.timesDone > 1) ...[const SizedBox(height: 3), badge('×${t.timesDone}', icon: Icons.replay)],
          ]),
        ),
        if (prog.isNotEmpty && (t.status == S.progress || t.status == S.hold || t.status == S.dropped) && !t.mt.isMovie)
          Positioned(left: 5, bottom: progressLine ? 9 : 5, child: badge(prog)),
      ],
      if (progressLine && f != null && f > 0 && t.status != S.completed)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            height: 4,
            color: const Color(0x99000000),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: f, child: Container(decoration: BoxDecoration(gradient: lk.grad))),
          ),
        ),
    ]);
  }
}
