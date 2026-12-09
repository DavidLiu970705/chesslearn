/// Cloud sync boundary. The app talks only to this interface, so Firebase
/// (Auth + Firestore) can be added later without changing any page.
///
/// Planned Firebase layout (not implemented yet):
///   users/{uid}/repertoire/{lineId}
///   users/{uid}/games/{gameId}      (PGN + analysis summary)
///   users/{uid}/settings/main
abstract class SyncService {
  bool get isSignedIn;
  String? get userLabel;

  Future<void> signIn();
  Future<void> signOut();

  /// Uploads local changes for a collection.
  Future<void> push(String collection, List<Map<String, dynamic>> items);

  /// Downloads the remote copy (null when not signed in / not available).
  Future<List<Map<String, dynamic>>?> pull(String collection);
}

/// Default: everything stays on this device.
class LocalOnlySync implements SyncService {
  @override
  bool get isSignedIn => false;
  @override
  String? get userLabel => null;
  @override
  Future<void> signIn() async => throw UnsupportedError('雲端同步（Firebase）尚未啟用');
  @override
  Future<void> signOut() async {}
  @override
  Future<void> push(
    String collection,
    List<Map<String, dynamic>> items,
  ) async {}
  @override
  Future<List<Map<String, dynamic>>?> pull(String collection) async => null;
}
