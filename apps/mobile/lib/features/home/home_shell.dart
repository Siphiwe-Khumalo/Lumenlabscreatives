import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../design_system/brand.dart';
import '../../design_system/layout.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../chat/chat_screen.dart';
import '../groups/invite_link.dart';
import 'navigation.dart';
import '../conversations/conversations_screen.dart';
import '../communities/communities_screens.dart';
import '../profile/my_profile.dart';
import '../updates/feature_gate.dart';
import '../status/status_widgets.dart';
import '../status/status_privacy.dart';

/// Home: Chats · Status · Profile behind a floating pill navigation. On wide screens the
/// active tab sits in a left pane and the open conversation fills the right.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late AppServices _s;
  bool _init = false;
  int _tab = 0;
  final _pages = PageController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _s = AppScope.of(context);
    _s.conversations.addListener(_syncSelection);
    homeTabRequest.addListener(_onTabRequest);
    // Opened from a shared group link in the browser (/?join=CODE): offer to join.
    final join = _joinParamUsed ? null : Uri.base.queryParameters['join'];
    if (join != null && join.isNotEmpty) {
      _joinParamUsed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => JoinGroupScreen(initial: join)));
      });
    }
  }

  static bool _joinParamUsed = false;

  void _onTabRequest() {
    final t = homeTabRequest.value;
    if (t == null || !mounted) return;
    homeTabRequest.value = null;
    _goTo(t);
  }

  /// Drop the selection when that conversation disappears (left, removed, declined).
  void _syncSelection() {
    final sel = _s.selectedChat.value;
    if (sel != null && !_s.conversations.loading && _s.conversations.byId(sel.id) == null) _s.selectedChat.value = null;
  }

  @override
  void dispose() {
    _s.conversations.removeListener(_syncSelection);
    _pages.dispose();
    super.dispose();
  }

  List<Widget> _tabs(bool wide) => [
        ConversationsScreen(embedded: wide),
        const _StatusPage(),
        const FeatureGate('communities', otherwise: FeatureUnavailable(name: 'Communities'), child: CommunitiesTab()),
        const MyProfileScreen(),
      ];

  /// Phones: the sections sit side by side and can be swiped between (the pill nav stays for
  /// tapping). Wide screens keep a plain stack, since the right pane is the conversation.
  Widget _tabBody(bool wide) {
    if (wide) return IndexedStack(index: _tab, children: _tabs(true));
    // Mouse and trackpad drags swipe too (touch does by default), so desktop browsers narrower
    // than the two-pane breakpoint behave like a phone.
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad, PointerDeviceKind.stylus}),
      child: PageView(
      controller: _pages,
      onPageChanged: (i) {
        if (i != _tab) HapticFeedback.selectionClick();
        setState(() => _tab = i);
      },
      children: [for (final t in _tabs(false)) _KeepAlive(child: t)],
    ));
  }

  void _goTo(int i) {
    setState(() => _tab = i);
    if (!_pages.hasClients) return;
    final reduced = AppScope.of(context).appearance.motion == 'reduced' || MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      _pages.jumpToPage(i);
    } else {
      _pages.animateToPage(i, duration: Motion.slow, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final nav = PillNav(index: _tab, onChanged: _goTo);
    if (!wide) {
      // Phone Back button: from another tab, go back to Chats; from Chats, leave the app.
      return PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _tab != 0) _goTo(0);
        },
        child: Scaffold(
          extendBody: true,
          body: _tabBody(false),
          bottomNavigationBar: nav,
        ),
      );
    }
    final c = context.colors;
    return Scaffold(
      body: Row(children: [
        SizedBox(
          width: 400,
          child: DecoratedBox(
            decoration: BoxDecoration(border: Border(right: BorderSide(color: c.glassStroke))),
            child: Stack(children: [
              Positioned.fill(child: _tabBody(true)),
              Positioned(left: 0, right: 0, bottom: 0, child: nav),
            ]),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: _s.selectedChat,
            builder: (context, conv, _) => AnimatedSwitcher(
              duration: Motion.base,
              child: conv == null
                  ? const _NoChatSelected()
                  : ChatScreen(key: ValueKey(conv.id), conversation: conv, embedded: true),
            ),
          ),
        ),
      ]),
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _StatusPage extends StatelessWidget {
  const _StatusPage();

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
            child: Row(children: [
              Expanded(child: Text('Status', style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5))),
              Semantics(
                button: true,
                label: 'Who sees my status',
                excludeSemantics: true,
                onTap: () => openPage<void>(context, (_) => const StatusPrivacyScreen()),
                child: FloatingGlass(
                  key: const Key('status.privacy'),
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => openPage<void>(context, (_) => const StatusPrivacyScreen()),
                  child: SizedBox(width: 44, height: 44, child: Icon(Icons.shield_outlined, color: context.colors.textPrimary)),
                ),
              ),
            ]),
          ),
          const Expanded(child: StatusTab()),
        ]),
      ),
    );
  }
}

