import 'package:material_ui/material_ui.dart';

import 'core/api_client.dart';
import 'core/attachment_cache.dart';
import 'core/auth_controller.dart';
import 'design_system/appearance.dart';
import 'core/models.dart';
import 'core/presence_controller.dart';
import 'core/realtime_client.dart';
import 'design_system/theme.dart';
import 'design_system/widgets.dart';
import 'features/calls/call_controller.dart';
import 'features/calls/call_screen.dart';
import 'features/auth/welcome_screen.dart';
import 'features/conversations/conversations_controller.dart';
import 'features/home/home_shell.dart';
import 'features/status/status_controller.dart';

/// Dependencies shared by the widget tree (simple constructor injection; no DI framework).
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.services;

  @override
  bool updateShouldNotify(AppScope old) => old.services != services;
}

class AppServices {
  AppServices({required this.api, RealtimeClient? realtime}) : realtime = realtime ?? RealtimeClient(api) {
    auth = AuthController(api);
    conversations = ConversationsController(api, this.realtime);
    status = StatusController(api, this.realtime);
    presence = PresenceController(api, this.realtime);
    calls = CallController(
      signalling: ApiCallSignalling(api),
      events: this.realtime.events,
      myAccount: () => api.session?.accountId ?? '',
      myDevice: () => api.session?.deviceId ?? '',
    )..peerNameFor = (conv, account) {
        for (final c in conversations.items) {
          if (c.id == conv) return c.member(account)?.displayName;
        }
        return null;
      };
    var contacts = 0;
    conversations.addListener(() {
      final n = conversations.items.where((c) => !c.isGroup && c.members.every((m) => m.state == 'active')).length;
      if (n != contacts) {
        contacts = n;
        presence.refreshSoon();
      }
    });
  }

  final ApiClient api;
  final RealtimeClient realtime;
  late final AuthController auth;
  late final ConversationsController conversations;
  late final StatusController status;
  late final PresenceController presence;
  late final CallController calls;
  late final cache = AttachmentCache(api);
  /// Theme mode, accent, bubble colour, wallpaper and per-chat looks (user's choice).
  final appearance = AppearanceController();

  /// The conversation shown in the right pane on wide screens.
  final selectedChat = ValueNotifier<Conversation?>(null);
}

class PingoApp extends StatefulWidget {
  const PingoApp({super.key, required this.services});

  final AppServices services;

  @override
  State<PingoApp> createState() => _PingoAppState();
}

class _PingoAppState extends State<PingoApp> with WidgetsBindingObserver {
  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    s.auth.addListener(_onAuth);
    Avatar.loadPhoto = (id) => s.cache.get(id, preview: true);
    ChatWallpaper.loadCustom = (id) => s.cache.get(id);
    s.appearance.load();
    s.auth.init();
  }

  void _onAuth() {
    if (s.auth.status == AuthStatus.signedIn) {
      s.realtime.start();
      s.conversations.load();
      s.status.load();
    } else if (s.auth.status == AuthStatus.signedOut) {
      s.realtime.stop();
      s.conversations.items = [];
      s.selectedChat.value = null;
      s.status.groups = [];
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      s.realtime.nudge();
      s.calls.nudge();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.auth.removeListener(_onAuth);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: s,
      child: ListenableBuilder(
        listenable: s.appearance,
        builder: (context, _) => MaterialApp(
          title: 'Pingo',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light, accent: s.appearance.accentOption, bubble: s.appearance.bubbleOption),
          darkTheme: buildTheme(Brightness.dark, accent: s.appearance.accentOption, bubble: s.appearance.bubbleOption),
          themeMode: s.appearance.mode,
          builder: (context, child) => Stack(children: [?child, Positioned.fill(child: CallOverlay(ctrl: s.calls))]),
          home: ListenableBuilder(
            listenable: s.auth,
            builder: (context, _) => switch (s.auth.status) {
              AuthStatus.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
              AuthStatus.signedOut => const WelcomeScreen(),
              AuthStatus.signedIn => const HomeShell(),
            },
          ),
        ),
      ),
    );
  }
}
