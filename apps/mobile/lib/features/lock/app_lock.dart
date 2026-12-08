import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/auth_controller.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';

/// Optional app lock: a 4- or 6-digit PIN asked when Pingo opens and when you return to it
/// after [relockAfter] in the background.
///
/// What it is: a lock on THIS phone that keeps someone who picks it up from reading your chats.
/// What it is not: encryption of your data, or part of your account sign-in (that is your
/// password and, if you turn it on, your authenticator code). The PIN is only ever stored as a
/// salted PBKDF2-HMAC-SHA256 hash in the device's secure storage and is never sent to the server.
/// A 4-digit PIN has only 10,000 combinations, so it is a convenience lock, not a vault.
class AppLockController extends ChangeNotifier {
  AppLockController([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;
  static const _key = 'pingo.applock.v1';
  static const _iterations = 60000;
  static const relockAfter = Duration(seconds: 30);
  static const maxAttempts = 5;

  bool loaded = false;
  bool locked = false;
  int get length => _length;
  bool get enabled => _hash != null;
  DateTime? lockedOutUntil;

  int _length = 4;
  String? _salt, _hash;
  int _failures = 0;
  DateTime? _leftAt;

  Future<void> load() async {
    try {
      final raw = await _s.read(key: _key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        _salt = j['salt'] as String;
        _hash = j['hash'] as String;
        _length = (j['len'] as int?) ?? 4;
        _failures = (j['fails'] as int?) ?? 0;
        final until = j['until'] as int?;
        lockedOutUntil = until == null ? null : DateTime.fromMillisecondsSinceEpoch(until);
        locked = true; // a cold start always asks
      }
    } catch (_) {
      // Unreadable storage: treat as no lock rather than trapping the user out.
    }
    loaded = true;
    notifyListeners();
  }

  static String hashPin(String pin, List<int> salt) {
    // PBKDF2-HMAC-SHA256 (RFC 8018), single 32-byte block.
    final hmac = Hmac(sha256, utf8.encode(pin));
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < _iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var k = 0; k < t.length; k++) {
        t[k] ^= u[k];
      }
    }
    return base64Url.encode(t);
  }

  Future<void> _save() => _s.write(key: _key, value: jsonEncode({'salt': _salt, 'hash': _hash, 'len': _length, 'fails': _failures, 'until': lockedOutUntil?.millisecondsSinceEpoch}));

  Future<void> setPin(String pin) async {
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    _salt = base64Url.encode(salt);
    _length = pin.length;
    _hash = hashPin(pin, salt);
    _failures = 0;
    lockedOutUntil = null;
    locked = false;
    await _save();
    notifyListeners();
  }

  /// Returns true when [pin] is right. Wrong guesses back off: 5 misses, then 30 s, doubling.
  Future<bool> verify(String pin) async {
    if (!enabled) return true;
    final now = DateTime.now();
    if (lockedOutUntil != null && now.isBefore(lockedOutUntil!)) return false;
    final ok = hashPin(pin, base64Url.decode(_salt!)) == _hash;
    if (ok) {
      _failures = 0;
      lockedOutUntil = null;
      locked = false;
    } else {
      _failures++;
      if (_failures >= maxAttempts) {
        final secs = 30 * pow(2, min(_failures - maxAttempts, 6)).toInt();
        lockedOutUntil = now.add(Duration(seconds: secs));
      }
    }
    await _save();
    notifyListeners();
    return ok;
  }

  Future<void> clear() async {
    _salt = _hash = null;
    _failures = 0;
    lockedOutUntil = null;
    locked = false;
    await _s.delete(key: _key);
    notifyListeners();
  }

  void didLeave() => _leftAt = DateTime.now();

  void didReturn() {
    final left = _leftAt;
    _leftAt = null;
    if (enabled && left != null && DateTime.now().difference(left) >= relockAfter && !locked) {
      locked = true;
      notifyListeners();
    }
  }
}

/// Sits above everything. Covers the app until the PIN is entered; also covers it while the
/// lock state is still loading so nothing flashes on a cold start.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  AppLockController? _c;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    _c = AppScope.of(context).lock..load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _c?.didLeave();
    if (state == AppLifecycleState.resumed) _c?.didReturn();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.lock, s.auth]),
      builder: (context, _) {
        final signedIn = s.auth.status == AuthStatus.signedIn;
        if (!signedIn || !s.lock.loaded || !s.lock.locked) return const SizedBox.shrink();
        return const _LockScreen();
      },
    );
  }
}

class _LockScreen extends StatefulWidget {
  const _LockScreen();

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  String _pin = '';
  String? _msg;
  bool _busy = false;

