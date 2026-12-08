import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'glass.dart';
import 'package:material_ui/material_ui.dart';


/// A refined accent colour with light- and dark-theme tones (contrast-checked by
/// tools/check_contrast.py: on-colour text ≥ 4.5:1 on both).
@immutable
class AccentOption {
  const AccentOption(this.id, this.name, this.light, this.dark, this.onDark);

  final String id, name;
  final Color light, dark; // the accent in each theme
  final Color onDark; // text/icons on the dark-theme accent (white on the light one)

  Color tone(Brightness b) => b == Brightness.dark ? dark : light;
  Color onTone(Brightness b) => b == Brightness.dark ? onDark : Colors.white;
}

/// Tasteful defaults; users pick any of them for the app, their bubbles or a single chat.
const accentOptions = [
  AccentOption('ocean', 'Ocean', Color(0xFF2F6690), Color(0xFF9CC4E4), Color(0xFF0B1E2C)),
  AccentOption('sage', 'Sage', Color(0xFF3F6E5B), Color(0xFF9CCBB5), Color(0xFF0F2119)),
  AccentOption('terracotta', 'Terracotta', Color(0xFFA5523A), Color(0xFFF0A98F), Color(0xFF2B120A)),
  AccentOption('plum', 'Plum', Color(0xFF7A4E8C), Color(0xFFCDB0DA), Color(0xFF24132C)),
  AccentOption('slate', 'Slate', Color(0xFF44546A), Color(0xFFB4C0D0), Color(0xFF141A22)),
  AccentOption('rose', 'Rose', Color(0xFFA8476B), Color(0xFFF0A8C2), Color(0xFF2C0F1B)),
  AccentOption('teal', 'Teal', Color(0xFF0B7470), Color(0xFF5CC8BE), Color(0xFF06201E)),
  AccentOption('graphite', 'Graphite', Color(0xFF3A3A3C), Color(0xFFD1D1D6), Color(0xFF1C1C1E)),
];

AccentOption accentById(String? id) => accentOptions.firstWhere((a) => a.id == id, orElse: () => accentOptions.first);

/// Chat theme presets: my bubble colour + a matching soft chat background. Five dark bubbles
/// (white text) and five bright ones (dark text); all ≥ 4.5:1 (tools/check_contrast.py).
@immutable
class ChatThemePreset {
  const ChatThemePreset(this.id, this.name, this.bubble, this.onBubble, {required this.dark, this.canvas});

  final String id, name;
  final Color bubble, onBubble;
  final bool dark;

  /// Custom (Studio) themes choose their own chat background.
  final Color? canvas;

  /// Chat background tinted with the theme colour.
  Color background(Color canvas, Brightness b) =>
      this.canvas ?? Color.alphaBlend(bubble.withValues(alpha: b == Brightness.dark ? 0.10 : 0.08), canvas);

  /// A user-made theme: readable text colour picked from the bubble's luminance.
  factory ChatThemePreset.custom(String id, String name, Color bubble, Color canvas) {
    final dark = bubble.computeLuminance() < 0.4;
    return ChatThemePreset(id, name, bubble, dark ? Colors.white : const Color(0xFF1B1C1E), dark: dark, canvas: canvas);
  }
}

/// Studio themes known on this device (persisted with the appearance settings), id `custom:<item id>`.
final Map<String, ChatThemePreset> customChatThemes = {};

/// Studio wallpapers known on this device (`color:#…` / `custom:<attachment id>`).
final List<String> customWallpapers = [];

