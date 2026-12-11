import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design_system/glass.dart';
import '../../design_system/layout.dart';
import '../../design_system/tokens.dart';
import '../official/official.dart' show OfficialAvatar, VerifiedTick;
import 'editorial_content.dart';

/// My reactions to Pingo Editorial articles, kept on this device.
class EditorialReactions {
  static const _storage = FlutterSecureStorage();
  static const _key = 'pingo.editorial.reactions';
  static final ValueNotifier<Map<String, String>> mine = ValueNotifier({});
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _storage.read(key: _key);
      if (raw != null) mine.value = Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {}
  }

  static Future<void> toggle(String article, String emoji) async {
    final next = {...mine.value};
    next[article] == emoji ? next.remove(article) : next[article] = emoji;
    mine.value = next;
    try {
      await _storage.write(key: _key, value: jsonEncode(next));
    } catch (_) {}
  }
}

String _date(DateTime d) => '${d.day} ${const ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][d.month - 1]} ${d.year}';

/// "Pingo Editorial" byline: the official mark, never a person.
class EditorialByline extends StatelessWidget {
  const EditorialByline({super.key, this.minutes, this.light = false});
  final int? minutes;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final fg = light ? Colors.white : c.textPrimary;
    final sub = light ? Colors.white70 : c.textSecondary;
    return Row(children: [
      const OfficialAvatar(size: 26),
      const SizedBox(width: 8),
      Text('Pingo Editorial', style: tt.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w800)),
      const SizedBox(width: 4),
      const VerifiedTick(size: 13),
      Flexible(
        child: Text('  ·  ${_date(editorialPublished)}${minutes == null ? '' : '  ·  $minutes min read'}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.labelMedium?.copyWith(color: sub)),
      ),
    ]);
  }
}

/// The editorial section on the Waves home: topic chips and swipeable article cards.
class EditorialSection extends StatefulWidget {
  const EditorialSection({super.key});

  @override
  State<EditorialSection> createState() => _EditorialSectionState();
}

class _EditorialSectionState extends State<EditorialSection> {
  String _topic = 'All';

