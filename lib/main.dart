import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';
import 'study_scheduler.dart';

final auth = FirebaseAuth.instance;
final db = FirebaseFirestore.instance;
final analytics = FirebaseAnalytics.instance;
final remoteConfig = FirebaseRemoteConfig.instance;

const primaryColor = Color(0xFF4F46E5);

String get uid => auth.currentUser!.uid;

Future<void>? googleInitialization;

@pragma('vm:entry-point')
Future<void> backgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
  PlatformDispatcher.instance.onError = (error, stack) {
    unawaited(
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true),
    );
    return true;
  };

  FirebaseMessaging.onBackgroundMessage(backgroundMessage);

  await remoteConfig.setDefaults({
    'ai_enabled': true,
    'welcome_message': 'Make time for what matters.',
  });

  await remoteConfig.setConfigSettings(
    RemoteConfigSettings(
      fetchTimeout: const Duration(seconds: 10),
      minimumFetchInterval: const Duration(minutes: 1),
    ),
  );

  unawaited(
    remoteConfig
        .fetchAndActivate()
        .then<void>((_) {})
        .catchError((Object _) {}),
  );

  runApp(const FocusNFlowApp());
}

Future<void> track(String name, [Map<String, Object>? parameters]) async {
  try {
    await analytics.logEvent(name: name, parameters: parameters);
  } catch (_) {}
}

String errorMessage(Object error) {
  if (error is FirebaseAuthException) {
    return error.message ?? 'Authentication failed.';
  }

  if (error is FirebaseException) {
    if (error.code == 'permission-denied') {
      return 'Request not allowed. The group may be full or the data may have changed.';
    }
    return error.message ?? 'Unable to complete the request.';
  }

  if (error is StateError) return error.message.toString();

  return error.toString();
}

void notify(BuildContext context, String message) {
  if (!context.mounted) return;

  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> perform(
  BuildContext context,
  Future<void> Function() callback,
) async {
  try {
    await callback();
  } catch (error) {
    if (context.mounted) notify(context, errorMessage(error));
  }
}

String formatDate(DateTime date) {
  return '${date.month}/${date.day}/${date.year}';
}

String formatTime(DateTime date) {
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour < 12 ? 'AM' : 'PM';

  return '$hour:$minute $period';
}

String dateTimeLabel(DateTime date) =>
    '${formatDate(date)} ${formatTime(date)}';

DateTime readDate(dynamic value) {
  return (value as Timestamp).toDate();
}

InputDecoration inputStyle(String label, [IconData? icon]) {
  return InputDecoration(
    labelText: label,
    prefixIcon: icon == null ? null : Icon(icon),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    filled: true,
    fillColor: Colors.white,
  );
}

class FocusNFlowApp extends StatelessWidget {
  const FocusNFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FocusNFlow',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: primaryColor),
        scaffoldBackgroundColor: const Color(0xFFF6F7FB),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: StreamBuilder<User?>(
        stream: auth.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          if (snapshot.data == null) {
            return const LoginScreen();
          }

          return MainScreen(
            key: ValueKey(snapshot.data!.uid),
            user: snapshot.data!,
          );
        },
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const SectionTitle(this.title, this.subtitle, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 5),
          Text(subtitle, style: TextStyle(color: Colors.grey.shade700)),
        ],
      ),
    );
  }
}

class EmptyMessage extends StatelessWidget {
  final String message;
  final IconData icon;

  const EmptyMessage(
    this.message, {
    super.key,
    this.icon = Icons.inbox_outlined,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(icon, size: 42, color: Colors.grey),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController();
  final password = TextEditingController();

  bool busy = false;
  bool register = false;
  bool hidePassword = true;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!email.text.trim().contains('@') || password.text.length < 6) {
      notify(
        context,
        'Enter a valid email and a password of at least 6 characters.',
      );
      return;
    }

    setState(() => busy = true);

    await perform(context, () async {
      if (register) {
        await auth.createUserWithEmailAndPassword(
          email: email.text.trim(),
          password: password.text,
        );
        await track('sign_up', {'method': 'email'});
      } else {
        await auth.signInWithEmailAndPassword(
          email: email.text.trim(),
          password: password.text,
        );
        await track('login', {'method': 'email'});
      }
    });

    if (mounted) {
      setState(() => busy = false);
    }
  }

