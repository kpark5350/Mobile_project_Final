# FocusNFlow – Project Report

**Project:** Campus Study Organizer  
**Team:** UG-P09  
**Members:** Ki Hyun Park and Ernest Fistik  
**Date:** December 2026

## 1. Project Overview

FocusNFlow is an Android mobile application designed to help college students organize assignments, manage study schedules, join study groups, and find available campus study spaces.

The application was developed using Flutter, Dart, and Firebase with a simple and user-friendly interface.

## 2. Main Features

- Email registration and login
- Google Sign-In
- User profile management
- Assignment and deadline management
- Automatic study schedule generation
- Study group creation, joining, and leaving
- Study room reservation and cancellation
- Duplicate reservation prevention
- Shared 25-minute focus timer
- Campus resource information
- Administrator and student permissions

## 3. System Architecture

The application uses a client-based architecture that connects Flutter to Firebase services.

- **Frontend:** Flutter and Dart
- **Authentication:** Firebase Authentication
- **Database:** Cloud Firestore
- **Security:** Firestore Security Rules
- **Configuration:** Firebase Remote Config
- **Notifications:** Firebase Cloud Messaging
- **Monitoring:** Firebase Analytics and Crashlytics

The study scheduling algorithm runs locally within the application. Firestore transactions manage room reservations and help prevent scheduling conflicts.

## 4. Database Structure

| Collection | Purpose |
|---|---|
| users | User profiles and permissions |
| tasks | Assignments and deadlines |
| studyGroups | Study group information |
| groupDirectory | Available study groups |
| resources | Campus study resources |
| roomSlots | Study room reservations |
| studyPlans | Generated study schedules |

## 5. Technical Decisions

The original design included Cloud Functions for backend operations. However, deploying Cloud Functions required a billing-enabled Firebase project.

To maintain the Firebase Spark plan, core group operations, room reservations, and shared timers were implemented using Firestore transactions, atomic writes, and Security Rules.

This approach reduced backend deployment requirements while maintaining the main application features.

## 6. Study Scheduling

The application uses a deadline-first scheduling algorithm based on assignment deadlines, estimated study hours, and student availability.

Five fixed scheduling cases were prepared to evaluate:

- Deadline coverage
- Scheduling conflicts
- Sessions outside available study hours

The Gemini API was configured, but live AI integration was postponed because of an App Check registration error. The current application uses the deadline-first scheduling method rather than AI-generated schedules.

## 7. Security

The application uses Firebase Authentication and Firestore Security Rules to protect user information.

- Users can manage their own assignments and study plans.
- Private study group information is restricted to group members.
- Administrators can manage campus resources.
- Group creators can manage reservations and shared timers.
- Firestore transactions help prevent duplicate reservations.

## 8. Testing and Results

The application was tested using Flutter analysis, automated unit tests, Firebase Console, and an Android emulator.

| Test | Result |
|---|---|
| Static analysis errors | 0 |
| Static analysis warnings | 0 |
| Informational messages | 5 |
| Unit tests | 15/15 passed |
| Android emulator execution | Successful |
| Manual feature testing | Performed |

During testing, outdated study room information prevented room selection. Refreshing the resource information restored room availability.

Additional integration and security testing is recommended.

## 9. Current Limitations

- Gemini AI integration is incomplete.
- Firebase App Check registration encountered an error.
- Cloud Storage was not enabled.
- Cloud Functions were not deployed.
- Automatic server-side notifications are unavailable.
- Campus resources use demonstration data.
- End-to-end notification delivery and monitoring reports require further verification.

## 10. Future Improvements

- Complete Gemini AI integration.
- Compare AI-generated schedules with the baseline algorithm.
- Implement automatic study reminders.
- Support study resource file uploads.
- Integrate actual campus resource information.
- Expand application and security testing.

## 11. Conclusion

FocusNFlow provides a convenient platform for managing assignments, study groups, study schedules, and campus resources.

The project demonstrates practical applications of Flutter development, Firebase integration, database management, authentication, security, and software testing.

The core application operates within the Firebase Spark plan, with additional AI and backend features remaining as future improvements.