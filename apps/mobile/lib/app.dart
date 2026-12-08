import 'features/lock/app_lock.dart';
import 'package:material_ui/material_ui.dart';

import 'core/api_client.dart';
import 'core/attachment_cache.dart';
import 'core/auth_controller.dart';
import 'design_system/appearance.dart';
import 'design_system/brand.dart';
import 'core/models.dart';
import 'core/outbox.dart';
import 'core/push.dart';
import 'core/presence_controller.dart';
import 'core/realtime_client.dart';
import 'design_system/theme.dart';
import 'design_system/widgets.dart';
import 'features/calls/call_controller.dart';
import 'features/calls/call_screen.dart';
import 'features/calls/ringer.dart';
import 'features/updates/app_config.dart';
import 'features/updates/update_ui.dart';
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
    auth.beforeLogout = () async {
      await lock.clear();
      await push.stop();
    };
    conversations = ConversationsController(api, this.realtime);
    this.realtime.onConnected.listen((_) => outbox.flush().then((_) => conversations.load()));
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
      }
      ..titleFor = (conv) {
        for (final c in conversations.items) {
          if (c.id == conv) return c.displayTitle(api.session?.accountId ?? '');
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
  late final config = AppConfigController(api);
  final lock = AppLockController();
  late final ringer = Ringer(calls: calls, ringtone: () => appearance.ringtone);
  late final push = PushService(api)
    ..onOpened = (kind) {
      if (kind == 'call') calls.resumeRinging(api.activeCall);
    };

  /// Texts written offline; flushed at start-up and whenever the connection returns.
  late final outbox = Outbox(api);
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
    s.config.init();
    s.ringer; // start listening for calls
  }

  void _onAuth() {
    if (s.auth.status == AuthStatus.signedIn) {
      s.realtime.start();
      s.config.loadFlags();
      s.outbox.flush();
      s.push.start();
      s.calls.resumeRinging(s.api.activeCall); // a call may be ringing from before the app opened
      s.conversations.load();
      s.status.load();
    } else if (s.auth.status == AuthStatus.signedOut) {
      s.realtime.stop();
      s.outbox.reset();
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
      s.config.refresh();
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
          theme: withMotion(buildTheme(Brightness.light, accent: s.appearance.accentOption, bubble: s.appearance.bubbleOption), s.appearance.motion),
          darkTheme: withMotion(buildTheme(Brightness.dark, accent: s.appearance.accentOption, bubble: s.appearance.bubbleOption), s.appearance.motion),
          themeMode: s.appearance.mode,
          builder: (context, child) => Stack(children: [
            // Pingo's own background behind every screen (scaffolds are see-through so glass and
            // wallpapers work). Without it, Android shows the system window colour (black when the
            // phone is in dark mode), making light mode unreadable.
            const Positioned.fill(child: AmbientBackground()),
            if (child != null)
              s.appearance.motion == 'reduced' ? MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child) : child,
            Positioned.fill(child: UpdateGate(config: s.config)),
            Positioned.fill(child: CallOverlay(ctrl: s.calls)),
            const Positioned.fill(child: AppLockGate()),
          ]),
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

/// Page transitions per the user's Look & feel choice.
ThemeData withMotion(ThemeData t, String motion) => t.copyWith(
      pageTransitionsTheme: switch (motion) {
        'smooth' => const PageTransitionsTheme(builders: {
            TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
            TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
            TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
            TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
            TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
            TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
          }),
        'reduced' => const PageTransitionsTheme(builders: {
            TargetPlatform.android: _NoTransition(),
            TargetPlatform.iOS: _NoTransition(),
            TargetPlatform.linux: _NoTransition(),
            TargetPlatform.macOS: _NoTransition(),
            TargetPlatform.windows: _NoTransition(),
            TargetPlatform.fuchsia: _NoTransition(),
          }),
        _ => const PageTransitionsTheme(),
      },
    );

class _NoTransition extends PageTransitionsBuilder {
  const _NoTransition();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> a, Animation<double> b, Widget child) => child;
}