  Future<void> googleLogin() async {
    setState(() => busy = true);

    await perform(context, () async {
      googleInitialization ??= GoogleSignIn.instance.initialize();

      await googleInitialization;

      final user = await GoogleSignIn.instance.authenticate();

      final token = user.authentication.idToken;

      if (token == null) {
        throw StateError('Google ID token is unavailable.');
      }

      await auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: token),
      );

      await track('login', {'method': 'google'});
    });

    if (mounted) {
      setState(() => busy = false);
    }
  }

  Future<void> resetPassword() async {
    if (!email.text.trim().contains('@')) {
      notify(context, 'Enter your email first.');
      return;
    }

    await perform(context, () async {
      await auth.sendPasswordResetEmail(email: email.text.trim());

      if (mounted) {
        notify(context, 'Password reset email sent.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(26),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.school_rounded,
                    size: 76,
                    color: primaryColor,
                  ),
                  const SizedBox(height: 15),
                  const Text(
                    'FocusNFlow',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.bold,
                      color: primaryColor,
                    ),
                  ),
                  const Text(
                    'Campus Study Organizer',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 42),
                  Text(
                    register ? 'Create your account' : 'Welcome back!',
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: inputStyle('Email', Icons.email_outlined),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: password,
                    obscureText: hidePassword,
                    decoration: inputStyle('Password', Icons.lock_outline)
                        .copyWith(
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => hidePassword = !hidePassword),
                            icon: Icon(
                              hidePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: busy ? null : resetPassword,
                      child: const Text('Forgot password?'),
                    ),
                  ),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      busy
                          ? 'Please wait...'
                          : register
                          ? 'Sign Up'
                          : 'Login',
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: busy ? null : googleLogin,
                    child: const Text('Continue with Google'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() => register = !register),
                    child: Text(
                      register
                          ? 'Already have an account? Login'
                          : 'New here? Create an account',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  final User user;

  const MainScreen({super.key, required this.user});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int page = 0;
  bool ready = false;
  String? setupError;

  StreamSubscription<RemoteMessage>? foreground;
  StreamSubscription<RemoteMessage>? opened;
  StreamSubscription<String>? tokenRefresh;
  StreamSubscription<RemoteConfigUpdate>? configUpdates;

  final titles = ['Home', 'Study Planner', 'Study Groups', 'Campus Resources'];

  @override
  void initState() {
    super.initState();
    initializeProfile();
  }

  Future<void> initializeProfile() async {
    try {
      final ref = db.collection('users').doc(widget.user.uid);
      final snapshot = await ref.get();

      if (!snapshot.exists) {
        await ref.set({
          'userId': widget.user.uid,
          'name':
              widget.user.displayName ??
              widget.user.email?.split('@').first ??
              'Student',
          'email': widget.user.email ?? '',
          'availableHours': 3,
          'startHour': 17,
          'role': 'student',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      if (!mounted) return;

      setState(() {
        ready = true;
        setupError = null;
      });

      unawaited(setupServices());
    } catch (error) {
      if (mounted) {
        setState(() {
          setupError = errorMessage(error);
        });
      }
    }
  }

  Future<void> setupServices() async {
    if (!mounted) return;

    configUpdates = remoteConfig.onConfigUpdated.listen((event) async {
      try {
        await remoteConfig.activate();

        if (mounted) {
          setState(() {});
        }
      } catch (_) {}
    }, onError: (Object _) {});

    foreground = FirebaseMessaging.onMessage.listen((message) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            message.notification?.body ?? 'You have a study update.',
          ),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () => openNotification(message),
          ),
        ),
      );
    });

    opened = FirebaseMessaging.onMessageOpenedApp.listen(openNotification);

    try {
      final permission = await FirebaseMessaging.instance.requestPermission();

      if (!mounted) return;

      if (permission.authorizationStatus == AuthorizationStatus.authorized ||
          permission.authorizationStatus == AuthorizationStatus.provisional) {
        final token = await FirebaseMessaging.instance.getToken();

        if (token != null && auth.currentUser?.uid == widget.user.uid) {
          await db.collection('users').doc(widget.user.uid).update({
            'fcmToken': token,
          });
        }

        await FirebaseMessaging.instance.subscribeToTopic('campus_updates');

        tokenRefresh = FirebaseMessaging.instance.onTokenRefresh.listen((
          value,
        ) {
          if (auth.currentUser?.uid == widget.user.uid) {
            db
                .collection('users')
                .doc(widget.user.uid)
                .update({'fcmToken': value})
                .catchError((Object _) {});
          }
        });
      }

      final message = await FirebaseMessaging.instance.getInitialMessage();

      if (message != null) {
        openNotification(message);
      }
    } catch (_) {}
  }

  void openNotification(RemoteMessage message) {
    if (!mounted) return;

    final route = message.data['route'];

    setState(() {
      page = route == 'groups'
          ? 2
          : route == 'resources'
          ? 3
          : 1;
    });
  }

  @override
  void dispose() {
    foreground?.cancel();
    opened?.cancel();
    tokenRefresh?.cancel();
    configUpdates?.cancel();
    super.dispose();
  }

  void changePage(int value) {
    setState(() => page = value);

    unawaited(track('screen_view', {'screen_name': titles[value]}));
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return Scaffold(
        body: Center(
          child: setupError == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(setupError!),
                      FilledButton(
                        onPressed: initializeProfile,
                        child: const Text('Retry'),
                      ),
                      TextButton(
                        onPressed: () => auth.signOut(),
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('users').doc(widget.user.uid).snapshots(),
      builder: (context, snapshot) {
        final profile = snapshot.data?.data() ?? {};

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'FocusNFlow',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: primaryColor,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.person_outline),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ProfileScreen(profile: profile),
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: IndexedStack(
              index: page,
              children: [
                HomeScreen(profile: profile, openPlanner: () => changePage(1)),
                PlannerScreen(profile: profile),
                const GroupsScreen(),
                ResourcesScreen(admin: profile['role'] == 'admin'),
              ],
            ),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: page,
            onDestinationSelected: changePage,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Home',
              ),
              NavigationDestination(icon: Icon(Icons.checklist), label: 'Plan'),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                label: 'Groups',
              ),
              NavigationDestination(
                icon: Icon(Icons.local_library_outlined),
                label: 'Resources',
              ),
            ],
          ),
        );
      },
    );
  }
}

Query<Map<String, dynamic>> myTasks() {
  return db
      .collection('tasks')
      .where('userId', isEqualTo: uid)
      .orderBy('deadline');
}

class HomeScreen extends StatelessWidget {
  final Map<String, dynamic> profile;
  final VoidCallback openPlanner;

