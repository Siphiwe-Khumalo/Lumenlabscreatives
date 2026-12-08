import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';

/// Client-side mirror of the server username rules (FR-ID-02). The server remains authoritative.
String? validateUsername(String? raw) {
  final v = (raw ?? '').trim().toLowerCase();
  if (v.length < 3 || v.length > 30) return 'Use 3–30 characters';
  if (!RegExp(r'^[a-z0-9_.]+$').hasMatch(v)) return 'Letters, numbers, _ and . only';
  if (v.startsWith('.') || v.endsWith('.') || v.contains('..')) return 'Dots can’t be at the start, end or doubled';
  return null;
}

String? validatePassword(String? v) =>
    (v ?? '').length < 8 ? 'Use at least 8 characters' : ((v ?? '').length > 256 ? 'Too long' : null);

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

enum _Availability { unknown, checking, available, taken }

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _displayName = TextEditingController();
  final _password = TextEditingController();
  Timer? _debounce;
  _Availability _availability = _Availability.unknown;
  bool _busy = false;
  String? _error;

  void _onUsernameChanged(String v) {
    _debounce?.cancel();
    if (validateUsername(v) != null) {
      setState(() => _availability = _Availability.unknown);
      return;
    }
    setState(() => _availability = _Availability.checking);
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final ok = await AppScope.of(context).api.usernameAvailable(v.trim().toLowerCase());
        if (mounted && _username.text == v) {
          setState(() => _availability = ok ? _Availability.available : _Availability.taken);
        }
      } on ApiException {
        if (mounted) setState(() => _availability = _Availability.unknown);
      }
    });
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = _email.text.trim();
      final masked = await AppScope.of(context).auth.register(email, _username.text.trim(), _password.text, _displayName.text.trim());
      if (!mounted) return;
      if (masked == null) {
        Navigator.of(context).popUntil((r) => r.isFirst); // activated: straight into Pingo
      } else {
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => VerifyEmailScreen(email: email, masked: masked)));
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _username.dispose();
    _displayName.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final suffix = switch (_availability) {
      _Availability.checking => const Padding(
          padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
      _Availability.available => Icon(Icons.check_circle, color: c.success, semanticLabel: 'Available'),
      _Availability.taken => Icon(Icons.cancel, color: c.danger, semanticLabel: 'Taken'),
      _Availability.unknown => null,
    };
    return _AuthScaffold(
      title: 'Create your account',
      child: Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFormField(
            key: const Key('register.email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Email', helperText: 'Private: used to verify and recover your account'),
            validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email address',
          ),
          const SizedBox(height: Space.l),
          TextFormField(
            key: const Key('register.username'),
            controller: _username,
            autofillHints: const [AutofillHints.newUsername],
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Username',
              prefixText: '@',
              suffixIcon: suffix,
              helperText: _availability == _Availability.taken ? 'That username is taken' : 'This is how people find you',
            ),
            onChanged: _onUsernameChanged,
            validator: (v) => validateUsername(v) ?? (_availability == _Availability.taken ? 'That username is taken' : null),
          ),
          const SizedBox(height: Space.l),
          TextFormField(
            key: const Key('register.displayName'),
            controller: _displayName,
            autofillHints: const [AutofillHints.name],
            decoration: const InputDecoration(labelText: 'Display name', helperText: 'Your name as others see it'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a display name' : ((v ?? '').trim().length > 64 ? 'Too long' : null),
          ),
          const SizedBox(height: Space.l),
          TextFormField(
            key: const Key('register.password'),
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.newPassword],
            decoration: const InputDecoration(labelText: 'Password', helperText: 'At least 8 characters'),
            validator: validatePassword,
            onFieldSubmitted: (_) => _submit(),
          ),
          if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
          const SizedBox(height: Space.xxl),
          FilledButton(
            key: const Key('register.submit'),
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Create account'),
          ),
          const SizedBox(height: Space.l),
          Text(
            'We’ll email you a 6-digit code to confirm it’s you. People find you by username only; your email stays private.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ]),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _otp = TextEditingController();
  bool _needOtp = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).auth.login(_username.text.trim(), _password.text, otp: _needOtp ? _otp.text.trim() : null);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      if (e.code == 'otp_required' || e.code == 'otp_invalid') {
        if (mounted) setState(() => (_needOtp = true, _error = e.code == 'otp_invalid' ? e.message : null));
        return;
      }
      if (e.code == 'email_unverified' && _username.text.contains('@') && mounted) {
        final email = _username.text.trim();
        await AppScope.of(context).api.resendVerification(email).catchError((_) {});
        if (mounted) {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VerifyEmailScreen(email: email, masked: email)));
        }
        return;
      }
      setState(() => _error = e.code == 'email_unverified' ? '${e.message}. Log in with your email address to get a new code.' : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _otp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AuthScaffold(
      title: 'Welcome back',
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextFormField(
              key: const Key('login.username'),
              controller: _username,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(labelText: 'Username or email'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your username or email' : null,
            ),
            const SizedBox(height: Space.l),
            TextFormField(
              key: const Key('login.password'),
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Password'),
              validator: (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
              onFieldSubmitted: (_) => _submit(),
            ),
            if (_needOtp) ...[
              const SizedBox(height: Space.l),
              TextFormField(
                key: const Key('login.otp'),
                controller: _otp,
                autofocus: true,
                keyboardType: TextInputType.visiblePassword,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '6-digit code', helperText: 'From your authenticator app, or a recovery code.'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your code' : null,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
            if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: context.colors.danger),
            const SizedBox(height: Space.xxl),
            FilledButton(
              key: const Key('login.submit'),
              onPressed: _busy ? null : _submit,
              child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Log in'),
            ),
            const SizedBox(height: Space.m),
            TextButton(
              key: const Key('login.forgot'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ForgotPasswordScreen())),
              child: const Text('Forgot password?'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.xxl, 80, Space.xxl, Space.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: GlassSurface(
                borderRadius: BorderRadius.circular(Radii.sheet),
                border: Border.all(color: context.colors.glassStroke),
                child: Padding(padding: const EdgeInsets.all(Space.xxl), child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// Enter the 6-digit code emailed at sign-up.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key, required this.email, required this.masked});

  final String email, masked;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error, _info;
  int _cooldown = 60;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  void _tick() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_cooldown <= 0) return t.cancel();
      if (mounted) setState(() => _cooldown--);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _code.text.replaceAll(RegExp(r'\s'), '');
    if (code.length != 6) return setState(() => _error = 'Enter the 6-digit code');
    setState(() => (_busy = true, _error = null));
    try {
      await AppScope.of(context).auth.verifyEmail(widget.email, code);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    try {
      await AppScope.of(context).api.resendVerification(widget.email);
      setState(() => (_info = 'A new code is on its way', _cooldown = 60, _error = null));
      _tick();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.colors;
    return _AuthScaffold(
      title: 'Check your email',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Icon(Icons.mark_email_unread_outlined, size: 48, color: c.accent),
        const SizedBox(height: Space.m),
        Text('We sent a 6-digit code to ${widget.masked}. It expires in 15 minutes.', style: tt.bodyMedium, textAlign: TextAlign.center),
        const SizedBox(height: Space.xl),
        TextField(
          key: const Key('verify.code'),
          controller: _code,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.w700),
          decoration: const InputDecoration(labelText: 'Verification code', counterText: ''),
          onSubmitted: (_) => _verify(),
        ),
        if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
        if (_info != null && _error == null) NoticeBanner(icon: Icons.check_circle_outline, text: _info!, color: c.success),
        const SizedBox(height: Space.l),
        FilledButton(
          key: const Key('verify.submit'),
          onPressed: _busy ? null : _verify,
          child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Verify and continue'),
        ),
        TextButton(onPressed: _cooldown > 0 ? null : _resend, child: Text(_cooldown > 0 ? 'Resend code in ${_cooldown}s' : 'Resend code')),
        Text('Didn’t get it? Check spam, or make sure the address is right.', style: tt.bodySmall, textAlign: TextAlign.center),
      ]),
    );
  }
}

/// Reset a forgotten password with an emailed code.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _email = TextEditingController(), _code = TextEditingController(), _pw = TextEditingController();
  bool _sent = false, _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => (_busy = true, _error = null));
    try {
      await f();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    final c = context.colors;
    return _AuthScaffold(
      title: 'Reset password',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            key: const Key('forgot.email'),
            controller: _email,
            enabled: !_sent,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Your account email')),
        if (_sent) ...[
          const SizedBox(height: Space.l),
          Text('If that email belongs to a Pingo account, a code is on its way.', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: Space.m),
          TextField(key: const Key('forgot.code'), controller: _code, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: '6-digit code', counterText: '')),
          const SizedBox(height: Space.m),
          TextField(key: const Key('forgot.password'), controller: _pw, obscureText: true, decoration: const InputDecoration(labelText: 'New password', helperText: 'At least 8 characters')),
        ],
        if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
        const SizedBox(height: Space.xl),
        FilledButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                    if (!_sent) {
                      await api.forgotPassword(_email.text.trim());
                      setState(() => _sent = true);
                    } else {
                      await api.resetPassword(_email.text.trim(), _code.text.trim(), _pw.text);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password changed. Log in with your new password.')));
                      Navigator.of(context).pop();
                    }
                  }),
          child: Text(_sent ? 'Set new password' : 'Send code'),
        ),
      ]),
    );
  }
}
