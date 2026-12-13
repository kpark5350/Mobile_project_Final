
import 'package:flutter_test/flutter_test.dart';
import 'package:focusnflow/study_scheduler.dart';

void main() {
  group('Study scheduling tests', () {
    final cases = sampleStudyCases();

    for (final sample in cases) {
      test(sample.name, () {
        final sessions = deadlineFirst(
          sample.tasks,
          sample.slots,
        );

        final metrics = evaluateSchedule(
          sample.tasks,
          sample.slots,
          sessions,
        );

        expect(metrics.conflicts, 0);
        expect(metrics.outsideHours, 0);
        expect(metrics.invalidBlocks, 0);

        if (sample.name == 'Infeasible workload') {
          expect(metrics.coverage, lessThan(100));
          expect(metrics.uncoveredBlocks, greaterThan(0));
        } else {
          expect(metrics.coverage, 100);
          expect(metrics.uncoveredBlocks, 0);
        }
      });
    }

    test('Duplicate sessions are detected', () {
      final sample = cases.first;

      final metrics = evaluateSchedule(
        sample.tasks,
        sample.slots,
        [
          const StudySession(0, 0),
          const StudySession(1, 0),
        ],
      );

      expect(metrics.conflicts, 1);
      expect(metrics.valid, false);
    });

    test('Invalid availability is detected', () {
      final sample = cases.first;

      final metrics = evaluateSchedule(
        sample.tasks,
        sample.slots,
        [
          StudySession(0, sample.slots.length + 1),
        ],
      );

      expect(metrics.outsideHours, 1);
      expect(metrics.valid, false);
    });

    test('Group meeting hours are excluded', () {
      final now = DateTime(2027, 1, 4, 8);
      final meeting = DateTime(2027, 1, 4, 9);

      final slots = createSlots(
        now,
        9,
        3,
        blockedHours: [meeting],
      );

      expect(slots.contains(meeting), false);
      expect(
        slots.contains(meeting.add(const Duration(minutes: 30))),
        false,
      );
    });

    test('AI service failure uses fallback', () async {
      final sample = cases.first;

      final result = await generateStudyPlan(
        tasks: sample.tasks,
        slots: sample.slots,
        requestAI: () async {
          throw StateError('Network unavailable');
        },
      );

      expect(result.method, 'Deadline-first fallback');
      expect(result.baselineMetrics.coverage, 100);
    });

    test('Invalid AI schedule uses fallback', () async {
      final sample = cases.first;

      final result = await generateStudyPlan(
        tasks: sample.tasks,
        slots: sample.slots,
        requestAI: () async => [
          const StudySession(0, 0),
          const StudySession(1, 0),
        ],
      );

      expect(result.method, 'Deadline-first fallback');
      expect(result.aiMetrics!.conflicts, 1);
    });

    test('Valid AI schedule is accepted', () async {
      final sample = cases.first;

      final result = await generateStudyPlan(
        tasks: sample.tasks,
        slots: sample.slots,
        requestAI: () async => deadlineFirst(
          sample.tasks,
          sample.slots,
        ),
      );

      expect(result.method, 'Gemini AI');
      expect(result.aiMetrics!.valid, true);
      expect(result.aiMetrics!.coverage, 100);
    });

    test('Remote Config can disable AI', () async {
      final sample = cases.first;
      var requested = false;

      final result = await generateStudyPlan(
        tasks: sample.tasks,
        slots: sample.slots,
        enableAI: false,
        requestAI: () async {
          requested = true;
          return [];
        },
      );

      expect(requested, false);
      expect(result.method, 'Deadline-first');
    });

    test('Infeasible AI input uses fallback', () async {
      final sample = cases.last;

      final result = await generateStudyPlan(
        tasks: sample.tasks,
        slots: sample.slots,
        requestAI: () async => deadlineFirst(
          sample.tasks,
          sample.slots,
        ),
      );

      expect(result.method, 'Deadline-first fallback');
      expect(
        result.baselineMetrics.uncoveredBlocks,
        greaterThan(0),
      );
    });

    test('Empty task list produces empty schedule', () {
      final sessions = deadlineFirst([], []);

      expect(sessions, isEmpty);
    });

    test('Sessions after the deadline are rejected', () {
      final tasks = [
        StudyTask(
          id: 'task1',
          title: 'Homework',
          deadline: DateTime(2027, 1, 4, 10),
          blocks: 2,
        ),
      ];

      final slots = [
        DateTime(2027, 1, 4, 11),
      ];

      final metrics = evaluateSchedule(
        tasks,
        slots,
        [
          const StudySession(0, 0),
        ],
      );

      expect(metrics.invalidBlocks, 1);
      expect(metrics.valid, false);
    });

    test('Empty task list returns full coverage', () {
      final metrics = evaluateSchedule([], [], []);

      expect(metrics.coverage, 100);
      expect(metrics.scheduledBlocks, 0);
      expect(metrics.uncoveredBlocks, 0);
      expect(metrics.valid, true);
    });

    test('Disabled AI still generates a baseline schedule', () async {
      final sample = cases.first;

      final result = await generateStudyPlan(
        tasks: sample.tasks,
        slots: sample.slots,
        enableAI: false,
        requestAI: () async => [],
      );

      expect(result.sessions, isNotEmpty);
      expect(result.aiMetrics, isNull);
      expect(result.baselineMetrics.coverage, 100);
      expect(result.method, 'Deadline-first');
    });
  });
}
