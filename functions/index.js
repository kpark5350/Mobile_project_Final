
const { initializeApp } = require("firebase-admin/app");
const {
  getFirestore,
  FieldValue,
  Timestamp
} = require("firebase-admin/firestore");

const { getMessaging } = require("firebase-admin/messaging");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const {
  onDocumentCreated
} = require("firebase-functions/v2/firestore");

const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret, defineString } = require("firebase-functions/params");
const { createHash } = require("node:crypto");

initializeApp();

const db = getFirestore();
const messaging = getMessaging();

const region = "us-east1";

const geminiKey = defineSecret("GEMINI_API_KEY");

const geminiModel = defineString("GEMINI_MODEL", {
  default: "gemini-3.5-flash-lite"
});

const options = {
  region,
  maxInstances: 3
};

function currentUser(request) {
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Please log in first."
    );
  }

  return request.auth.uid;
}

function checkId(value) {
  if (
    typeof value !== "string" ||
    !/^[A-Za-z0-9_-]{1,100}$/.test(value)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid document ID."
    );
  }

  return value;
}

function requireOwner(group, uid) {
  if (group.creatorId !== uid) {
    throw new HttpsError(
      "permission-denied",
      "Only the group creator can do this."
    );
  }
}

async function notifyUser(uid, title, body, route) {
  const snapshot = await db
    .collection("users")
    .doc(uid)
    .get();

  const token = snapshot.data()?.fcmToken;

  if (!token) return;

  try {
    await messaging.send({
      token,
      notification: { title, body },
      data: { route }
    });
  } catch (error) {
    if (
      error.code === "messaging/registration-token-not-registered" ||
      error.code === "messaging/invalid-registration-token"
    ) {
      await db.runTransaction(async (transaction) => {
        const latest = await transaction.get(snapshot.ref);

        if (latest.data()?.fcmToken === token) {
          transaction.update(snapshot.ref, {
            fcmToken: FieldValue.delete()
          });
        }
      });

      return;
    }

    throw error;
  }
}

exports.createGroup = onCall(options, async (request) => {
  const uid = currentUser(request);

  const name = String(request.data?.name ?? "").trim();
  const capacity = request.data?.capacity;

  if (
    !name ||
    name.length > 80 ||
    !Number.isInteger(capacity) ||
    capacity < 2 ||
    capacity > 30
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Enter a valid group name and capacity."
    );
  }

  const groupId = createHash("sha256")
    .update(`${uid}:${name.toLowerCase()}`)
    .digest("hex");

  const groupRef = db.collection("studyGroups").doc(groupId);
  const directoryRef = db.collection("groupDirectory").doc(groupId);

  await db.runTransaction(async (transaction) => {
    const existing = await transaction.get(groupRef);

    if (existing.exists) return;

    transaction.create(groupRef, {
      groupId,
      groupName: name,
      creatorId: uid,
      memberIds: [uid],
      capacity,
      meetingAt: null,
      roomId: null,
      roomName: null,
      bookingKey: null,
      timerEndsAt: null,
      createdAt: FieldValue.serverTimestamp()
    });

    transaction.create(directoryRef, {
      groupId,
      groupName: name,
      memberCount: 1,
      capacity,
      createdAt: FieldValue.serverTimestamp()
    });
  });

  return { groupId };
});

exports.joinGroup = onCall(options, async (request) => {
  const uid = currentUser(request);
  const groupId = checkId(request.data?.groupId);

  const groupRef = db.collection("studyGroups").doc(groupId);
  const directoryRef = db.collection("groupDirectory").doc(groupId);

  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(groupRef);

    if (!snapshot.exists) {
      throw new HttpsError("not-found", "Group not found.");
    }

    const group = snapshot.data();
    const members = group.memberIds;

    if (members.includes(uid)) {
      return { joined: true, duplicate: true };
    }

    if (members.length >= group.capacity) {
      throw new HttpsError(
        "failed-precondition",
        "This study group is full."
      );
    }

    transaction.update(groupRef, {
      memberIds: [...members, uid]
    });

    transaction.update(directoryRef, {
      memberCount: members.length + 1
    });

    return { joined: true };
  });
});

exports.leaveGroup = onCall(options, async (request) => {
  const uid = currentUser(request);
  const groupId = checkId(request.data?.groupId);

  const groupRef = db.collection("studyGroups").doc(groupId);
  const directoryRef = db.collection("groupDirectory").doc(groupId);

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(groupRef);

    if (!snapshot.exists) return;

    const group = snapshot.data();

    if (group.creatorId === uid) {
      throw new HttpsError(
        "failed-precondition",
        "The creator cannot leave this group."
      );
    }

    const members = group.memberIds.filter(
      (member) => member !== uid
    );

    transaction.update(groupRef, { memberIds: members });

    transaction.update(directoryRef, {
      memberCount: members.length
    });
  });

  return { success: true };
});

