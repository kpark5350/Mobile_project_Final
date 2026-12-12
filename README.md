# FocusNFlow – Campus Study Organizer

## Team Information

- Team: UG-P09
- Members: Ki Hyun Park and Ernest Fistik.
- Project: Project 02
- Platform: Android

## Project Overview

FocusNFlow is a mobile application designed to help college students organize assignments, manage study schedules, join study groups, and find campus study resources.

The application was developed using Flutter and Firebase. Its goal is to provide a simple and convenient way for students to manage their academic activities.

## Main Features

- Email registration and login
- Google Sign-In
- User profile management
- Study task creation, editing, and deletion
- Assignment deadline management
- Automatic study schedule generation
- Study group creation, joining, and leaving
- Study room reservation and cancellation
- Duplicate reservation prevention
- Shared 25-minute focus timer
- Campus resource information
- Administrator and student roles
- Input validation and error handling

## Technologies Used

- Flutter
- Dart
- Firebase Authentication
- Cloud Firestore
- Firebase Cloud Messaging
- Firebase Remote Config
- Google Analytics for Firebase
- Firebase Crashlytics

## Firebase Project

Project Name: FocusNFlow-UG-P09

Project ID: focusnflow-ug-p09

Pricing Plan: Spark

The application uses Firestore transactions and security rules to manage study groups, room reservations, user permissions, and shared timers without deploying Cloud Functions.

## Database Structure

| Collection | Description |
|---|---|
| users | User profiles and roles |
| tasks | Assignments and deadlines |
| studyGroups | Study group information |
| groupDirectory | Available study groups |
| resources | Campus study resources |
| roomSlots | Study room reservations |
| studyPlans | Generated study schedules |

## Study Schedule Generator

The application uses a deadline-first scheduling algorithm to organize study sessions based on assignment deadlines, estimated study hours, and available study time.

The scheduling system includes five fixed evaluation cases and measures deadline coverage, scheduling conflicts, and sessions outside available study hours.

The application also includes a fallback mechanism for AI service failures.

## Security

Firebase Authentication and Firestore Security Rules are used to protect application data.

Users can manage their own tasks and study plans. Group membership controls access to private study group information. Administrator permissions are required to manage campus resources.

Firestore transactions help prevent duplicate study room reservations.

## Installation and Execution

Requirements:

- Flutter SDK
- Dart SDK
- Android Studio or Visual Studio Code
- Android emulator or Android device
- Firebase project configuration

Install dependencies:

`flutter pub get`

Check the source code:

`flutter analyze`

Run unit tests:

`flutter test`

Run the application:

`flutter run`

Build the release APK:

`flutter build apk --release`

APK output location:

`build/app/outputs/flutter-apk/app-release.apk`

## Testing Results

- Flutter analysis errors: 0
- Flutter analysis warnings: 0
- Informational analysis messages: 5
- Unit tests: 15 out of 15 passed

The application was launched on an Android emulator, and major application features were tested.

## Current Limitations

- Gemini AI integration is incomplete.
- Firebase App Check registration encountered a service agreement error.
- Cloud Storage was not enabled because of billing plan requirements.
- Cloud Functions were not deployed because the project uses the Spark plan.
- Automatic server-side push notifications are not implemented.
- End-to-end notification delivery and Analytics and Crashlytics reporting require additional verification.
- Campus resource information uses demonstration data rather than live university data.

The application currently uses the deadline-first scheduling algorithm instead of Gemini-generated study schedules.

## Future Improvements

- Complete Gemini AI integration.
- Resolve Firebase App Check registration.
- Compare AI-generated schedules with the deadline-first baseline.
- Implement automatic study reminders.
- Support study resource file uploads.
- Integrate real campus resource information.

## Conclusion

FocusNFlow provides academic organization, study group management, room reservation, and study scheduling features using Flutter and Firebase.

The application demonstrates mobile development, database management, authentication, access control, scheduling algorithms, and software testing while operating within the Firebase Spark plan.
