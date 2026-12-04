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

  Future<void> register(String username, String password, String displayName) async {
    await api.register(username: username, password: password, displayName: displayName);
    profile = await api.me();
    status = AuthStatus.signedIn;
    notifyListeners();
  }

  Future<void> login(String username, String password) async {
    await api.login(username: username, password: password);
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

  Future<void> logout() async {
    await api.logout();
    profile = null;
    status = AuthStatus.signedOut;
    notifyListeners();
  }
}