exports.bookRoom = onCall(options, async (request) => {
  const uid = currentUser(request);

  const groupId = checkId(request.data?.groupId);
  const roomId = checkId(request.data?.roomId);
  const startMs = request.data?.startMs;

  const now = Date.now();

  if (
    !Number.isSafeInteger(startMs) ||
    startMs < now ||
    startMs > now + 8 * 86400000 ||
    startMs % 3600000 !== 0
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Choose a valid future hourly time slot."
    );
  }

  const groupRef = db.collection("studyGroups").doc(groupId);
  const roomRef = db.collection("resources").doc(roomId);

  const bookingKey = `${roomId}_${startMs}`;
  const bookingRef = db.collection("roomSlots").doc(bookingKey);

  await db.runTransaction(async (transaction) => {
    const groupSnapshot = await transaction.get(groupRef);
    const roomSnapshot = await transaction.get(roomRef);
    const bookingSnapshot = await transaction.get(bookingRef);

    if (!groupSnapshot.exists || !roomSnapshot.exists) {
      throw new HttpsError(
        "not-found",
        "The group or room does not exist."
      );
    }

    const group = groupSnapshot.data();
    const room = roomSnapshot.data();

    requireOwner(group, uid);

    if (
      bookingSnapshot.exists &&
      bookingSnapshot.data().groupId !== groupId
    ) {
      throw new HttpsError(
        "already-exists",
        "Schedule conflict: this room is already reserved."
      );
    }

    if (
      group.bookingKey === bookingKey &&
      bookingSnapshot.exists
    ) {
      return;
    }

    if (
      !room.updatedAt ||
      now - room.updatedAt.toMillis() >= 30 * 60000
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Room occupancy is outdated. Refresh room availability."
      );
    }

    if (
      room.availability !== true ||
      room.occupancy >= room.capacity
    ) {
      throw new HttpsError(
        "failed-precondition",
        "This study room is unavailable."
      );
    }

    if (group.capacity > room.capacity) {
      throw new HttpsError(
        "failed-precondition",
        "This room is too small for the group."
      );
    }

    if (
      group.bookingKey &&
      group.bookingKey !== bookingKey
    ) {
      transaction.delete(
        db.collection("roomSlots").doc(group.bookingKey)
      );
    }

    transaction.set(bookingRef, {
      groupId,
      roomId,
      startAt: Timestamp.fromMillis(startMs),
      endAt: Timestamp.fromMillis(startMs + 3600000)
    });

    transaction.update(groupRef, {
      meetingAt: Timestamp.fromMillis(startMs),
      roomId,
      roomName: room.name,
      bookingKey
    });
  });

  return { success: true };
});

exports.cancelBooking = onCall(options, async (request) => {
  const uid = currentUser(request);
  const groupId = checkId(request.data?.groupId);

  const groupRef = db.collection("studyGroups").doc(groupId);

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(groupRef);

    if (!snapshot.exists) {
      throw new HttpsError("not-found", "Group not found.");
    }

    const group = snapshot.data();

    requireOwner(group, uid);

    if (group.bookingKey) {
      transaction.delete(
        db.collection("roomSlots").doc(group.bookingKey)
      );
    }

    transaction.update(groupRef, {
      meetingAt: null,
      roomId: null,
      roomName: null,
      bookingKey: null
    });
  });

  return { success: true };
});

exports.startTimer = onCall(options, async (request) => {
  const uid = currentUser(request);
  const groupId = checkId(request.data?.groupId);

  const ref = db.collection("studyGroups").doc(groupId);

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);

    if (!snapshot.exists) {
      throw new HttpsError("not-found", "Group not found.");
    }

    const group = snapshot.data();

    requireOwner(group, uid);

    if (
      group.timerEndsAt &&
      group.timerEndsAt.toMillis() > Date.now()
    ) {
      return;
    }

    transaction.update(ref, {
      timerStartedAt: Timestamp.now(),
      timerEndsAt: Timestamp.fromMillis(
        Date.now() + 25 * 60000
      )
    });
  });

  return { success: true };
});

exports.stopTimer = onCall(options, async (request) => {
  const uid = currentUser(request);
  const groupId = checkId(request.data?.groupId);

  const ref = db.collection("studyGroups").doc(groupId);

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);

    if (!snapshot.exists) {
      throw new HttpsError("not-found", "Group not found.");
    }

    requireOwner(snapshot.data(), uid);

    transaction.update(ref, {
      timerStartedAt: null,
      timerEndsAt: null
    });
  });

  return { success: true };
});

exports.onTaskCreated = onDocumentCreated(
  {
    ...options,
    document: "tasks/{taskId}"
  },
  async (event) => {
    const task = event.data?.data();

    if (!task || !task.userId) return;

    await notifyUser(
      task.userId,
      "FocusNFlow",
      "A new study task has been added.",
      "plan"
    );
  }
);

exports.onGroupCreated = onDocumentCreated(
  {
    ...options,
    document: "studyGroups/{groupId}"
  },
  async () => {
    await messaging.send({
      topic: "campus_updates",
      notification: {
        title: "FocusNFlow",
        body: "A new study group is available."
      },
      data: {
        route: "groups"
      }
    });
  }
);

