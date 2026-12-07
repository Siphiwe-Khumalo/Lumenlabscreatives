import 'models.dart';

/// A Pingo Studio creation: sticker (still or animated, maybe with sound), GIF, theme or wallpaper.
class StudioItem {
  StudioItem({required this.id, required this.kind, required this.name, this.attachment, this.data = const {}, this.favourite = false, this.lastUsedAt, required this.createdAt});

  final String id, kind, name;
  final AttachmentInfo? attachment;
  final Map<String, dynamic> data;
  bool favourite;
  DateTime? lastUsedAt;
  final DateTime createdAt;

  bool get animated => data['animated'] == true;
  bool get sound => data['sound'] == true;
  bool get isVideo => attachment?.kind == 'video';
  String get label => name.isNotEmpty ? name : switch (kind) { 'gif' => 'GIF', 'theme' => 'Theme', 'wallpaper' => 'Wallpaper', _ => 'Sticker' };

  factory StudioItem.fromJson(Map<String, dynamic> j) => StudioItem(
        id: j['id'] as String,
        kind: j['kind'] as String,
        name: (j['name'] as String?) ?? '',
        attachment: j['attachment'] == null ? null : AttachmentInfo.fromJson(j['attachment'] as Map<String, dynamic>),
        data: (j['data'] as Map<String, dynamic>?) ?? const {},
        favourite: j['favourite'] == true,
        lastUsedAt: j['last_used_at'] == null ? null : DateTime.parse(j['last_used_at'] as String),
        createdAt: DateTime.parse(j['created_at'] as String),
      );
}

class StickerPack {
  StickerPack({required this.id, required this.name, this.iconItemId, required this.itemIds});

  final String id;
  String name;
  String? iconItemId;
  final List<String> itemIds;

  factory StickerPack.fromJson(Map<String, dynamic> j) => StickerPack(
        id: j['id'] as String,
        name: j['name'] as String,
        iconItemId: j['icon_item_id'] as String?,
        itemIds: [for (final i in (j['item_ids'] as List? ?? const [])) i as String],
      );
}

class StudioLibrary {
  StudioLibrary({required this.items, required this.packs, this.videoTools = false, this.gifSearch = false, this.gifProvider});

  final List<StudioItem> items;
  final List<StickerPack> packs;
  final bool videoTools, gifSearch;
  final String? gifProvider;

  StudioItem? item(String id) => items.where((i) => i.id == id).firstOrNull;
  Iterable<StudioItem> ofKind(String k) => items.where((i) => i.kind == k);
  List<StudioItem> get recent {
    final r = items.where((i) => i.lastUsedAt != null && (i.kind == 'sticker' || i.kind == 'gif')).toList()
      ..sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!));
    return r.take(24).toList();
  }

  List<StudioItem> get favourites => items.where((i) => i.favourite && (i.kind == 'sticker' || i.kind == 'gif')).toList();

  factory StudioLibrary.fromJson(Map<String, dynamic> j) => StudioLibrary(
        items: [for (final i in j['items'] as List) StudioItem.fromJson(i as Map<String, dynamic>)],
        packs: [for (final p in j['packs'] as List) StickerPack.fromJson(p as Map<String, dynamic>)],
        videoTools: j['video_tools'] == true,
        gifSearch: j['gif_search'] == true,
        gifProvider: j['gif_provider'] as String?,
      );
}

class SharePreview {
  SharePreview({required this.id, required this.kind, required this.name, required this.sharedBy, required this.items, required this.saved});

  final String id, kind, name, sharedBy;
  final List<StudioItem> items;
  bool saved;

  factory SharePreview.fromJson(Map<String, dynamic> j) => SharePreview(
        id: j['id'] as String,
        kind: j['kind'] as String,
        name: j['name'] as String,
        sharedBy: j['shared_by'] as String,
        items: [for (final i in (j['items'] as List? ?? const [])) StudioItem.fromJson(i as Map<String, dynamic>)],
        saved: j['saved'] == true,
      );
}

class ExternalGif {
  ExternalGif({required this.id, required this.title, required this.previewUrl, this.width = 0, this.height = 0});

  final String id, title, previewUrl;
  final int width, height;

  factory ExternalGif.fromJson(Map<String, dynamic> j) => ExternalGif(
      id: j['id'] as String, title: (j['title'] as String?) ?? '', previewUrl: j['preview_url'] as String, width: (j['width'] as num?)?.toInt() ?? 0, height: (j['height'] as num?)?.toInt() ?? 0);
}