  const HomeScreen({
    super.key,
    required this.profile,
    required this.openPlanner,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: myTasks().snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyMessage(errorMessage(snapshot.error!));
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final tasks = snapshot.data!.docs;
        final pending = tasks
            .where((doc) => doc.data()['status'] != 'completed')
            .toList();

        final completed = tasks.length - pending.length;

        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            SectionTitle(
              'Hi, ${profile['name'] ?? 'Student'}!',
              remoteConfig.getString('welcome_message'),
            ),
            if (snapshot.data!.metadata.isFromCache)
              const Text('Offline: showing saved data'),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: primaryColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Your study progress',
                    style: TextStyle(color: Colors.white, fontSize: 19),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '$completed / ${tasks.length} tasks',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 29,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: tasks.isEmpty ? 0 : completed / tasks.length,
                    color: Colors.white,
                    backgroundColor: Colors.white30,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.pending_actions,
                            color: primaryColor,
                          ),
                          Text(
                            '${pending.length}',
                            style: const TextStyle(fontSize: 27),
                          ),
                          const Text('Pending'),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.check_circle_outline,
                            color: Colors.green,
                          ),
                          Text(
                            '$completed',
                            style: const TextStyle(fontSize: 27),
                          ),
                          const Text('Completed'),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const Text(
              'Upcoming tasks',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            if (pending.isEmpty)
              const EmptyMessage('You have no pending tasks.'),
            for (final doc in pending.take(4))
              Card(
                child: ListTile(
                  leading: const Icon(Icons.assignment_outlined),
                  title: Text(doc.data()['title'].toString()),
                  subtitle: Text(
                    'Due ${formatDate(readDate(doc.data()['deadline']))}',
                  ),
                ),
              ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: openPlanner,
              child: const Text('View Study Plan'),
            ),
          ],
        );
      },
    );
  }
}

class PlannerScreen extends StatelessWidget {
  final Map<String, dynamic> profile;

  const PlannerScreen({super.key, required this.profile});