/// Floating, pill-shaped bottom navigation with an animated active pill.
class PillNav extends StatelessWidget {
  const PillNav({super.key, required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const _items = [
    (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, 'Chats', 'Chats'),
    (Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, 'Status', 'Status'),
    (Icons.groups_outlined, Icons.groups_rounded, 'Communities', 'Communities'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Profile', 'My profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.m),
        child: DecoratedBox(
          decoration: const BoxDecoration(),
          // Floating chrome: the only glass here with a real blur, since the list scrolls behind it.
          child: FloatingGlass(
          borderRadius: BorderRadius.circular(34),
          tier: GlassTier.chrome,
          blur: 18,
          child: Container(
          height: 66,
          padding: const EdgeInsets.all(7),
          child: ListenableBuilder(
            listenable: Listenable.merge([s.conversations, s.status]),
            builder: (context, _) {
              final unread = s.conversations.items.fold<int>(0, (a, cv) => a + cv.unreadCount + (cv.isRequest ? 1 : 0));
              final freshStatus = s.status.others.any((g) => !g.muted && !g.allViewed);
              return Row(children: [
                for (var i = 0; i < _items.length; i++)
                  Expanded(
                    flex: i == index ? 5 : 3,
                    child: _NavItem(
                      icon: i == index ? _items[i].$2 : _items[i].$1,
                      label: _items[i].$3,
                      semantics: _items[i].$4,
                      selected: i == index,
                      badge: i == 0 && unread > 0 ? (unread > 99 ? '99+' : '$unread') : null,
                      dot: i == 1 && freshStatus,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onChanged(i);
                      },
                    ),
                  ),
              ]);
            },
          ),
          ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.semantics, required this.selected, required this.onTap, this.badge, this.dot = false});

  final IconData icon;
  final String label, semantics;
  final bool selected, dot;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.accent : c.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: badge == null ? semantics : '$semantics, $badge unread',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: Motion.slow,
          curve: Curves.easeOutCubic, // no overshoot: lerping shadows past 1.0 gives negative blur
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: selected ? c.accent.withValues(alpha: 0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: selected ? c.accent.withValues(alpha: 0.22) : Colors.transparent),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
            Badge(
              isLabelVisible: badge != null || dot,
              label: badge == null ? null : Text(badge!),
              smallSize: 8,
              backgroundColor: badge != null ? c.accent : Brand.unreadDot,
              textColor: c.onAccent,
              child: Icon(icon, color: fg, size: 22),
            ),
            AnimatedSize(
              duration: Motion.base,
              curve: Motion.curve,
              child: selected
                  ? Padding(
                      padding: const EdgeInsets.only(left: Space.s),
                      child: Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14)),
                    )
                  : const SizedBox.shrink(),
            ),
          ]),
          ),
        ),
      ),
    );
  }
}

class _NoChatSelected extends StatelessWidget {
  const _NoChatSelected();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const PingoMark(size: 76),
          const SizedBox(height: Space.xxl),
          Text('Pick up where you left off', style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
          const SizedBox(height: Space.s),
          Text('Choose a conversation on the left, or start a new one with someone’s username.',
              style: tt.bodyMedium?.copyWith(color: c.textSecondary), textAlign: TextAlign.center),
          const SizedBox(height: Space.xxl),
          const EncryptionPill(),
        ]),
      ),
    );
  }
}
