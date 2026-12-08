import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'models.dart';

enum AuthStatus { loading, signedOut, signedIn }

/// Owns the signed-in state and the caller's profile.
class AuthController extends ChangeNotifier {
  AuthController(this.api) {
    api.onSessionExpired = () {
      profile = null;
      status = AuthStatus.signedOut;
      notifyListeners();
    };
  }

  final ApiClient api;
  AuthStatus status = AuthStatus.loading;
  Profile? profile;

  /// Replaces the signed-in profile (after a settings change) and notifies listeners.
  void setProfile(Profile p) {
    profile = p;
    notifyListeners();
  }

  Future<void> setAvatar(String avatar) async => setProfile(await api.updateProfile(avatar: avatar));

  String? get accountId => api.session?.accountId;

  Future<void> init() async {
    if (!await api.restoreSession()) {
      status = AuthStatus.signedOut;
      notifyListeners();
      return;
    }
    try {
      profile = await api.me();
      status = AuthStatus.signedIn;
    } on ApiException catch (e) {
      // Offline with a stored session: stay signed in; the profile loads on reconnect.
      status = e.isNetwork && api.session != null ? AuthStatus.signedIn : AuthStatus.signedOut;
    }
    notifyListeners();
  }

  /// Step 1: creates a pending account and sends a code. Returns the masked email.
  /// Returns the masked email when a code was sent, or null when the account was activated
  /// immediately (temporary launch mode) and this device is now signed in.
  Future<String?> register(String email, String username, String password, String displayName) async {
    final r = await api.register(email: email, username: username, password: password, displayName: displayName);
    if (!r.activated) return r.masked;
    profile = await api.me();
    status = AuthStatus.signedIn;
    notifyListeners();
    return null;
  }

  /// Step 2: the emailed code activates the account and signs this device in.
  Future<void> verifyEmail(String email, String code) async {
    await api.verifyEmail(email, code);
    profile = await api.me();
    status = AuthStatus.signedIn;
    notifyListeners();
  }

  Future<void> login(String username, String password, {String? otp}) async {
    await api.login(username: username, password: password, otp: otp);
    profile = await api.me();
    status = AuthStatus.signedIn;
    notifyListeners();
  }

  Future<void> refreshProfile() async {
    profile = await api.me();
    notifyListeners();
  }

  Future<void> updateProfile({String? displayName, String? bio}) async {
    profile = await api.updateProfile(displayName: displayName, bio: bio);
    notifyListeners();
  }

  /// Set by the app: unregisters this phone from push before signing out.
  Future<void> Function()? beforeLogout;

  Future<void> logout() async {
    await beforeLogout?.call();
    await api.logout();
    // Saved chats and the outbox belong to this account: remove them from the device.
    await api.offlineCache.clear().catchError((_) {});
    profile = null;
    status = AuthStatus.signedOut;
    notifyListeners();
  }
}
