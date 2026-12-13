
import 'dart:math';

class StudyTask {
  final String id;
  final String title;
  final DateTime deadline;
  final int blocks;

  const StudyTask({
    required this.id,
    required this.title,
    required this.deadline,
    required this.blocks,
  });
}

class StudySession {
  final int task;
  final int slot;

  const StudySession(this.task, this.slot);

  Map<String, dynamic> toJson() => {
        'task': task,
        'slot': slot,
      };

  factory StudySession.fromJson(Map<String, dynamic> json) {
    return StudySession(
      json['task'] as int,
      json['slot'] as int,
    );
  }
}

class ScheduleMetrics {
  final int requiredBlocks;
  final int scheduledBlocks;
  final int conflicts;
  final int outsideHours;
  final int invalidBlocks;
  final double workloadBalance;

  const ScheduleMetrics({
    required this.requiredBlocks,
    required this.scheduledBlocks,
    required this.conflicts,
    required this.outsideHours,
    required this.invalidBlocks,
    required this.workloadBalance,
  });

  double get coverage {
    return requiredBlocks == 0
        ? 100
        : scheduledBlocks / requiredBlocks * 100;
  }

  int get uncoveredBlocks {
    return max(0, requiredBlocks - scheduledBlocks);
  }

  bool get valid {
    return conflicts == 0 && outsideHours == 0 && invalidBlocks == 0;
  }

  Map<String, dynamic> toJson() => {
        'coverage': coverage,
        'conflicts': conflicts,
        'outsideHours': outsideHours,
        'invalidBlocks': invalidBlocks,
        'uncoveredHours': uncoveredBlocks / 2,
        'workloadBalance': workloadBalance,
      };
}

class ScheduleResult {
  final List<StudySession> sessions;
  final ScheduleMetrics baselineMetrics;
  final ScheduleMetrics? aiMetrics;
  final String method;
  final String message;

  const ScheduleResult({
    required this.sessions,
    required this.baselineMetrics,
    required this.aiMetrics,
    required this.method,
    required this.message,
  });
}

List<DateTime> createSlots(
  DateTime now,
  int startHour,
  int availableHours, {
  List<DateTime> blockedHours = const [],
}) {
  final slots = <DateTime>[];

  for (var day = 0; day < 7; day++) {
    final date = DateTime(
      now.year,
      now.month,
      now.day + day,
      startHour,
    );

    for (var block = 0; block < availableHours * 2; block++) {
      final start = date.add(Duration(minutes: block * 30));
      final end = start.add(const Duration(minutes: 30));

      final isBlocked = blockedHours.any((meeting) {
        final meetingEnd = meeting.add(const Duration(hours: 1));

        return start.isBefore(meetingEnd) && end.isAfter(meeting);
      });

      if (!start.isBefore(now) &&
          start.day == date.day &&
          !isBlocked) {
        slots.add(start);
      }
    }
  }

  return slots;
}

List<StudySession> deadlineFirst(
  List<StudyTask> tasks,
  List<DateTime> slots,
) {
  final order = List<int>.generate(tasks.length, (index) => index);

  order.sort(
    (a, b) => tasks[a].deadline.compareTo(tasks[b].deadline),
  );

  final occupied = <int>{};
  final sessions = <StudySession>[];

  for (final taskIndex in order) {
    var remaining = tasks[taskIndex].blocks;

    for (var slot = 0; slot < slots.length && remaining > 0; slot++) {
      final end = slots[slot].add(const Duration(minutes: 30));

      if (!occupied.contains(slot) &&
          !end.isAfter(tasks[taskIndex].deadline)) {
        sessions.add(StudySession(taskIndex, slot));
        occupied.add(slot);
        remaining--;
      }
    }
  }

  sessions.sort((a, b) => a.slot.compareTo(b.slot));

  return sessions;
}

