import 'alarm.dart';

/// Contract for alarm persistence.
///
/// The UI never touches Isar; it depends on this interface only, which keeps
/// the presentation layer testable with a simple in-memory fake.
abstract interface class AlarmRepository {
  Future<List<Alarm>> getAll();

  /// Reactive list, newest first. Backed by an Isar watch query.
  Stream<List<Alarm>> watchAll();

  Future<Alarm?> getById(String id);

  /// Insert or update (keyed by [Alarm.id]).
  Future<void> save(Alarm alarm);

  Future<void> delete(String id);
}
