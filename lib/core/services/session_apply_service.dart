import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'session_generator.dart';

/// Handles the "apply to all" toggle on a single class session.
class SessionApplyService {
  final AppDatabase _db;

  SessionApplyService(this._db);

  /// Links [session] to the recurring timetable slot matching its subject,
  /// weekday, start and end time, creating the slot when none exists.
  ///
  /// The session itself is updated *before* future sessions are generated, so
  /// the edited session is already part of the series. Generation then skips
  /// it instead of trying to insert a duplicate and colliding with it.
  Future<int> applyToAll(ClassSession session, {int weeks = 4}) async {
    final weekday = session.date.weekday;
    final existingSlots = await _db.slotDao.getAllActiveSlots();
    final matchingSlot = existingSlots
        .where((s) =>
            s.subjectId == session.subjectId &&
            s.weekday == weekday &&
            s.startTime == session.startTime &&
            s.endTime == session.endTime)
        .firstOrNull;

    var createdSlot = false;
    int slotId;
    if (matchingSlot != null) {
      slotId = matchingSlot.id;
    } else {
      final newSlot = await _db.slotDao.insertSlot(
        TimetableSlotsCompanion(
          subjectId: Value(session.subjectId),
          weekday: Value(weekday),
          startTime: Value(session.startTime),
          endTime: Value(session.endTime),
        ),
      );
      slotId = newSlot.id;
      createdSlot = true;
    }

    await _db.sessionDao.updateSession(
      session.copyWith(slotId: Value<int?>(slotId)),
    );

    if (createdSlot) {
      final today = DateTime.now();
      await SessionGeneratorService(_db).generateSessions(
        semesterStart: today,
        semesterEnd: today.add(Duration(days: weeks * 7)),
      );
    }

    return slotId;
  }
}