  Future<void> _key(String d) async {
    final lock = AppScope.of(context).lock;
    if (_busy || _pin.length >= lock.length) return;
    HapticFeedback.selectionClick();
    setState(() => (_pin += d, _msg = null));
    if (_pin.length == lock.length) {
      _busy = true;
      final entered = _pin;
      final ok = await lock.verify(entered);
      if (!mounted) return;
      _busy = false;
      if (!ok) {
        final until = lock.lockedOutUntil;
        final wait = until == null ? 0 : until.difference(DateTime.now()).inSeconds + 1;
        setState(() => (_pin = '', _msg = wait > 0 ? 'Too many tries. Wait $wait s.' : 'Wrong PIN. Try again.'));
        HapticFeedback.heavyImpact();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final n = s.lock.length;
    return Material(
      color: c.canvas,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.lock_outline_rounded, size: 36, color: c.accent),
              const SizedBox(height: Space.l),
              Text('Enter your PIN', style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: Space.xl),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < n; i++)
                  AnimatedContainer(
                    duration: Motion.fast,
                    margin: const EdgeInsets.symmetric(horizontal: 7),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: i < _pin.length ? c.accent : Colors.transparent, border: Border.all(color: i < _pin.length ? c.accent : c.textSecondary, width: 1.5)),
                  ),
              ]),
              SizedBox(height: 28, child: Center(child: Text(_msg ?? '', style: tt.bodySmall?.copyWith(color: c.danger)))),
              const SizedBox(height: Space.m),
              for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['', '0', '<']])
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final k in row)
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: SizedBox(
                        width: 76,
                        height: 64,
                        child: k.isEmpty
                            ? null
                            : TextButton(
                                key: Key('lock.key.$k'),
                                style: TextButton.styleFrom(shape: const StadiumBorder(), foregroundColor: c.textPrimary),
                                onPressed: () => k == '<' ? setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1)) : _key(k),
                                child: k == '<' ? const Icon(Icons.backspace_outlined) : Text(k, style: tt.headlineSmall),
                              ),
                      ),
                    ),
                ]),
              const SizedBox(height: Space.l),
              TextButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Forgot your PIN?'),
                      content: const Text('You can log out and sign back in with your password. Your PIN is removed on this phone; your account and chats stay on the server.'),
                      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log out'))],
                    ),
                  );
                  if (ok == true) await s.auth.logout();
                },
                child: const Text('Forgot PIN?'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Turn the lock on (choose + confirm a 4 or 6 digit PIN) or off (needs the current PIN).
class AppLockSetupScreen extends StatefulWidget {
  const AppLockSetupScreen({super.key});

  @override
  State<AppLockSetupScreen> createState() => _AppLockSetupScreenState();
}

class _AppLockSetupScreenState extends State<AppLockSetupScreen> {
  int _len = 4;
  final _a = TextEditingController(), _b = TextEditingController(), _cur = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    _cur.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lock = AppScope.of(context).lock;
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    InputDecoration dec(String l) => InputDecoration(labelText: l, counterText: '');
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('App lock')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListenableBuilder(
            listenable: lock,
            builder: (context, _) => ListView(
              padding: EdgeInsets.fromLTRB(Space.l, MediaQuery.paddingOf(context).top + 60 + Space.l, Space.l, Space.xxxl),
              children: [
                Text(
                  lock.enabled
                      ? 'App lock is on. Pingo asks for your ${lock.length}-digit PIN when you open it and when you come back after being away.'
                      : 'Ask for a PIN whenever Pingo opens, so no one else can read your chats if they pick up your phone.',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: Space.xl),
                if (!lock.enabled) ...[
                  SegmentedButton<int>(
                    segments: const [ButtonSegment(value: 4, label: Text('4 digits')), ButtonSegment(value: 6, label: Text('6 digits'))],
                    selected: {_len},
                    onSelectionChanged: (v) => setState(() {
                      _len = v.first;
                      _a.clear();
                      _b.clear();
                    }),
                  ),
                  const SizedBox(height: Space.l),
                  TextField(key: const Key('lock.new'), controller: _a, obscureText: true, keyboardType: TextInputType.number, maxLength: _len, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: dec('New PIN')),
                  const SizedBox(height: Space.m),
                  TextField(key: const Key('lock.confirm'), controller: _b, obscureText: true, keyboardType: TextInputType.number, maxLength: _len, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: dec('Repeat PIN')),
                  if (_err != null) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text(_err!, style: tt.bodySmall?.copyWith(color: c.danger))),
                  const SizedBox(height: Space.l),
                  FilledButton(
                    key: const Key('lock.save'),
                    onPressed: () async {
                      if (_a.text.length != _len) {
                        setState(() => _err = 'Enter $_len digits.');
                        return;
                      }
                      if (_a.text != _b.text) {
                        setState(() => _err = 'The two PINs don’t match.');
                        return;
                      }
                      if (RegExp(r'^(\d)\1+$').hasMatch(_a.text)) {
                        setState(() => _err = 'Choose a PIN that isn’t all the same digit.');
                        return;
                      }
                      await lock.setPin(_a.text);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    child: const Text('Turn on app lock'),
                  ),
                ] else ...[
                  TextField(key: const Key('lock.current'), controller: _cur, obscureText: true, keyboardType: TextInputType.number, maxLength: lock.length, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: dec('Current PIN')),
                  if (_err != null) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text(_err!, style: tt.bodySmall?.copyWith(color: c.danger))),
                  const SizedBox(height: Space.l),
                  OutlinedButton(
                    key: const Key('lock.off'),
                    onPressed: () async {
                      if (await lock.verify(_cur.text)) {
                        await lock.clear();
                        if (context.mounted) Navigator.of(context).pop();
                      } else if (mounted) {
                        setState(() => _err = 'That PIN isn’t right.');
                      }
                    },
                    child: const Text('Turn off app lock'),
                  ),
                ],
                const SizedBox(height: Space.xl),
                Text('This locks Pingo on this phone only. It isn’t encryption, and a 4-digit PIN is a light lock. Forgot it? Log out and sign in again with your password.', style: tt.bodySmall?.copyWith(color: c.textSecondary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
