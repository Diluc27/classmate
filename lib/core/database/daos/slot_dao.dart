import 'package:drift/drift.dart';
import '../app_database.dart';
import '../../models/timetable_slots.dart';

part 'slot_dao.g.dart';

@DriftAccessor(tables: [TimetableSlots])
class SlotDao extends DatabaseAccessor<AppDatabase> with _$SlotDaoMixin {
  SlotDao(super.db);

  Future<TimetableSlot> insertSlot(TimetableSlotsCompanion entry) =>
      into(timetableSlots).insertReturning(entry);

  Future<void> updateSlot(TimetableSlot entry) =>
      update(timetableSlots).replace(entry);

  Future<void> softDeleteSlot(int id) =>
      (update(timetableSlots)..where((s) => s.id.equals(id)))
          .write(const TimetableSlotsCompanion(isActive: Value(false)));

  Future<void> hardDeleteSlot(int id) =>
      (delete(timetableSlots)..where((s) => s.id.equals(id))).go();

  Stream<List<TimetableSlot>> watchSlotsByWeekday(int weekday) =>
      (select(timetableSlots)
            ..where((s) => s.weekday.equals(weekday))
            ..where((s) => s.isActive.equals(true)))
          .watch();

  Stream<List<TimetableSlot>> watchAllActiveSlots() =>
      (select(timetableSlots)..where((s) => s.isActive.equals(true))).watch();

  Future<List<TimetableSlot>> getAllActiveSlots() =>
      (select(timetableSlots)..where((s) => s.isActive.equals(true))).get();

  Future<TimetableSlot?> getSlotById(int id) =>
      (select(timetableSlots)..where((s) => s.id.equals(id))).getSingleOrNull();

  /// Whether an active slot on [weekday] overlaps the half-open range
  /// `[startTime, endTime)`.
  ///
  /// Two slots conflict when `start < other.end` and `end > other.start`.
  /// Merely touching boundaries (for example 10:00-11:00 and 11:00-12:00)
  /// is not a conflict.
  Future<bool> hasConflict(int weekday, String startTime, String endTime,
      {int? excludeSlotId}) async {
    final query = select(timetableSlots)
      ..where((s) => s.weekday.equals(weekday))
      ..where((s) => s.isActive.equals(true))
      ..where((s) => s.startTime.isSmallerThanValue(endTime))
      ..where((s) => s.endTime.isBiggerThanValue(startTime));
    if (excludeSlotId != null) {
      query.where((s) => s.id.equals(excludeSlotId).not());
    }
    final results = await query.get();
    return results.isNotEmpty;
  }
}