Color? parseHex(String? s) {
  if (s == null) return null;
  final h = s.replaceAll('#', '').trim();
  if (h.length != 6) return null;
  final v = int.tryParse(h, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

String toHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

const chatThemePresets = [
  ChatThemePreset('midnight', 'Midnight', Color(0xFF1F2A44), Colors.white, dark: true),
  ChatThemePreset('forest', 'Forest', Color(0xFF2E5A43), Colors.white, dark: true),
  ChatThemePreset('burgundy', 'Burgundy', Color(0xFF7A2E3A), Colors.white, dark: true),
  ChatThemePreset('ocean', 'Ocean', Color(0xFF1F5F8B), Colors.white, dark: true),
  ChatThemePreset('charcoal', 'Charcoal', Color(0xFF36393F), Colors.white, dark: true),
  ChatThemePreset('coral', 'Coral', Color(0xFFF7A48B), Color(0xFF1B1C1E), dark: false),
  ChatThemePreset('lavender', 'Lavender', Color(0xFFCDBEF2), Color(0xFF1B1C1E), dark: false),
  ChatThemePreset('sunshine', 'Sunshine', Color(0xFFF6D365), Color(0xFF1B1C1E), dark: false),
  ChatThemePreset('mint', 'Mint', Color(0xFFA8E0C6), Color(0xFF1B1C1E), dark: false),
  ChatThemePreset('sky', 'Sky', Color(0xFFA9D4F5), Color(0xFF1B1C1E), dark: false),
];

ChatThemePreset? chatThemeById(String? id) {
  if (id != null && customChatThemes.containsKey(id)) return customChatThemes[id];
  for (final t in chatThemePresets) {
    if (t.id == id) return t;
  }
  return null;
}

/// Chat wallpapers: drawn in neutral, low-contrast tones (never compete with bubbles).
const wallpaperOptions = ['none', 'dots', 'grid', 'lines', 'sand', 'mist', 'meadow', 'blush'];

/// Per-conversation look; null fields fall back to the global choice.
@immutable
class ChatLook {
  const ChatLook({this.accent, this.wallpaper, this.theme});

  final String? accent, wallpaper, theme;

  Map<String, dynamic> toJson() => {'accent': ?accent, 'wallpaper': ?wallpaper, 'theme': ?theme};
  factory ChatLook.fromJson(Map<String, dynamic> j) =>
      ChatLook(accent: j['accent'] as String?, wallpaper: j['wallpaper'] as String?, theme: j['theme'] as String?);
}

/// The user's appearance choices. Stored on this device (encrypted storage); cross-device sync
/// arrives with encrypted settings sync in Phase 5 (ADR-025).
class AppearanceController extends ChangeNotifier {
  AppearanceController({FlutterSecureStorage? storage}) : _store = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _store;
  static const _key = 'pingo.appearance.v1';

  ThemeMode mode = ThemeMode.system;
  String accent = accentOptions.first.id;

  /// Bubble colour for my messages: "accent" (follows the accent) or another accent id.
  String bubble = 'accent';
  String wallpaper = 'dots';

  /// Look & feel: 'smooth' (frosted glass + fluid transitions), 'standard' (solid surfaces,
  /// platform transitions) or 'reduced' (solid, minimal motion).
  String motion = 'smooth';

  /// Incoming-call ringtone: classic | rock | hiphop | ambient | silent.
  String ringtone = 'classic';

  /// Global chat theme preset (null = bubbles follow the bubble colour setting).
  String? chatTheme;
  final Map<String, ChatLook> chats = {};

  /// The theme preset for a chat: its own, else the global one.
  ChatThemePreset? themeFor(String conversationId) => chatThemeById(chats[conversationId]?.theme ?? chatTheme);

  AccentOption get accentOption => accentById(accent);
  AccentOption get bubbleOption => bubble == 'accent' ? accentOption : accentById(bubble);

  ChatLook lookFor(String conversationId) => chats[conversationId] ?? const ChatLook();
  AccentOption chatAccent(String conversationId) {
    final id = chats[conversationId]?.accent;
    return id == null ? bubbleOption : accentById(id);
  }

  String chatWallpaper(String conversationId) => chats[conversationId]?.wallpaper ?? wallpaper;

  Future<void> load() async {
    GlassSurface.reduceTransparency.value = motion != 'smooth'; // default is pearl glass
    try {
      final raw = await _store.read(key: _key);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      mode = ThemeMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => ThemeMode.system);
      accent = (j['accent'] as String?) ?? accent;
      bubble = (j['bubble'] as String?) ?? bubble;
      wallpaper = (j['wallpaper'] as String?) ?? wallpaper;
      motion = const {'smooth', 'standard', 'reduced'}.contains(j['motion']) ? j['motion'] as String : 'smooth';
      // 1.6.0 introduced pearl glass: everyone gets it once (they can switch back in Appearance).
      if (j['look_v'] != 2 && motion == 'standard') motion = 'smooth';
      ringtone = const {'classic', 'rock', 'hiphop', 'ambient', 'silent'}.contains(j['ringtone']) ? j['ringtone'] as String : 'classic';
      GlassSurface.reduceTransparency.value = motion != 'smooth';
      chatTheme = j['chat_theme'] as String?;
      customWallpapers
        ..clear()
        ..addAll([for (final w in (j['custom_wallpapers'] as List? ?? const [])) if (isCustomWallpaper(w as String)) w]);
      for (final e in ((j['custom_themes'] as Map?) ?? {}).entries) {
        final v = e.value as Map;
        final b = parseHex(v['bubble'] as String?), c = parseHex(v['canvas'] as String?);
        if (b != null && c != null) customChatThemes[e.key as String] = ChatThemePreset.custom(e.key as String, (v['name'] as String?) ?? 'Custom', b, c);
      }
      chats
        ..clear()
        ..addAll({for (final e in ((j['chats'] as Map?) ?? {}).entries) e.key as String: ChatLook.fromJson(e.value as Map<String, dynamic>)});
      notifyListeners();
    } catch (_) {/* unreadable settings: keep defaults */}
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      await _store.write(
          key: _key,
          value: jsonEncode({
            'mode': mode.name,
            'accent': accent,
            'bubble': bubble,
            'wallpaper': wallpaper,
            'motion': motion,
            'look_v': 2,
            'ringtone': ringtone,
            'chat_theme': ?chatTheme,
            'chats': {for (final e in chats.entries) e.key: e.value.toJson()},
            'custom_wallpapers': customWallpapers,
            'custom_themes': {
              for (final t in customChatThemes.values) t.id: {'name': t.name, 'bubble': toHex(t.bubble), 'canvas': toHex(t.canvas!)}
            },
          }));
    } catch (_) {}
  }

  void setMode(ThemeMode m) => (mode = m, _save());
  void setAccent(String id) => (accent = id, _save());
  void setBubble(String id) => (bubble = id, _save());
  void setWallpaper(String id) => (wallpaper = id, _save());
  void setRingtone(String id) => (ringtone = id, _save());

  void setMotion(String m) {
    motion = m;
    GlassSurface.reduceTransparency.value = m != 'smooth';
    _save();
  }
  void setChatTheme(String? id) => (chatTheme = id, _save());

  void addCustomWallpaper(String id) {
    customWallpapers
      ..remove(id)
      ..insert(0, id);
    _save();
  }

  /// Registers a Studio theme on this device (so it can be selected and survives restarts).
  void addCustomTheme(String itemId, String name, Color bubble, Color canvas) {
    customChatThemes['custom:$itemId'] = ChatThemePreset.custom('custom:$itemId', name.isEmpty ? 'Custom' : name, bubble, canvas);
    _save();
  }
  void setChatLook(String conversationId, ChatLook? look) {
    if (look == null || (look.accent == null && look.wallpaper == null && look.theme == null)) {
      chats.remove(conversationId);
    } else {
      chats[conversationId] = look;
    }
    _save();
  }

  void reset() {
    mode = ThemeMode.system;
    accent = accentOptions.first.id;
    bubble = 'accent';
    wallpaper = 'dots';
    chatTheme = null;
    chats.clear();
    _save();
  }
}