exports.studyReminders = onSchedule(
  {
    ...options,
    schedule: "every 60 minutes",
    timeZone: "America/New_York"
  },
  async () => {
    const now = Date.now();

    const snapshot = await db.collection("tasks")
      .where("deadline", ">=", Timestamp.fromMillis(now))
      .where(
        "deadline",
        "<=",
        Timestamp.fromMillis(now + 86400000)
      )
      .limit(300)
      .get();

    for (const document of snapshot.docs) {
      let owner = null;

      await db.runTransaction(async (transaction) => {
        const current = await transaction.get(document.ref);

        if (!current.exists) return;

        const task = current.data();

        if (
          task.status !== "pending" ||
          task.reminderSent === true ||
          task.deadline.toMillis() < now ||
          task.deadline.toMillis() > now + 86400000
        ) {
          return;
        }

        owner = task.userId;

        transaction.update(document.ref, {
          reminderSent: true
        });
      });

      if (owner) {
        try {
          await notifyUser(
            owner,
            "Study Reminder",
            "You have an assignment due within 24 hours.",
            "plan"
          );
        } catch (error) {
          console.error("Reminder delivery failed", error.code);
        }
      }
    }
  }
);

async function checkRateLimit(uid) {
  const ref = db.collection("aiRateLimits").doc(uid);
  const hour = Math.floor(Date.now() / 3600000);

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const previous = snapshot.data();

    const count = previous?.hour === hour
      ? previous.count
      : 0;

    if (count >= 20) {
      throw new HttpsError(
        "resource-exhausted",
        "Hourly AI request limit reached."
      );
    }

    transaction.set(ref, {
      hour,
      count: count + 1
    });
  });
}

exports.generatePlan = onCall(
  {
    ...options,
    secrets: [geminiKey],
    timeoutSeconds: 90
  },
  async (request) => {
    const uid = currentUser(request);

    const tasks = request.data?.tasks;
    const slots = request.data?.slots;

    const completed = request.data?.completedTaskCount;

    if (
      !Array.isArray(tasks) ||
      tasks.length < 1 ||
      tasks.length > 30 ||
      !Array.isArray(slots) ||
      slots.length < 1 ||
      slots.length > 112 ||
      !Number.isInteger(completed) ||
      completed < 0
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid study schedule input."
      );
    }

    const validTasks = tasks.every((task, index) =>
      task.id === index &&
      Number.isInteger(task.blocks) &&
      task.blocks >= 1 &&
      task.blocks <= 80 &&
      Number.isSafeInteger(task.deadlineMs)
    );

    const validSlots = slots.every((slot, index) =>
      Number.isSafeInteger(slot) &&
      (index === 0 || slot - slots[index - 1] >= 1800000)
    );

    if (!validTasks || !validSlots) {
      throw new HttpsError(
        "invalid-argument",
        "Tasks or available times are invalid."
      );
    }

    await checkRateLimit(uid);

    const input = {
      tasks: tasks.map((task) => ({
        id: task.id,
        blocks: task.blocks,
        lastEligibleSlot: slots.reduce(
          (last, slot, index) =>
            slot + 1800000 <= task.deadlineMs
              ? index
              : last,
          -1
        )
      })),
      slots: slots.map((time, index) => ({
        index,
        day: new Date(time).toISOString().slice(0, 10)
      })),
      completedTaskCount: completed
    };

    const prompt = [
      "Create a feasible student study schedule.",
      "Every session is 30 minutes.",
      "Use only the task IDs and slot indices provided.",
      "Never assign a slot twice.",
      "Never schedule beyond the task's lastEligibleSlot.",
      "Never assign more blocks than the task needs.",
      "Maximize scheduled required blocks.",
      "Spread work evenly across the available days.",
      "If the completed task count is low, prefer manageable sessions.",
      "If all work cannot fit, return only feasible sessions.",
      'Return JSON only: {"sessions":[{"task":0,"slot":0}]}',
      JSON.stringify(input)
    ].join("\n");

    try {
      const model = encodeURIComponent(geminiModel.value());

      const response = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": geminiKey.value()
          },
          body: JSON.stringify({
            contents: [
              {
                role: "user",
                parts: [{ text: prompt }]
              }
            ],
            generationConfig: {
              responseMimeType: "application/json"
            }
          }),
          signal: AbortSignal.timeout(70000)
        }
      );

      if (!response.ok) {
        throw new Error(`Gemini HTTP ${response.status}`);
      }

      const result = await response.json();

      const text = result.candidates?.[0]?.content?.parts
        ?.filter((part) => !part.thought)
        ?.map((part) => part.text ?? "")
        ?.join("");

      const parsed = JSON.parse(text);

      if (
        !Array.isArray(parsed.sessions) ||
        parsed.sessions.length > 224 ||
        !parsed.sessions.every((session) =>
          Number.isInteger(session.task) &&
          Number.isInteger(session.slot)
        )
      ) {
        throw new Error("Invalid AI response");
      }

      return {
        sessions: parsed.sessions.map((session) => ({
          task: session.task,
          slot: session.slot
        }))
      };
    } catch (error) {
      console.error("AI generation failed", error.message);

      throw new HttpsError(
        "unavailable",
        "AI service unavailable. Use the basic schedule."
      );
    }
  }
);
