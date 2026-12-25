import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../domain/sleep_night.dart';
import '../domain/sleep_repository.dart';

/// Nights in SQLite. Only the UI isolate touches this table.
class DriftSleepRepository implements SleepRepository {
  const DriftSleepRepository(this._db);

  final AppDatabase _db;

  static Map<String, dynamic> _json(String raw) =>
      jsonDecode(raw) as Map<String, dynamic>;

  /// Everything but the heavy `detail` column.
  JoinedSelectStatement<HasResultSet, dynamic> get _light {
    final $SleepNightsTable t = _db.sleepNights;
    return _db.selectOnly(t)
      ..addColumns(<Expression<Object>>[t.id, t.startAt, t.endAt, t.summary])
      ..orderBy(<OrderingTerm>[OrderingTerm.desc(t.endAt)]);
  }

  SleepNight _fromLight(TypedResult row) {
    final $SleepNightsTable t = _db.sleepNights;
    return SleepNight.fromParts(
      id: row.read(t.id)!,
      start: row.read(t.startAt)!,
      end: row.read(t.endAt)!,
      summary: _json(row.read(t.summary)!),
    );
  }

  SleepNight _full(SleepNightRow row) => SleepNight.fromParts(
        id: row.id,
        start: row.startAt,
        end: row.endAt,
        summary: _json(row.summary),
        detail: _json(row.detail),
      );

  @override
  Stream<List<SleepNight>> watchAll() => _light
      .watch()
      .map((List<TypedResult> rows) => rows.map(_fromLight).toList());

  @override
  Future<List<SleepNight>> getAll({bool withDetail = false}) async {
    if (!withDetail) return (await _light.get()).map(_fromLight).toList();
    final List<SleepNightRow> rows = await (_db.select(_db.sleepNights)
          ..orderBy(<OrderClauseGenerator<SleepNights>>[
            (SleepNights t) => OrderingTerm.desc(t.endAt),
          ]))
        .get();
    return rows.map(_full).toList();
  }

  @override
  Future<SleepNight?> byId(String id) async {
    final SleepNightRow? row = await (_db.select(_db.sleepNights)
          ..where((SleepNights t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _full(row);
  }

  @override
  Future<void> save(SleepNight n) =>
      _db.into(_db.sleepNights).insertOnConflictUpdate(
            SleepNightsCompanion.insert(
              id: n.id,
              startAt: n.start,
              endAt: n.end,
              summary: jsonEncode(n.summaryJson()),
              detail: Value<String>(jsonEncode(n.detailJson())),
            ),
          );

  @override
  Future<void> saveSummary(SleepNight n) =>
      (_db.update(_db.sleepNights)..where((SleepNights t) => t.id.equals(n.id)))
          .write(
        SleepNightsCompanion(
          summary: Value<String>(jsonEncode(n.summaryJson())),
        ),
      );

  @override
  Future<void> delete(String id) =>
      (_db.delete(_db.sleepNights)..where((SleepNights t) => t.id.equals(id)))
          .go();

  @override
  Future<void> deleteAll() => _db.delete(_db.sleepNights).go();
}
