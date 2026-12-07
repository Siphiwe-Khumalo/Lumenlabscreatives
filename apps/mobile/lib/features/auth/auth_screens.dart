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
      await AppScope.of(context).auth.register(_username.text.trim(), _password.text, _displayName.text.trim());
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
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
            'Account recovery keys are not available yet in this development build. Keep your password safe.',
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
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).auth.login(_username.text.trim(), _password.text);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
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
              decoration: const InputDecoration(labelText: 'Username', prefixText: '@'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your username' : null,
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
            if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: context.colors.danger),
            const SizedBox(height: Space.xxl),
            FilledButton(
              key: const Key('login.submit'),
              onPressed: _busy ? null : _submit,
              child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Log in'),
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