  @override
  void initState() {
    super.initState();
    EditorialReactions.load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final topics = editorialTopics.where((t) => t == 'All' || editorialArticles.any((a) => a.topic == t)).toList();
    final list = editorialArticles.where((a) => _topic == 'All' || a.topic == _topic).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, 2),
        child: Row(children: [
          Text('Reads from Pingo', style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3)),
          const SizedBox(width: 6),
          const VerifiedTick(size: 16),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
        child: Text('Short, useful stories from the Pingo Editorial team', style: tt.bodySmall?.copyWith(color: c.textSecondary)),
      ),
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4), children: [
          for (final t in topics)
            Padding(
              padding: const EdgeInsets.only(right: Space.s),
              child: Semantics(
                button: true,
                selected: _topic == t,
                label: 'Topic $t',
                excludeSemantics: true,
                onTap: () => setState(() => _topic = t),
                child: FloatingGlass(
                  borderRadius: BorderRadius.circular(19),
                  fill: _topic == t ? c.accent : null,
                  shadow: _topic == t,
                  onTap: () => setState(() => _topic = t),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    child: Text(t, style: TextStyle(color: _topic == t ? c.onAccent : c.textPrimary, fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                ),
              ),
            ),
        ]),
      ),
      SizedBox(
        height: 300,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(width: Space.m),
          itemBuilder: (context, i) => _ArticleCard(article: list[i]),
        ),
      ),
    ]);
  }
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.article});
  final EditorialArticle article;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    void open() {
      HapticFeedback.selectionClick();
      openPage<void>(context, (_) => ArticleScreen(article: article));
    }

    return Semantics(
      button: true,
      label: 'Article: ${article.headline}. ${article.topic}. Pingo Editorial',
      excludeSemantics: true,
      onTap: open,
      child: SizedBox(
        width: 250,
        child: FloatingGlass(
          borderRadius: BorderRadius.circular(24),
          tier: GlassTier.pane,
          onTap: open,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              Image.asset(article.asset, height: 140, width: 250, fit: BoxFit.cover, cacheWidth: 600),
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(12)),
                  child: Text(article.topic.toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Text(article.headline, maxLines: 3, overflow: TextOverflow.ellipsis, style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.2)),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Row(children: [
                const OfficialAvatar(size: 18),
                const SizedBox(width: 6),
                Text('Pingo Editorial', style: tt.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('${article.minutes} min', style: tt.labelMedium?.copyWith(color: c.textSecondary)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The full article: photo, topic, headline, byline, intro, body, sources, reactions, share.
class ArticleScreen extends StatelessWidget {
  const ArticleScreen({super.key, required this.article});
  final EditorialArticle article;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;
    Widget paragraph(String p) {
      if (p.startsWith('## ')) {
        return Padding(
          padding: const EdgeInsets.only(top: Space.l, bottom: Space.xs),
          child: Text(p.substring(3), style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        );
      }
      if (p.startsWith('• ')) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 6, left: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 9), child: Container(width: 6, height: 6, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle))),
            const SizedBox(width: 10),
            Expanded(child: Text(p.substring(2), style: tt.bodyLarge?.copyWith(height: 1.5))),
          ]),
        );
      }
      return Padding(padding: const EdgeInsets.only(bottom: Space.m), child: Text(p, style: tt.bodyLarge?.copyWith(height: 1.55)));
    }

    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Stack(children: [
            Image.asset(article.asset, height: 300 + top, width: double.infinity, fit: BoxFit.cover),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: 0.35), Colors.transparent, Colors.black.withValues(alpha: 0.55)], stops: const [0, 0.4, 1]),
                ),
              ),
            ),
            Positioned(
              left: Space.m,
              top: top + Space.s,
              child: FloatingGlass(
                borderRadius: BorderRadius.circular(22),
                tier: GlassTier.chrome,
                blur: 10,
                onTap: () => Navigator.of(context).maybePop(),
                child: Semantics(button: true, label: 'Back', child: const SizedBox(width: 44, height: 44, child: Icon(Icons.arrow_back_rounded))),
              ),
            ),
            Positioned(
              right: Space.m,
              bottom: Space.s,
              child: Text('Photo: ${article.photographer} / Unsplash', style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ),
          ]),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.xxxl),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Text(article.topic.toUpperCase(), style: tt.labelMedium?.copyWith(color: c.accent, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
              ),
              const SizedBox(height: Space.m),
              Text(article.headline, style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.4)),
              const SizedBox(height: Space.m),
              EditorialByline(minutes: article.minutes),
              const SizedBox(height: Space.l),
              Text(article.intro, style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.45, color: c.textPrimary)),
              const SizedBox(height: Space.l),
              for (final p in article.body) paragraph(p),
              if (article.sources.isNotEmpty) ...[
                const SizedBox(height: Space.l),
                Text('Sources', style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: Space.xs),
                for (final (label, url) in article.sources)
                  InkWell(
                    onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Icon(Icons.open_in_new_rounded, size: 16, color: c.accent),
                        const SizedBox(width: 8),
                        Expanded(child: Text(label, style: tt.bodyMedium?.copyWith(color: c.accent, fontWeight: FontWeight.w600))),
                      ]),
                    ),
                  ),
              ],
              const SizedBox(height: Space.xl),
              _ReactBar(article: article),
              const SizedBox(height: Space.l),
              Text('Pingo Editorial is written by the Pingo team. It’s general information, not professional medical, financial or legal advice.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _ReactBar extends StatelessWidget {
  const _ReactBar({required this.article});
  final EditorialArticle article;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GlassMaterial(
      tier: GlassTier.pane,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
        child: ValueListenableBuilder<Map<String, String>>(
          valueListenable: EditorialReactions.mine,
          builder: (context, mine, _) => Row(children: [
            Text('Useful?', style: TextStyle(color: c.textSecondary, fontWeight: FontWeight.w700)),
            const SizedBox(width: Space.s),
            for (final e in ['🔥', '💡', '❤️', '😂'])
              Semantics(
                button: true,
                selected: mine[article.id] == e,
                label: 'React $e',
                excludeSemantics: true,
                onTap: () => EditorialReactions.toggle(article.id, e),
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    EditorialReactions.toggle(article.id, e);
                  },
                  child: AnimatedContainer(
                    duration: Motion.base,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: mine[article.id] == e ? c.accent.withValues(alpha: 0.16) : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 22)),
                  ),
                ),
              ),
            const Spacer(),
            Semantics(
              button: true,
              label: 'Share article',
              excludeSemantics: true,
              onTap: () => _share(context),
              child: IconButton(onPressed: () => _share(context), icon: Icon(Icons.ios_share_rounded, color: c.accent)),
            ),
          ]),
        ),
      ),
    );
  }

  void _share(BuildContext context) => SharePlus.instance.share(ShareParams(
        text: '${article.headline}\n\n${article.intro}\n\nRead it on Pingo 👉 https://pingo-uk23.onrender.com/download',
        subject: article.headline,
      ));
}