/// Bundled photo wallpapers (Unsplash License, see assets/wallpapers/LICENSE.md). Ids are `photo:<category>-<n>`.
const photoWallpaperCategories = <(String id, String label)>[
  ('nature', 'Nature'),
  ('geometric', 'Geometric'),
  ('premium', 'Premium'),
  ('wildlife', 'Wildlife'),
];

List<String> photoWallpapers([String? category]) => [
      for (final (c, _) in photoWallpaperCategories)
        if (category == null || category == c)
          for (var i = 1; i <= 5; i++) 'photo:$c-$i',
    ];

bool isPhotoWallpaper(String? id) => id != null && id.startsWith('photo:');

/// Studio wallpapers: `color:#RRGGBB` (solid) or `custom:<attachment id>` (the user's own photo).
bool isCustomWallpaper(String? id) => id != null && (id.startsWith('color:') || id.startsWith('custom:'));
String photoWallpaperAsset(String id) => 'assets/wallpapers/${id.substring(6)}.jpg';

/// A chat background: a bundled photo (with a soft scrim so bubbles stay readable) or a pattern.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.id, required this.base, this.thumbnail = false});

  final String id;
  final Color base;
  final bool thumbnail;

  /// Loads the user's own wallpaper photos (set once by the app).
  static Future<Uint8List> Function(String attachmentId)? loadCustom;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (id.startsWith('color:')) return ColoredBox(color: parseHex(id.substring(6)) ?? base);
    if (id.startsWith('custom:')) {
      final load = loadCustom;
      if (load == null) return ColoredBox(color: base);
      return FutureBuilder<Uint8List>(
        future: load(id.substring(7)),
        builder: (_, snap) => snap.hasData
            ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: thumbnail ? 200 : null)
            : ColoredBox(color: base),
      );
    }
    if (!isPhotoWallpaper(id)) {
      // Pattern wallpapers sit on Pingo's soft pastel backdrop (pearl glass look).
      if (const {'none', 'dots', 'grid', 'lines'}.contains(id) && !thumbnail) {
        return Stack(fit: StackFit.expand, children: [const AmbientBackdrop(), CustomPaint(painter: WallpaperPainter(id, dark, Colors.transparent))]);
      }
      return CustomPaint(painter: WallpaperPainter(id, dark, base));
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Stack(fit: StackFit.expand, children: [
      Image.asset(photoWallpaperAsset(id),
          fit: BoxFit.cover,
          cacheWidth: thumbnail ? (90 * dpr).round() : null,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => ColoredBox(color: base)),
      if (!thumbnail) ColoredBox(color: base.withValues(alpha: dark ? 0.45 : 0.28)),
    ]);
  }
}

