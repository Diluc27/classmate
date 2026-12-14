import 'package:ateno/core/database/app_database.dart';
import 'package:ateno/core/services/session_apply_service.dart';
import 'package:ateno/core/services/session_generator.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> insertSubject(String name) async {
    final subject = await db.subjectDao.insertSubject(
      SubjectsCompanion(
        name: Value(name),
        colorHex: const Value('#123456'),
        targetPercent: const Value(75),
      ),
    );
    return subject.id;
  }

  Future<int> insertSlot(
    int subjectId,
    int weekday,
    String startTime,
    String endTime,
  ) async {
    final slot = await db.slotDao.insertSlot(
      TimetableSlotsCompanion(
        subjectId: Value(subjectId),
        weekday: Value(weekday),
        startTime: Value(startTime),
        endTime: Value(endTime),
      ),
    );
    return slot.id;
  }

  group('SessionGeneratorService (in-memory Drift)', () {
    test('generates every missing session inside one transaction', () async {
      final subjectId = await insertSubject('Math');
      await insertSlot(subjectId, DateTime.monday, '10:00', '10:50');
      await insertSlot(subjectId, DateTime.wednesday, '14:00', '15:00');

      final generator = SessionGeneratorService(db);
      final created = await generator.generateSessions(
        semesterStart: DateTime(2026, 1, 5),
        semesterEnd: DateTime(2026, 1, 18),
      );

      expect(created, 4);
      final sessions = await db.sessionDao.getAllSessions();
      expect(sessions, hasLength(4));
      expect(
        sessions.map((s) => '${s.date.year}-${s.date.month}-${s.date.day}'),
        containsAll(['2026-1-5', '2026-1-7', '2026-1-12', '2026-1-14']),
      );
      expect(sessions.every((s) => s.status == 'absent'), isTrue);
    });

    test('insertOrIgnore skips collisions without aborting the run', () async {
      final subjectId = await insertSubject('Physics');
      final slotId = await insertSlot(
        subjectId,
        DateTime.monday,
        '10:00',
        '10:50',
      );

      // A manually created session already occupies one generated slot.
      final collidingDate = DateTime(2026, 1, 5);
      await db.sessionDao.insertSession(
        ClassSessionsCompanion(
          subjectId: Value(subjectId),
          date: Value(collidingDate),
          startTime: const Value('10:00'),
          endTime: const Value('10:50'),
          status: const Value('present'),
          note: const Value('manual'),
        ),
      );

      final generator = SessionGeneratorService(db);
      final created = await generator.generateSessions(
        semesterStart: collidingDate,
        semesterEnd: DateTime(2026, 1, 12),
      );

      // Two Mondays are in range; the first one collides and is ignored.
      expect(created, 1);
      final sessions = await db.sessionDao.getAllSessions();
      expect(sessions, hasLength(2));

      final manual = sessions.singleWhere((s) => s.note == 'manual');
      expect(manual.status, 'present');
      expect(manual.slotId, isNull);

      final generated =
          sessions.singleWhere((s) => s.date == DateTime(2026, 1, 12));
      expect(generated.slotId, slotId);
    });

    test('running generation twice is idempotent', () async {
      final subjectId = await insertSubject('Chemistry');
      await insertSlot(subjectId, DateTime.friday, '09:00', '10:00');

      final generator = SessionGeneratorService(db);
      final first = await generator.generateSessions(
        semesterStart: DateTime(2026, 2, 6),
        semesterEnd: DateTime(2026, 2, 13),
      );
      final second = await generator.generateSessions(
        semesterStart: DateTime(2026, 2, 6),
        semesterEnd: DateTime(2026, 2, 13),
      );

      expect(first, 2);
      expect(second, 0);
      expect(await db.sessionDao.getAllSessions(), hasLength(2));
    });
  });

  group('SessionApplyService (apply to all)', () {
    test('links the edited session before generating future occurrences',
        () async {
      final subjectId = await insertSubject('Biology');
      final today = DateTime.now();
      final base = DateTime(today.year, today.month, today.day);
      final daysUntilMonday =
          (DateTime.monday - today.weekday + 7) % 7;
      final nextMonday =
          base.add(Duration(days: daysUntilMonday == 0 ? 7 : daysUntilMonday));

      final edited = await db.sessionDao.insertSession(
        ClassSessionsCompanion(
          subjectId: Value(subjectId),
          date: Value(nextMonday),
          startTime: const Value('10:00'),
          endTime: const Value('10:50'),
          status: const Value('present'),
          note: const Value('keep me'),
        ),
      );
      expect(edited.slotId, isNull);

      final slotId = await SessionApplyService(db).applyToAll(edited);

      final slot = await db.slotDao.getSlotById(slotId);
      expect(slot, isNotNull);
      expect(slot!.weekday, DateTime.monday);
      expect(slot.startTime, '10:00');
      expect(slot.endTime, '10:50');

      final sessions = await db.sessionDao.getAllSessions();
      // The edited session plus three generated Mondays inside four weeks.
      expect(sessions, hasLength(4));
      expect(
        sessions.every((s) => s.slotId == slotId),
        isTrue,
        reason: 'generation must not collide with the edited session',
      );

      final onEditedDate =
          sessions.where((s) => s.date == nextMonday).toList();
      expect(onEditedDate, hasLength(1));
      expect(onEditedDate.single.id, edited.id);
      expect(onEditedDate.single.status, 'present');
      expect(onEditedDate.single.note, 'keep me');
    });
  });

  group('SlotDao.hasConflict (partial overlaps)', () {
    late int firstSlotId;

    setUp(() async {
      final subjectId = await insertSubject('History');
      firstSlotId = await insertSlot(
        subjectId,
        DateTime.monday,
        '10:00',
        '11:00',
      );
      await insertSlot(subjectId, DateTime.monday, '12:00', '13:00');
      await insertSlot(subjectId, DateTime.tuesday, '10:00', '11:00');
    });

    test('detects a slot starting inside an existing one', () async {
      expect(await db.slotDao.hasConflict(DateTime.monday, '10:30', '11:30'),
          isTrue);
    });

    test('detects a slot ending inside an existing one', () async {
      expect(await db.slotDao.hasConflict(DateTime.monday, '09:30', '10:30'),
          isTrue);
    });

    test('detects a slot fully inside an existing one', () async {
      expect(await db.slotDao.hasConflict(DateTime.monday, '10:15', '10:45'),
          isTrue);
    });

    test('detects an existing slot inside the candidate', () async {
      expect(await db.slotDao.hasConflict(DateTime.monday, '09:00', '12:30'),
          isTrue);
    });

    test('does not treat touching boundaries as a conflict', () async {
      expect(await db.slotDao.hasConflict(DateTime.monday, '11:00', '12:00'),
          isFalse);
      expect(await db.slotDao.hasConflict(DateTime.monday, '09:00', '10:00'),
          isFalse);
    });

    test('ignores other weekdays', () async {
      expect(await db.slotDao.hasConflict(DateTime.wednesday, '10:30', '11:30'),
          isFalse);
    });

    test('excludeSlotId allows keeping the edited slot unchanged', () async {
      expect(
        await db.slotDao.hasConflict(
          DateTime.monday,
          '10:00',
          '11:00',
          excludeSlotId: firstSlotId,
        ),
        isFalse,
      );
      expect(
        await db.slotDao.hasConflict(DateTime.monday, '10:00', '11:00'),
        isTrue,
      );
    });
  });
}
