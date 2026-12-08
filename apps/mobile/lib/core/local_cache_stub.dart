/// Web: no durable offline copy (browsers may evict storage at any time).
class LocalCache {
  static final instance = LocalCache();
  Future<String?> read(String key) async => null;
  Future<void> write(String key, String value) async {}
  Future<void> delete(String key) async {}
  Future<void> clear() async {}
}
