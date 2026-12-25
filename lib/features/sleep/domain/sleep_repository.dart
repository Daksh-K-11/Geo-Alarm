import 'sleep_night.dart';

/// Stored nights. Lists carry no per-minute detail; [byId] does.
abstract interface class SleepRepository {
  Stream<List<SleepNight>> watchAll();
  Future<List<SleepNight>> getAll({bool withDetail = false});
  Future<SleepNight?> byId(String id);
  Future<void> save(SleepNight night);

  /// Rating, tags and note only: safe on a night loaded without detail.
  Future<void> saveSummary(SleepNight night);
  Future<void> delete(String id);
  Future<void> deleteAll();
}
