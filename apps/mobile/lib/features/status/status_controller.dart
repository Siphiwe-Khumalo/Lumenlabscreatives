import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/realtime_client.dart';

/// Status feed: mine first, then contacts with unseen updates, seen, muted (server order).
/// Refreshes on status.* events and after every reconnect.
class StatusController extends ChangeNotifier {
  StatusController(this.api, this.realtime) {
    _subs.add(realtime.events.listen((e) {
      final t = e['type'] as String? ?? '';
      if (t.startsWith('status.')) _debouncedLoad();
    }));
    _subs.add(realtime.onConnected.listen((_) => load()));
  }

  final ApiClient api;
  final RealtimeClient realtime;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _debounce;

  List<StatusGroup> groups = [];
  bool loading = false;
  String? error;
  bool posting = false;
  double progress = 0;

  String? get me => api.session?.accountId;
  StatusGroup? get mine => groups.where((g) => g.author.id == me).firstOrNull;
  /// Other people's statuses; official Pingo updates go first.
  List<StatusGroup> get others {
    final o = groups.where((g) => g.author.id != me);
    return [...o.where((g) => g.isOfficial), ...o.where((g) => !g.isOfficial)];
  }

  void _debouncedLoad() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), load);
  }

  Future<void> load() async {
    if (api.session == null) return;
    loading = true;
    notifyListeners();
    try {
      groups = await api.statusFeed();
      error = null;
    } on ApiException catch (e) {
      error = e.message;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Posts a text status, or a photo/video status when [mediaBytes] is given.
  Future<String?> post({String? text, int? background, Uint8List? mediaBytes, String mediaKind = 'image', String quality = 'hd', DateTime? publishAt}) async {
    posting = true;
    progress = 0;
    notifyListeners();
    try {
      String? attachmentId;
      if (mediaBytes != null) {
        attachmentId = (mediaKind == 'video' || mediaBytes.length > 8 * 1024 * 1024
                ? await api.uploadResumable(mediaBytes, kind: mediaKind, purpose: 'status', quality: quality, onProgress: (v) {
                    progress = v;
                    notifyListeners();
                  })
                : await api.uploadStatusMedia(mediaBytes, kind: mediaKind, quality: quality))
            .id;
      }
      await api.postStatus(
        clientId: const Uuid().v7(),
        kind: mediaBytes == null ? 'text' : mediaKind,
        body: (text?.trim().isEmpty ?? true) ? null : text!.trim(),
        background: mediaBytes == null ? background : null,
        attachmentId: attachmentId,
        publishAt: publishAt,
      );
      await load();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'Couldn’t post your status. Check your connection and try again.';
    } finally {
      posting = false;
      notifyListeners();
    }
  }

  void markViewedLocally(StatusItem s) {
    if (s.viewed || s.authorId == me) return;
    s.viewed = true;
    for (final g in groups) {
      if (g.statuses.contains(s)) g.allViewed = g.statuses.every((x) => x.viewed);
    }
    api.viewStatus(s.id).catchError((_) {});
    notifyListeners();
  }

  Future<void> delete(StatusItem s) async {
    await api.deleteStatus(s.id);
    await load();
  }

  Future<void> setMuted(String accountId, bool muted) async {
    await api.muteStatus(accountId, muted: muted);
    await load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