  Future<void> editTask(
    BuildContext context, [
    DocumentSnapshot<Map<String, dynamic>>? document,
  ]) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => TaskEditor(initial: document?.data()),
    );

    if (result == null || !context.mounted) return;

    await perform(context, () async {
      final ref = document?.reference ?? db.collection('tasks').doc();

      await ref.set({
        ...result,
        'taskId': ref.id,
        'userId': uid,
        'status': document?.data()?['status'] ?? 'pending',
        'reminderSent': false,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await track(document == null ? 'task_created' : 'task_updated');

      if (context.mounted) {
        notify(context, 'Task saved.');
      }
    });
  }

  Future<void> removeTask(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete task?'),
        content: Text(doc.data()['title'].toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && context.mounted) {
      await perform(context, () async {
        await doc.reference.delete();
        await track('task_deleted');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: myTasks().snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyMessage(errorMessage(snapshot.error!));
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final tasks = snapshot.data!.docs;

        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SectionTitle(
              'Study Planner',
              'Keep track of assignments and deadlines.',
            ),
            if (snapshot.data!.metadata.isFromCache)
              const Text('Offline: showing saved tasks'),
            FilledButton.icon(
              onPressed: () => editTask(context),
              icon: const Icon(Icons.add),
              label: const Text('Add Task'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AIPlannerScreen(profile: profile),
                ),
              ),
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Generate Study Plan'),
            ),
            const SizedBox(height: 20),
            if (tasks.isEmpty)
              const EmptyMessage(
                'Add your first assignment.',
                icon: Icons.assignment_outlined,
              ),
            for (final doc in tasks)
              Card(
                child: ListTile(
                  leading: Checkbox(
                    value: doc.data()['status'] == 'completed',
                    onChanged: (value) => perform(context, () async {
                      await doc.reference.update({
                        'status': value == true ? 'completed' : 'pending',
                        'completedAt': value == true
                            ? FieldValue.serverTimestamp()
                            : null,
                      });

                      if (value == true) {
                        await track('task_completed');
                      }
                    }),
                  ),
                  title: Text(
                    doc.data()['title'].toString(),
                    style: TextStyle(
                      decoration: doc.data()['status'] == 'completed'
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                    ),
                  ),
                  subtitle: Text(
                    '${formatDate(readDate(doc.data()['deadline']))}'
                    ' • ${doc.data()['estimatedHours']} hr',
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') {
                        editTask(context, doc);
                      } else {
                        removeTask(context, doc);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class TaskEditor extends StatefulWidget {
  final Map<String, dynamic>? initial;

  const TaskEditor({super.key, this.initial});

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  late final TextEditingController title;
  late final TextEditingController hours;
  late DateTime deadline;

  @override
  void initState() {
    super.initState();

    title = TextEditingController(
      text: widget.initial?['title']?.toString() ?? '',
    );

    hours = TextEditingController(
      text: widget.initial?['estimatedHours']?.toString() ?? '1',
    );

    deadline = widget.initial?['deadline'] == null
        ? DateTime.now().add(const Duration(days: 1))
        : readDate(widget.initial!['deadline']);
  }

  @override
  void dispose() {
    title.dispose();
    hours.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'Add Task' : 'Edit Task'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              maxLength: 100,
              decoration: inputStyle('Assignment name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: hours,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: inputStyle('Estimated hours'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);

                final picked = await showDatePicker(
                  context: context,
                  initialDate: deadline.isBefore(today) ? today : deadline,
                  firstDate: today,
                  lastDate: DateTime(now.year + 5),
                );

                if (picked != null) {
                  setState(() => deadline = picked);
                }
              },
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(formatDate(deadline)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final estimated = double.tryParse(hours.text);

            if (title.text.trim().isEmpty ||
                estimated == null ||
                !estimated.isFinite ||
                estimated < 0.5 ||
                estimated > 40 ||
                estimated * 2 != (estimated * 2).roundToDouble()) {
              notify(
                context,
                'Enter a title and 0.5–40 hours in 30-minute increments.',
              );
              return;
            }

            Navigator.pop(context, {
              'title': title.text.trim(),
              'estimatedHours': estimated,
              'deadline': Timestamp.fromDate(
                DateTime(
                  deadline.year,
                  deadline.month,
                  deadline.day,
                  23,
                  59,
                  59,
                ),
              ),
            });
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

DocumentReference<Map<String, dynamic>> groupRef(String id) =>
    db.collection('studyGroups').doc(id);

DocumentReference<Map<String, dynamic>> directoryRef(String id) =>
    db.collection('groupDirectory').doc(id);

DocumentReference<Map<String, dynamic>> slotRef(String id) =>
    db.collection('roomSlots').doc(id);

Future<void> createStudyGroup(Map<String, dynamic> input) async {
  final user = uid;
  final name = (input['name'] as String).trim();
  final capacity = input['capacity'] as int;
  if (name.isEmpty || name.length > 80 || capacity < 2 || capacity > 30) {
    throw StateError('Enter a valid group name and capacity.');
  }
  final id = sha256
      .convert(utf8.encode('$user:${name.toLowerCase()}'))
      .toString();
  final directory = directoryRef(id);
  await db.runTransaction((transaction) async {
    final existing = await transaction.get(directory);
    if (existing.exists) throw StateError('You already created this group.');
    transaction.set(groupRef(id), {
      'groupId': id,
      'groupName': name,
      'creatorId': user,
      'memberIds': [user],
      'capacity': capacity,
      'meetingAt': null,
      'roomId': null,
      'roomName': null,
      'bookingKey': null,
      'timerStartedAt': null,
      'timerEndsAt': null,
      'createdAt': FieldValue.serverTimestamp(),
    });
    transaction.set(directory, {
      'groupId': id,
      'groupName': name,
      'memberCount': 1,
      'capacity': capacity,
      'createdAt': FieldValue.serverTimestamp(),
    });
  });
}

Future<void> joinStudyGroup(String id) async {
  final user = uid;
  final batch = db.batch();
  batch.update(groupRef(id), {
    'memberIds': FieldValue.arrayUnion([user]),
  });
  batch.update(directoryRef(id), {'memberCount': FieldValue.increment(1)});
  await batch.commit();
}

Future<void> leaveStudyGroup(String id) async {
  final user = uid;
  final batch = db.batch();
  batch.update(groupRef(id), {
    'memberIds': FieldValue.arrayRemove([user]),
  });
  batch.update(directoryRef(id), {'memberCount': FieldValue.increment(-1)});
  await batch.commit();
}

Map<String, dynamic> ownedGroup(
  DocumentSnapshot<Map<String, dynamic>> snapshot,
  String user,
) {
  final group = snapshot.data();
  if (group == null) throw StateError('Group not found.');
  if (group['creatorId'] != user) {
    throw StateError('Only the group creator can do this.');
  }
  return group;
}

Future<void> reserveStudyRoom(String id, String roomId, int startMs) async {
  final user = uid;
  final start = DateTime.fromMillisecondsSinceEpoch(startMs);
  final now = DateTime.now();
  if (!start.isAfter(now) ||
      start.isAfter(now.add(const Duration(days: 8))) ||
      startMs % 3600000 != 0) {
    throw StateError('Choose a valid future hourly time slot.');
  }
  final group = groupRef(id);
  final room = db.collection('resources').doc(roomId);
  final key = '${roomId}_$startMs';
  final booking = slotRef(key);
  await db.runTransaction((transaction) async {
    final groupData = ownedGroup(await transaction.get(group), user);
    final roomData = (await transaction.get(room)).data();
    final existing = await transaction.get(booking);
    final oldKey = groupData['bookingKey'] as String?;
    if (existing.exists) {
      if (oldKey == key && existing.data()?['groupId'] == id) return;
      throw StateError('Schedule conflict: this room is already reserved.');
    }
    if (roomData == null) throw StateError('Room not found.');
    if (staleRoom(roomData)) {
      throw StateError(
        'Room occupancy is outdated. Ask an admin to refresh it.',
      );
    }
    if (roomData['availability'] != true ||
        (roomData['occupancy'] as num) >= (roomData['capacity'] as num)) {
      throw StateError('This study room is unavailable.');
    }
    if ((groupData['capacity'] as num) > (roomData['capacity'] as num)) {
      throw StateError('This room is too small for the group.');
    }
    if (oldKey != null && oldKey != key) transaction.delete(slotRef(oldKey));
    transaction.set(booking, {
      'groupId': id,
      'roomId': roomId,
      'startAt': Timestamp.fromDate(start),
      'endAt': Timestamp.fromDate(start.add(const Duration(hours: 1))),
    });
    transaction.update(group, {
      'meetingAt': Timestamp.fromDate(start),
      'roomId': roomId,
      'roomName': roomData['name'],
      'bookingKey': key,
    });
  });
}

Future<void> cancelStudyRoom(String id) async {
  final user = uid;
  final group = groupRef(id);
  await db.runTransaction((transaction) async {
    final data = ownedGroup(await transaction.get(group), user);
    final key = data['bookingKey'] as String?;
    if (key == null) return;
    transaction.delete(slotRef(key));
    transaction.update(group, {
      'meetingAt': null,
      'roomId': null,
      'roomName': null,
      'bookingKey': null,
    });
  });
}

Future<void> changeGroupTimer(String id, bool start) async {
  final user = uid;
  final ref = groupRef(id);
  await db.runTransaction((transaction) async {
    final data = ownedGroup(await transaction.get(ref), user);
    final now = DateTime.now();
    final previous = data['timerEndsAt'];
    if (start && previous is Timestamp && previous.toDate().isAfter(now))
      return;
    transaction.update(ref, {
      'timerStartedAt': start ? FieldValue.serverTimestamp() : null,
      'timerEndsAt': start
          ? Timestamp.fromDate(now.add(const Duration(minutes: 25)))
          : null,
    });
  });
}

class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key});

  Future<void> createGroup(BuildContext context) async {
    final name = TextEditingController();
    final capacity = TextEditingController(text: '5');

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Create Study Group'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: inputStyle('Group name')),
            const SizedBox(height: 12),
            TextField(
              controller: capacity,
              keyboardType: TextInputType.number,
              decoration: inputStyle('Maximum members'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final limit = int.tryParse(capacity.text);

              if (name.text.trim().isEmpty ||
                  name.text.trim().length > 80 ||
                  limit == null ||
                  limit < 2 ||
                  limit > 30) {
                notify(
                  context,
                  'Enter a group name and capacity from 2 to 30.',
                );
                return;
              }

              Navigator.pop(dialog, {
                'name': name.text.trim(),
                'capacity': limit,
              });
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    name.dispose();
    capacity.dispose();

    if (result == null || !context.mounted) return;

    await perform(context, () async {
      await createStudyGroup(result);
      await track('group_created');

      if (context.mounted) {
        notify(context, 'Study group created.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db
          .collection('studyGroups')
          .where('memberIds', arrayContains: uid)
          .snapshots(),
      builder: (context, membership) {
        if (membership.hasError) {
          return EmptyMessage(errorMessage(membership.error!));
        }

        if (!membership.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final joined = membership.data!.docs.map((doc) => doc.id).toSet();

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db
              .collection('groupDirectory')
              .orderBy('groupName')
              .snapshots(includeMetadataChanges: true),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return EmptyMessage(errorMessage(snapshot.error!));
            }

            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final groups = snapshot.data!.docs;

            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SectionTitle(
                  'Study Groups',
                  'Find classmates and study together.',
                ),
                if (snapshot.data!.metadata.isFromCache)
                  const Text('Offline: showing saved groups'),
                FilledButton.icon(
                  onPressed: () => createGroup(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Create Group'),
                ),
                const SizedBox(height: 20),
                if (groups.isEmpty) const EmptyMessage('No study groups yet.'),
                for (final group in groups)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.data()['groupName'].toString(),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${group.data()['memberCount']} / '
                            '${group.data()['capacity']} members',
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: joined.contains(group.id)
                                ? OutlinedButton(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => GroupDetailScreen(
                                          groupId: group.id,
                                        ),
                                      ),
                                    ),
                                    child: const Text('Open Group'),
                                  )
                                : FilledButton(
                                    onPressed: () => perform(context, () async {
                                      await joinStudyGroup(group.id);

                                      await track('group_joined');

                                      if (context.mounted) {
                                        notify(
                                          context,
                                          'You joined the group.',
                                        );
                                      }
                                    }),
                                    child: const Text('Join'),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class GroupDetailScreen extends StatefulWidget {
  final String groupId;

  const GroupDetailScreen({super.key, required this.groupId});

  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen> {
  Timer? ticker;

  @override
  void initState() {
    super.initState();

    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  Future<void> bookRoom() async {
    await perform(context, () async {
      final resources = await db
          .collection('resources')
          .get(const GetOptions(source: Source.server));

      if (!mounted) return;

      final rooms = resources.docs;

      if (rooms.isEmpty) {
        notify(context, 'No rooms have been added.');
        return;
      }

      final result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => RoomBookingDialog(rooms: rooms),
      );

      if (result == null || !mounted) return;

      await reserveStudyRoom(
        widget.groupId,
        result['roomId'] as String,
        result['startMs'] as int,
      );

      await track('room_booked');

      if (mounted) {
        notify(context, 'Group meeting scheduled.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db
          .collection('studyGroups')
          .doc(widget.groupId)
          .snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();

        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Study Group')),
            body: EmptyMessage(errorMessage(snapshot.error!)),
          );
        }

        if (data == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Study Group')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        final owner = data['creatorId'] == uid;

        final end = data['timerEndsAt'] is Timestamp
            ? readDate(data['timerEndsAt'])
            : null;

        final seconds = end == null
            ? 0
            : end.difference(DateTime.now()).inSeconds.clamp(0, 3600);

        final timerText =
            '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
            '${(seconds % 60).toString().padLeft(2, '0')}';

        return Scaffold(
          appBar: AppBar(title: Text(data['groupName'].toString())),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (snapshot.data!.metadata.isFromCache)
                const Text('Offline: timer uses the last saved end time'),
              SectionTitle(
                data['groupName'].toString(),
                '${(data['memberIds'] as List).length} members',
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Group meeting',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(data['roomName']?.toString() ?? 'No room scheduled'),
                      if (data['meetingAt'] is Timestamp)
                        Text(dateTimeLabel(readDate(data['meetingAt']))),
                      if (owner)
                        FilledButton(
                          onPressed: bookRoom,
                          child: const Text('Schedule Room'),
                        ),
                      if (owner && data['meetingAt'] != null)
                        TextButton(
                          onPressed: () => perform(context, () async {
                            await cancelStudyRoom(widget.groupId);
                          }),
                          child: const Text('Cancel Meeting'),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Text(
                        'Shared Focus Timer',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        timerText,
                        style: const TextStyle(
                          color: primaryColor,
                          fontSize: 52,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text('25-minute study session'),
                      const SizedBox(height: 18),
                      if (owner)
                        FilledButton(
                          onPressed: seconds > 0
                              ? null
                              : () => perform(context, () async {
                                  await changeGroupTimer(widget.groupId, true);

                                  await track('timer_started');
                                }),
                          child: const Text('Start Focus Session'),
                        ),
                      if (owner && seconds > 0)
                        TextButton(
                          onPressed: () => perform(context, () async {
                            await changeGroupTimer(widget.groupId, false);
                          }),
                          child: const Text('Stop Timer'),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              if (!owner)
                OutlinedButton(
                  onPressed: () => perform(context, () async {
                    await leaveStudyGroup(widget.groupId);

                    if (context.mounted) Navigator.pop(context);
                  }),
                  child: const Text('Leave Group'),
                ),
            ],
          ),
        );
      },
    );
  }
}

bool staleRoom(Map<String, dynamic> room) {
  final value = room['updatedAt'];

  return value is! Timestamp ||
      DateTime.now().difference(value.toDate()).inMinutes >= 30;
}

class RoomBookingDialog extends StatefulWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> rooms;

  const RoomBookingDialog({super.key, required this.rooms});

  @override
  State<RoomBookingDialog> createState() => _RoomBookingDialogState();
}

class _RoomBookingDialogState extends State<RoomBookingDialog> {
  String? roomId;
  DateTime date = DateTime.now().add(const Duration(days: 1));
  int hour = 10;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Schedule Study Room'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButton<String>(
              isExpanded: true,
              value: roomId,
              hint: const Text('Select room'),
              items: [
                for (final room in widget.rooms)
                  DropdownMenuItem(
                    value: room.id,
                    enabled:
                        room.data()['availability'] == true &&
                        !staleRoom(room.data()),
                    child: Text(
                      room.data()['name'].toString(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => roomId = value),
            ),
            OutlinedButton(
              onPressed: () async {
                final now = DateTime.now();

                final picked = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(now.year, now.month, now.day),
                  lastDate: now.add(const Duration(days: 7)),
                );

                if (picked != null) {
                  setState(() => date = picked);
                }
              },
              child: Text(formatDate(date)),
            ),
            DropdownButton<int>(
              value: hour,
              isExpanded: true,
              items: [
                for (var h = 8; h <= 20; h++)
                  DropdownMenuItem(
                    value: h,
                    child: Text(formatTime(DateTime(2027, 1, 1, h))),
                  ),
              ],
              onChanged: (value) => setState(() => hour = value!),
            ),
            const Text('Room reservation duration: 1 hour'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: roomId == null
              ? null
              : () {
                  final start = DateTime(date.year, date.month, date.day, hour);

                  if (start.isBefore(DateTime.now())) {
                    notify(context, 'Choose a future time.');
                    return;
                  }

                  Navigator.pop(context, {
                    'roomId': roomId,
                    'startMs': start.millisecondsSinceEpoch,
                  });
                },
          child: const Text('Reserve'),
        ),
      ],
    );
  }
}

class ResourcesScreen extends StatelessWidget {
  final bool admin;

  const ResourcesScreen({super.key, required this.admin});

  Future<void> addDemoRooms(BuildContext context) async {
    await perform(context, () async {
      final batch = db.batch();

      final rooms = [
        ['demo_room_a', 'Demo Library Room A', 'Library, Floor 2'],
      ];

      for (final room in rooms) {
        batch.set(db.collection('resources').doc(room[0]), {
          'resourceId': room[0],
          'name': room[1],
          'location': room[2],
          'availability': true,
          'capacity': 6,
          'occupancy': 0,
          'demoData': true,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await batch.commit();

      if (context.mounted) {
        notify(context, 'Demo rooms are ready.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db
          .collection('resources')
          .orderBy('name')
          .snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyMessage(errorMessage(snapshot.error!));
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SectionTitle(
              'Campus Resources',
              'Find available places to study.',
            ),
            if (snapshot.data!.metadata.isFromCache)
              const Text('Offline: occupancy may be outdated'),
            if (admin)
              TextButton(
                onPressed: () => addDemoRooms(context),
                child: const Text('Initialize / Refresh Demo Rooms'),
              ),
            const SizedBox(height: 16),
            if (snapshot.data!.docs.isEmpty)
              const EmptyMessage('No campus resources available.'),
            for (final doc in snapshot.data!.docs)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.local_library_outlined,
                            color: primaryColor,
                            size: 30,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              doc.data()['name'].toString(),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(doc.data()['location'].toString()),
                      const SizedBox(height: 8),
                      Text(
                        'Occupancy: ${doc.data()['occupancy']} / '
                        '${doc.data()['capacity']}',
                      ),
                      Text(
                        staleRoom(doc.data())
                            ? 'Occupancy outdated — check again'
                            : doc.data()['availability'] == true
                            ? 'Available'
                            : 'Unavailable',
                        style: TextStyle(
                          color: staleRoom(doc.data())
                              ? Colors.orange.shade800
                              : doc.data()['availability'] == true
                              ? Colors.green
                              : Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (doc.data()['updatedAt'] is Timestamp)
                        Text(
                          'Updated: ${dateTimeLabel(readDate(doc.data()['updatedAt']))}',
                        ),
                      if (doc.data()['demoData'] == true)
                        const Text('Demonstration data'),
                      if (admin)
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: () => perform(context, () async {
                                await doc.reference.update({
                                  'availability': true,
                                  'occupancy': 0,
                                  'updatedAt': FieldValue.serverTimestamp(),
                                });
                              }),
                              child: const Text('Mark Available'),
                            ),
                            TextButton(
                              onPressed: () => perform(context, () async {
                                await doc.reference.update({
                                  'availability': false,
                                  'occupancy': doc.data()['capacity'],
                                  'updatedAt': FieldValue.serverTimestamp(),
                                });
                              }),
                              child: const Text('Mark Full'),
                            ),
                            TextButton(
                              onPressed: () => perform(context, () async {
                                await doc.reference.update({
                                  'updatedAt': Timestamp.fromDate(
                                    DateTime.now().subtract(
                                      const Duration(hours: 1),
                                    ),
                                  ),
                                });
                              }),
                              child: const Text('Simulate Stale'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class AIPlannerScreen extends StatefulWidget {
  final Map<String, dynamic> profile;

  const AIPlannerScreen({super.key, required this.profile});

  @override
  State<AIPlannerScreen> createState() => _AIPlannerScreenState();
}

class _AIPlannerScreenState extends State<AIPlannerScreen> {
  bool busy = false;
  bool testing = false;

  List<StudyTask> tasks = [];
  List<DateTime> slots = [];
  ScheduleResult? result;

  final evaluation = <Map<String, dynamic>>[];

  Future<List<StudySession>> unavailableAI() async {
    throw StateError('Gemini AI is not connected.');
  }

  Future<void> generate({bool forceFallback = false}) async {
    setState(() => busy = true);

    await perform(context, () async {
      final taskSnapshot = await myTasks().get();

      final active = taskSnapshot.docs
          .where((doc) => doc.data()['status'] != 'completed')
          .toList();

      if (active.isEmpty) {
        throw StateError('Add a pending task first.');
      }

      final input = active
          .map(
            (doc) => StudyTask(
              id: doc.id,
              title: doc.data()['title'].toString(),
              deadline: readDate(doc.data()['deadline']),
              blocks: ((doc.data()['estimatedHours'] as num) * 2).round(),
            ),
          )
          .toList();

      final groups = await db
          .collection('studyGroups')
          .where('memberIds', arrayContains: uid)
          .get();

      final blocked = groups.docs
          .where((doc) => doc.data()['meetingAt'] is Timestamp)
          .map((doc) => readDate(doc.data()['meetingAt']))
          .toList();

      final available = createSlots(
        DateTime.now(),
        (widget.profile['startHour'] as num?)?.toInt() ?? 17,
        (widget.profile['availableHours'] as num?)?.toInt() ?? 3,
        blockedHours: blocked,
      );

      final output = await generateStudyPlan(
        tasks: input,
        slots: available,
        enableAI: forceFallback,
        requestAI: unavailableAI,
      );

      if (!mounted) return;

      setState(() {
        tasks = input;
        slots = available;
        result = output;
      });

      final ref = db.collection('studyPlans').doc();

      await ref.set({
        'planId': ref.id,
        'userId': uid,
        'method': output.method,
        'suggestedSessions': [
          for (final session in output.sessions)
            {
              'taskId': input[session.task].id,
              'title': input[session.task].title,
              'start': Timestamp.fromDate(available[session.slot]),
              'minutes': 30,
            },
        ],
        'baselineMetrics': output.baselineMetrics.toJson(),
        'aiMetrics': output.aiMetrics?.toJson(),
        'createdAt': FieldValue.serverTimestamp(),
      });

      await track('plan_generated', {'method': output.method});

      if (mounted) {
        notify(context, 'Study plan saved.');
      }
    });

    if (mounted) {
      setState(() => busy = false);
    }
  }

  Future<void> runEvaluation() async {
    setState(() {
      testing = true;
      evaluation.clear();
    });

    await perform(context, () async {
      for (final sample in sampleStudyCases()) {
        if (!mounted) return;

        final output = await generateStudyPlan(
          tasks: sample.tasks,
          slots: sample.slots,
          enableAI: false,
          requestAI: unavailableAI,
        );

        if (!mounted) return;

        setState(() {
          evaluation.add({
            'name': sample.name,
            'method': output.method,
            'baseline': output.baselineMetrics.toJson(),
            'ai': output.aiMetrics?.toJson(),
            'message': output.message,
          });
        });
      }

      final ref = db.collection('studyPlans').doc();

      await ref.set({
        'planId': ref.id,
        'userId': uid,
        'method': 'Five-case baseline evaluation',
        'suggestedSessions': [],
        'evaluation': evaluation,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await track('baseline_evaluation_completed');
    });

    if (mounted) {
      setState(() => testing = false);
    }
  }

  Widget metricsCard(String title, ScheduleMetrics metrics) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text('Coverage: ${metrics.coverage.toStringAsFixed(1)}%'),
            Text('Conflicts: ${metrics.conflicts}'),
            Text('Outside availability: ${metrics.outsideHours}'),
            Text('Invalid sessions: ${metrics.invalidBlocks}'),
            Text('Uncovered work: ${metrics.uncoveredBlocks / 2} hr'),
            Text(
              'Daily workload deviation: '
              '${metrics.workloadBalance.toStringAsFixed(2)} hr',
            ),
          ],
        ),
      ),
    );
  }

  String metricsText(dynamic value) {
    if (value is! Map) return 'AI result unavailable';

    return 'Coverage: ${(value['coverage'] as num).toStringAsFixed(1)}%\n'
        'Conflicts: ${value['conflicts']}\n'
        'Outside availability: ${value['outsideHours']}\n'
        'Invalid sessions: ${value['invalidBlocks']}\n'
        'Uncovered hours: ${value['uncoveredHours']}\n'
        'Workload deviation: ${(value['workloadBalance'] as num).toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final output = result;

    return Scaffold(
      appBar: AppBar(title: const Text('Study Plan Generator')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SectionTitle(
            'Your study schedule',
            'Plan the next seven days around your deadlines.',
          ),
          Text(
            'Daily study time: '
            '${widget.profile['availableHours'] ?? 3} hours',
          ),
          const SizedBox(height: 8),
          const Text(
            'Gemini AI is not connected. This version uses the deadline-first '
            'scheduler. No task data is sent to an AI service.',
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: busy || testing ? null : () => generate(),
            icon: const Icon(Icons.auto_awesome),
            label: Text(busy ? 'Generating...' : 'Generate Basic Plan'),
          ),
          if (busy || testing)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          OutlinedButton(
            onPressed: busy || testing
                ? null
                : () => generate(forceFallback: true),
            child: const Text('Test AI Failure Fallback'),
          ),
          OutlinedButton(
            onPressed: busy || testing ? null : runEvaluation,
            child: const Text('Run Five Baseline Cases'),
          ),
          if (output != null) ...[
            const SizedBox(height: 22),
            Text(
              output.method,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: primaryColor,
              ),
            ),
            Text(output.message),
            const SizedBox(height: 12),
            metricsCard('Deadline-first baseline', output.baselineMetrics),
            if (output.aiMetrics != null)
              metricsCard('Gemini AI', output.aiMetrics!),
            const SizedBox(height: 18),
            const Text(
              'Suggested sessions',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            if (output.sessions.isEmpty)
              const EmptyMessage('No feasible study sessions.'),
            for (final session in output.sessions)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.schedule, color: primaryColor),
                  title: Text(tasks[session.task].title),
                  subtitle: Text(
                    '${dateTimeLabel(slots[session.slot])} • 30 min',
                  ),
                ),
              ),
          ],
          if (evaluation.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Baseline evaluation: ${evaluation.length}/5',
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            for (final item in evaluation)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item['name'].toString(),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text('Method: ${item['method']}'),
                      const SizedBox(height: 12),
                      const Text('Baseline'),
                      Text(metricsText(item['baseline'])),
                      const SizedBox(height: 12),
                      const Text('AI'),
                      Text(metricsText(item['ai'])),
                      const SizedBox(height: 8),
                      Text(item['message'].toString()),
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PlanHistoryScreen()),
            ),
            child: const Text('Saved Study Plans'),
          ),
        ],
      ),
    );
  }
}

class PlanHistoryScreen extends StatelessWidget {
  const PlanHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Saved Study Plans')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db
            .collection('studyPlans')
            .where('userId', isEqualTo: uid)
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyMessage(errorMessage(snapshot.error!));
          }

          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('No saved plans.'));
          }

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final doc in snapshot.data!.docs)
                Card(
                  child: ExpansionTile(
                    title: Text(doc.data()['method'].toString()),
                    subtitle: Text(
                      doc.data()['createdAt'] is Timestamp
                          ? dateTimeLabel(readDate(doc.data()['createdAt']))
                          : 'Saving...',
                    ),
                    children: [
                      for (final session
                          in (doc.data()['suggestedSessions'] as List? ?? []))
                        ListTile(
                          title: Text(session['title'].toString()),
                          subtitle: Text(
                            dateTimeLabel(readDate(session['start'])),
                          ),
                        ),
                      for (final item
                          in (doc.data()['evaluation'] as List? ?? []))
                        ListTile(
                          title: Text(item['name'].toString()),
                          subtitle: Text(item['method'].toString()),
                        ),
                      TextButton(
                        onPressed: () =>
                            perform(context, () => doc.reference.delete()),
                        child: const Text('Delete Saved Plan'),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class ProfileScreen extends StatefulWidget {
  final Map<String, dynamic> profile;

  const ProfileScreen({super.key, required this.profile});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController name;
  late int availableHours;
  late int startHour;

  @override
  void initState() {
    super.initState();

    name = TextEditingController(
      text: widget.profile['name']?.toString() ?? '',
    );

    availableHours = (widget.profile['availableHours'] as num?)?.toInt() ?? 3;

    startHour = (widget.profile['startHour'] as num?)?.toInt() ?? 17;
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      notify(context, 'Enter your name.');
      return;
    }

    if (startHour + availableHours > 24) {
      notify(context, 'Study time must finish before midnight.');
      return;
    }

    await perform(context, () async {
      await db.collection('users').doc(uid).update({
        'name': name.text.trim(),
        'availableHours': availableHours,
        'startHour': startHour,
      });

      if (mounted) {
        notify(context, 'Profile updated.');
      }
    });
  }

  Future<void> signOut() async {
    try {
      await FirebaseMessaging.instance.unsubscribeFromTopic('campus_updates');

      final token = await FirebaseMessaging.instance.getToken();
      final ref = db.collection('users').doc(uid);
      final profile = await ref.get();

      if (profile.data()?['fcmToken'] == token) {
        await ref.update({'fcmToken': FieldValue.delete()});
      }
    } catch (_) {}

    try {
      if (googleInitialization != null) {
        await GoogleSignIn.instance.signOut();
      }
    } catch (_) {}

    if (mounted) {
      Navigator.pop(context);
    }

    await auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.account_circle, size: 85, color: primaryColor),
          const SizedBox(height: 12),
          Text(auth.currentUser?.email ?? '', textAlign: TextAlign.center),
          Text(
            'Role: ${widget.profile['role'] ?? 'student'}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          TextField(
            controller: name,
            maxLength: 80,
            decoration: inputStyle('Name'),
          ),
          const SizedBox(height: 15),
          const Text('Daily study hours'),
          DropdownButton<int>(
            isExpanded: true,
            value: availableHours,
            items: [
              for (var i = 1; i <= 8; i++)
                DropdownMenuItem(value: i, child: Text('$i hours')),
            ],
            onChanged: (value) => setState(() => availableHours = value!),
          ),
          const SizedBox(height: 15),
          const Text('Preferred study start time'),
          DropdownButton<int>(
            isExpanded: true,
            value: startHour,
            items: [
              for (var h = 0; h < 24; h++)
                DropdownMenuItem(
                  value: h,
                  child: Text(formatTime(DateTime(2027, 1, 1, h))),
                ),
            ],
            onChanged: (value) => setState(() => startHour = value!),
          ),
          const SizedBox(height: 18),
          FilledButton(onPressed: save, child: const Text('Save Preferences')),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: () => perform(context, () async {
              await remoteConfig.fetchAndActivate();

              if (mounted) {
                notify(
                  context,
                  'Remote AI flag: ${remoteConfig.getBool('ai_enabled')} (AI not connected)',
                );
              }
            }),
            child: const Text('Refresh Remote Config'),
          ),
          if (widget.profile['role'] == 'admin')
            OutlinedButton(
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('Crashlytics test'),
                    content: const Text('This intentionally closes the app.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: const Text('Test Crash'),
                      ),
                    ],
                  ),
                );

                if (confirm == true) {
                  FirebaseCrashlytics.instance.crash();
                }
              },
              child: const Text('Test Crashlytics'),
            ),
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: signOut,
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }
}