/// Paints a chat wallpaper: neutral tones, low contrast, no gradients.
class WallpaperPainter extends CustomPainter {
  WallpaperPainter(this.kind, this.dark, this.base);

  final String kind;
  final bool dark;
  final Color base;

  static Color tint(String kind, bool dark, Color base) => switch (kind) {
        'sand' => dark ? const Color(0xFF1C1A17) : const Color(0xFFF4EFE6),
        'mist' => dark ? const Color(0xFF15191D) : const Color(0xFFEEF2F5),
        'meadow' => dark ? const Color(0xFF151A17) : const Color(0xFFEEF3EE),
        'blush' => dark ? const Color(0xFF1C1719) : const Color(0xFFF6EFF0),
        _ => base,
      };

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = tint(kind, dark, base));
    final ink = Paint()
      ..color = (dark ? Colors.white : Colors.black).withValues(alpha: dark ? 0.045 : 0.05)
      ..strokeWidth = 1;
    switch (kind) {
      case 'dots':
        for (double y = 12; y < size.height; y += 22) {
          for (double x = (y ~/ 22).isEven ? 12 : 23; x < size.width; x += 22) {
            canvas.drawCircle(Offset(x, y), 1.4, ink);
          }
        }
      case 'grid':
        for (double x = 0; x < size.width; x += 28) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), ink);
        }
        for (double y = 0; y < size.height; y += 28) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), ink);
        }
      case 'lines':
        for (double d = -size.height; d < size.width; d += 26) {
          canvas.drawLine(Offset(d, size.height), Offset(d + size.height, 0), ink);
        }
    }
  }

  @override
  bool shouldRepaint(WallpaperPainter old) => old.kind != kind || old.dark != dark || old.base != base;
}

