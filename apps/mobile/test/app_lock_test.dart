import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pingo/features/lock/app_lock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('PIN is stored hashed, verifies, backs off after repeated misses and survives a restart', () async {
    final lock = AppLockController();
    await lock.load();
    expect(lock.enabled, isFalse);
    await lock.setPin('4821');
    expect(lock.enabled, isTrue);
    expect(lock.length, 4);

    final raw = await const FlutterSecureStorage().read(key: 'pingo.applock.v1');
    expect(raw, isNot(contains('4821')));

    // A fresh controller (cold start) comes up locked and accepts only the right PIN.
    final cold = AppLockController();
    await cold.load();
    expect(cold.locked, isTrue);
    expect(await cold.verify('1111'), isFalse);
    expect(await cold.verify('4821'), isTrue);
    expect(cold.locked, isFalse);

    // Five wrong guesses start a lockout, during which even the right PIN is refused.
    for (var i = 0; i < 5; i++) {
      expect(await cold.verify('0000'), isFalse);
    }
    expect(cold.lockedOutUntil, isNotNull);
    expect(await cold.verify('4821'), isFalse);

    await cold.clear();
    expect(cold.enabled, isFalse);
  });
}