ScheduleMetrics evaluateSchedule(
  List<StudyTask> tasks,
  List<DateTime> slots,
  List<StudySession> sessions,
) {
  final used = <int>{};
  final taskCounts = <int, int>{};
  final dailyCounts = <String, int>{};

  for (final slot in slots) {
    final day = '${slot.year}-${slot.month}-${slot.day}';
    dailyCounts[day] = 0;
  }

  var conflicts = 0;
  var outside = 0;
  var invalid = 0;
  var scheduled = 0;

  for (final session in sessions) {
    if (session.slot < 0 || session.slot >= slots.length) {
      outside++;
      continue;
    }

    if (session.task < 0 || session.task >= tasks.length) {
      invalid++;
      continue;
    }

    if (!used.add(session.slot)) {
      conflicts++;
      continue;
    }

    final task = tasks[session.task];
    final start = slots[session.slot];
    final end = start.add(const Duration(minutes: 30));

    final count = taskCounts[session.task] ?? 0;

    if (end.isAfter(task.deadline) || count >= task.blocks) {
      invalid++;
      continue;
    }

    taskCounts[session.task] = count + 1;
    scheduled++;

    final day = '${start.year}-${start.month}-${start.day}';

    dailyCounts[day] = (dailyCounts[day] ?? 0) + 1;
  }

  final loads = dailyCounts.values.toList();

  final mean = loads.isEmpty
      ? 0.0
      : loads.reduce((a, b) => a + b) / loads.length;

  final variance = loads.isEmpty
      ? 0.0
      : loads
              .map((value) => pow(value - mean, 2))
              .reduce((a, b) => a + b) /
          loads.length;

  final deviation = sqrt(variance) / 2;

  return ScheduleMetrics(
    requiredBlocks: tasks.fold(
      0,
      (sum, task) => sum + task.blocks,
    ),
    scheduledBlocks: scheduled,
    conflicts: conflicts,
    outsideHours: outside,
    invalidBlocks: invalid,
    workloadBalance: deviation,
  );
}

Future<ScheduleResult> generateStudyPlan({
  required List<StudyTask> tasks,
  required List<DateTime> slots,
  required Future<List<StudySession>> Function() requestAI,
  bool enableAI = true,
}) async {
  final baseline = deadlineFirst(tasks, slots);
  final baselineMetrics = evaluateSchedule(tasks, slots, baseline);

  ScheduleMetrics? aiMetrics;

  if (enableAI && tasks.isNotEmpty && slots.isNotEmpty) {
    try {
      final proposed = await requestAI();

      aiMetrics = evaluateSchedule(tasks, slots, proposed);

      final isBetterPlan = aiMetrics.valid &&
          aiMetrics.scheduledBlocks >= baselineMetrics.scheduledBlocks &&
          aiMetrics.uncoveredBlocks == 0;

      if (isBetterPlan) {
        proposed.sort((a, b) => a.slot.compareTo(b.slot));

        return ScheduleResult(
          sessions: proposed,
          baselineMetrics: baselineMetrics,
          aiMetrics: aiMetrics,
          method: 'Gemini AI',
          message: 'A valid AI study plan was generated.',
        );
      }
    } catch (_) {
      return ScheduleResult(
        sessions: baseline,
        baselineMetrics: baselineMetrics,
        aiMetrics: aiMetrics,
        method: 'Deadline-first fallback',
        message: 'AI is unavailable. The basic schedule is being used.',
      );
    }
  }

  return ScheduleResult(
    sessions: baseline,
    baselineMetrics: baselineMetrics,
    aiMetrics: aiMetrics,
    method: enableAI ? 'Deadline-first fallback' : 'Deadline-first',
    message: baselineMetrics.uncoveredBlocks > 0
        ? 'Not enough available time. Some work remains unscheduled.'
        : enableAI
            ? 'The AI plan did not pass validation.'
            : 'The basic schedule was generated.',
  );
}

class StudyCase {
  final String name;
  final List<StudyTask> tasks;
  final List<DateTime> slots;

  const StudyCase(this.name, this.tasks, this.slots);
}

List<StudyCase> sampleStudyCases() {
  final now = DateTime(2027, 1, 4, 8);

  StudyTask task(String name, int deadlineDays, int blocks) {
    return StudyTask(
      id: name,
      title: name,
      deadline: DateTime(
        now.year,
        now.month,
        now.day + deadlineDays,
        23,
        59,
      ),
      blocks: blocks,
    );
  }

  return [
    StudyCase(
      'Normal workload',
      [
        task('Math', 2, 4),
        task('English', 4, 4),
      ],
      createSlots(now, 9, 3),
    ),
    StudyCase(
      'Urgent deadlines',
      [
        task('Exam', 0, 4),
        task('Homework', 1, 4),
      ],
      createSlots(now, 9, 3),
    ),
    StudyCase(
      'Balanced workload',
      [
        task('Math', 4, 6),
        task('Science', 4, 6),
        task('Reading', 6, 4),
      ],
      createSlots(now, 9, 4),
    ),
    StudyCase(
      'Group meeting conflict',
      [
        task('Project', 2, 8),
      ],
      createSlots(
        now,
        9,
        2,
        blockedHours: [
          DateTime(2027, 1, 4, 9),
        ],
      ),
    ),
    StudyCase(
      'Infeasible workload',
      [
        task('Final exam', 0, 20),
      ],
      createSlots(now, 9, 1),
    ),
  ];
}
