import 'focus_session.dart';

/// Native enforcement receives an absolute deadline and a break deadline.
/// Non-focus or non-opted-in sessions never produce a lock window.
class FocusLockWindow {
  final String sessionId;
  final DateTime deadline;
  final DateTime? breakUntil;
  final bool allowBreak;

  const FocusLockWindow({
    required this.sessionId,
    required this.deadline,
    this.breakUntil,
    this.allowBreak = true,
  });

  static FocusLockWindow? fromSession(FocusSession? session, DateTime now) {
    if (session == null ||
        session.target.snapshot['appLockEnabled'] != true ||
        session.isExpiredAt(now)) {
      return null;
    }
    return FocusLockWindow(
      sessionId: session.id,
      deadline: session.endsAt,
      breakUntil: session.breakUntil,
      allowBreak: !session.highPriority,
    );
  }

  bool blocksAt(DateTime now) =>
      now.isBefore(deadline) &&
      (breakUntil == null || !now.isBefore(breakUntil!));

  Map<String, Object> toArguments() => {
    'sessionId': sessionId,
    'deadline': deadline.millisecondsSinceEpoch,
    'breakUntil': breakUntil?.millisecondsSinceEpoch ?? 0,
    'allowBreak': allowBreak,
  };
}
