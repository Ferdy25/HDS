# HDS — Hybrid Discipline System

HDS (Hybrid Discipline System) is a Flutter-based Android application designed to help users build positive habits, manage their daily schedules, and maintain self-discipline. It combines habit tracking, reminders, focus sessions, app locking, anti-procrastination interventions, progress analytics, and creative journaling. The application uses the Model–View–ViewModel (MVVM) architectural pattern, Riverpod for state management and dependency injection, and Drift/SQLite for local data persistence.

## 1. MVVM Architecture

Model–View–ViewModel (MVVM) separates application data and business logic from the user interface. This separation makes an application easier to maintain, test, and extend.

| Component | Responsibility | Example in HDS |
| --- | --- | --- |
| Model | Represents application data and domain rules. Repositories handle data access and persistence. | Habits, habit occurrences, focus sessions, journal documents, and local repositories. |
| View | Displays information and captures user interactions. | Home screen, habit creation and editing forms, focus session screen, analytics, and journal editor. |
| ViewModel | Manages presentation state, processes user actions, coordinates business operations, and exposes state to the View. | Accountability ViewModel, focus session state management, and Creative Journal ViewModel. |

### How the components interact

```text
User
  |
  v
View (Flutter widgets)
  | User actions
  v
ViewModel (Riverpod-managed state)
  | Business operations
  v
Model / Repository
  |
  v
Local database (Drift / SQLite)

State changes flow back to the View through Riverpod.
```

For example, when a user completes a focus session, the ViewModel coordinates the completion operation through the repository. The updated habit state is then reflected in the user interface. Flutter widgets are responsible for rendering that state, rather than directly implementing the persistence logic.

Riverpod provides reactive state updates and dependency injection. Drift and SQLite allow habit and journal data to remain available offline. Native Android services support features that require interaction with the operating system, such as app locking and floating focus banners.

## 2. How to Run the Flutter Application

### Prerequisites

- Flutter SDK with the bundled Dart SDK, compatible with the project's `pubspec.yaml`.
- Android Studio, Android SDK, and the required build tools.
- An Android emulator or physical Android device with USB debugging enabled.
- Git, if obtaining the project from a Git repository.
- On Windows, Developer Mode enabled if Flutter reports that plugin builds require symbolic link support.

### Installation and execution

1. Clone the project repository or extract the submitted project folder.
2. Open a terminal in the project root (the folder containing `pubspec.yaml`).
3. Check the development environment:

   ```bash
   flutter doctor
   ```

4. Install the project's dependencies:

   ```bash
   flutter pub get
   ```

5. Start an Android emulator or connect an Android device. Confirm that Flutter can detect it:

   ```bash
   flutter devices
   ```

6. Build and run the application:

   ```bash
   flutter run --dart-define=HDS_API_BASE_URL=http://10.0.2.2:8080
   ```

   If multiple devices are connected, select the intended device or use `flutter run -d <device-id>`.

### Analysis and automated tests

```bash
flutter analyze
flutter test
```

### Android permissions

To use all native features, grant the relevant permissions when requested:

- Notifications and Alarms & reminders for scheduled habit reminders.
- HDS Accessibility Service for app locking, anti-procrastination interventions, and the external focus banner.

Core habit tracking and local journaling can be used offline. The native features depend on Android permissions and operating system behavior.

If native code or plugins change, stop the running application and perform a full rebuild:

```bash
flutter clean
flutter pub get
flutter run --dart-define=HDS_API_BASE_URL=http://10.0.2.2:8080
```

Avoid uninstalling the app unnecessarily, as this can remove local data and journal encryption keys.

## 3. Reflection

Through this assignment, I learned how the MVVM architecture helps organize a Flutter application by separating the user interface, presentation state, business logic, and data access. Implementing Riverpod helped me understand reactive state management and dependency injection, especially when multiple screens needed to reflect the same habit data. I also gained experience using Drift and SQLite to support offline functionality and persistent application state.

One of the biggest challenges was managing recurring habit schedules, focus session transitions, and synchronization between the Flutter interface and native Android services. I encountered issues with notification timing, floating banners, platform channels, and dependency configuration. Resolving these problems required careful debugging, code analysis, and repeated testing instead of relying solely on hot reload. Developing the creative journal also introduced new challenges involving object gestures, autosave, and secure local storage.

Overall, this assignment improved my understanding of software architecture, modular development, and the importance of maintaining readable and testable code while adding new features.