/// Swatch used in pickers.
class AccentSwatch extends StatelessWidget {
  const AccentSwatch({super.key, required this.color, required this.selected, required this.onTap, required this.label, this.size = 44});

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ring = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: size,
          height: size,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: selected ? ring : Colors.transparent, width: 2)),
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: selected ? Icon(Icons.check_rounded, size: size * 0.42, color: Colors.white) : null,
          ),
        ),
      ),
    );
  }
}


/// Live preview of a chat theme: two bubbles on the themed background.
class ChatThemePreview extends StatelessWidget {
  const ChatThemePreview({super.key, required this.preset});

  final ChatThemePreset? preset;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final canvas = t.brightness == Brightness.dark ? const Color(0xFF1C2240) : const Color(0xFFF3F5FA);
    final mine = preset?.bubble ?? cs.primary;
    final onMine = preset?.onBubble ?? cs.onPrimary;
    final bg = preset?.background(canvas, t.brightness) ?? canvas;
    final inBubble = t.brightness == Brightness.dark ? const Color(0xFF2E3760) : Colors.white;
    Widget bubble(String text, bool me) => Align(
          alignment: me ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            decoration: BoxDecoration(
              color: me ? mine : inBubble,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
              Text(text, style: TextStyle(color: me ? onMine : cs.onSurface, fontSize: 14)),
              Text(me ? '09:41 ✓✓' : '09:40', style: TextStyle(color: (me ? onMine : cs.onSurface).withValues(alpha: 0.7), fontSize: 10)),
            ]),
          ),
        );
    return Semantics(
      label: 'Preview of ${preset?.name ?? 'default'} chat theme',
      child: Container(
        height: 148,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18), border: Border.all(color: cs.outlineVariant)),
        child: ExcludeSemantics(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            bubble('Are we still on for Saturday?', false),
            bubble('Yes! I’ll bring snacks 🎉', true),
          ]),
        ),
      ),
    );
  }
}

/// Ten theme swatches (dark row, bright row) with a "none" option.
class ChatThemePicker extends StatelessWidget {
  const ChatThemePicker({super.key, required this.selected, required this.onPick});

  final String? selected;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    Widget row(bool dark) => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in chatThemePresets.where((p) => p.dark == dark))
            Column(mainAxisSize: MainAxisSize.min, children: [
              AccentSwatch(color: p.bubble, size: 44, label: 'Chat theme ${p.name}', selected: selected == p.id, onTap: () => onPick(p.id)),
              Text(p.name, style: tt.bodySmall),
            ]),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ChatThemePreview(preset: chatThemeById(selected)),
      const SizedBox(height: 12),
      Text('Dark', style: tt.labelMedium),
      const SizedBox(height: 6),
      row(true),
      const SizedBox(height: 10),
      Text('Bright', style: tt.labelMedium),
      const SizedBox(height: 6),
      row(false),
      if (customChatThemes.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('My themes', style: tt.labelMedium),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in customChatThemes.values)
            Column(mainAxisSize: MainAxisSize.min, children: [
              AccentSwatch(color: p.bubble, size: 44, label: 'Chat theme ${p.name}', selected: selected == p.id, onTap: () => onPick(p.id)),
              Text(p.name, style: tt.bodySmall),
            ]),
        ]),
      ],
      TextButton(onPressed: selected == null ? null : () => onPick(null), child: const Text('No theme (use bubble colour)')),
    ]);
  }
}
