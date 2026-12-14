# HDS — Flutter Unit & Widget Testing

## AFL 3 — Mobile Application Development

### 1. Selected Feature

The selected feature for this assignment is **Focus Session**, which is part of the Hybrid Discipline System (HDS).

This feature helps users stay focused while completing scheduled habits. The selected tests focus on break availability and user interface behavior.

**Test file:** [focus_session_test.dart](./focus_session_test.dart)

### 2. Testing Environment

- Flutter SDK
- Dart
- flutter_test
- Riverpod
- Drift with in-memory SQLite for repository testing

Before running the tests, execute the following command from the project root:

`flutter pub get`

### 3. Unit Testing

The selected method is `canFitBreak()`, which determines whether a break can be taken without interfering with the next scheduled habit.

The test covers a 30-minute focus session with a 5-minute break.

| Scenario | Expected Result |
|---|---|
| Next habit starts at 08:35 | Break is allowed |
| Next habit starts at 08:34 | Break is rejected |

The test follows the Arrange–Act–Assert concept:

- **Arrange:** Create a focus session and prepare the next habit schedule.
- **Act:** Execute the `canFitBreak()` method.
- **Assert:** Verify whether the method returns the expected Boolean value.

#### Run the Unit Test

Execute this command from the project root:

`flutter test test/focus_session_test.dart --plain-name "Break is offered only when work and break fit before next habit" --reporter expanded`

### 4. Widget Testing

The widget test verifies the Focus Session interface and its minimize functionality.

| Scenario | Expected Result |
|---|---|
| Display an active focus session | Minimize button is available |
| Tap the minimize button | Home screen is found |
| Perform UI interactions | No exceptions occur |

The test follows the Arrange–Act–Assert concept:

- **Arrange:** Prepare a focus session, override the required Riverpod providers, and render the widget.
- **Act:** Simulate tapping the minimize button.
- **Assert:** Verify that the Home screen is available and no exceptions occur.

#### Run the Widget Test

Execute this command from the project root:

`flutter test test/focus_session_test.dart --plain-name "Focus screen and minimize tooltip are inside Navigator Overlay" --reporter expanded`

### 5. Run All Focus Session Tests

`flutter test test/focus_session_test.dart --reporter expanded`

### 6. Overall Automated Testing Results

The HDS project also includes additional automated tests covering habit accountability, identity validation, reminders, journal management, database operations, and workspace isolation.

| Metric | Result |
|---|---:|
| Test files | 13 |
| Total test cases | 70 |
| Passed | 70 |
| Failed | 0 |
| Test pass rate | 100% |

#### Run the Complete Test Suite

`flutter test --reporter expanded`

#### Generate Code Coverage

`flutter test --coverage`

The coverage report is generated in `coverage/lcov.info`.

### 7. Conclusion

Unit testing verifies the Focus Session business logic, while widget testing verifies user interface behavior. Both approaches help ensure that existing functionality continues to work correctly throughout the development of HDS.