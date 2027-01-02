import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/accountability.dart';
import '../viewmodels/accountability_viewmodel.dart';
import '../../../focus/data/focus_lock_platform.dart';
import '../../../auth/presentation/feature_permissions.dart';
import '../../../focus/data/focus_session_providers.dart';
import '../../../focus/presentation/focus_lock_settings.dart';
import '../../../focus/presentation/focus_session_host.dart';
import '../../../home/presentation/widgets/habit_folder.dart' show folderColor;
import '../../../home/presentation/widgets/liquid_fill_container.dart' show folderDark, folderPurple;
import '../../../home/presentation/widgets/hds_dark_theme.dart';

Future<void> showHabitActionMenu(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> habit,
  DateTime date, {
  Widget Function(BuildContext, Widget, bool)? folder,
  Rect? origin,
  Rect? Function()? returnOrigin,
  Size? Function()? detailSize,
}) async {
  final platform = ref.read(focusLockPlatformProvider);
  final vm = ref.read(accountabilityViewModelProvider);
  final target = AccountabilityTarget.fromHabit(habit, date);
  final initialStatus = await vm.repository.readStatus(target);
  if (!context.mounted) return;
  final high = target.highPriority;
  final settings = vm.persistence.store.executionSettingsFor(habit);
  final focusVm = ref.read(focusSessionViewModelProvider);
  final focusRepo = ref.read(focusSessionRepositoryProvider);
  final initialProgress = await focusVm.readProgress(target.occurrenceId);
  if (!context.mounted) return;
  final sourceContext = context;
  final original = habit['duration'] as int? ?? 0;
  if (folder == null && initialStatus == AccountabilityStatus.completed &&
      !(initialProgress['completionType'] == 'small_step' &&
          (initialProgress['actualDurationMinutes'] as int? ?? 0) > 0 &&
          (initialProgress['actualDurationMinutes'] as int? ?? 0) < original &&
          !high && AccountabilityPolicy.sameDay(target.date, DateTime.now()))) {
    return;
  }
  var busy = false;
  String? error;
  Widget content(BuildContext sheetContext) => Theme(
    data: hdsDarkTheme(sheetContext),
    child: StatefulBuilder(
      builder: (context, setState) => Consumer(
        builder: (context, liveRef, _) {
        // A popup can remain open across a deadline or a remote update. Derive
        // action availability from the same live status as the folder.
        final now = liveRef.watch(focusProgressClockProvider).asData?.value ?? DateTime.now();
        final statuses = liveRef.watch(accountabilityStatusesProvider).asData?.value;
        var status = statuses == null
            ? initialStatus
            : statusFromMap(habit, statuses);
        if (AccountabilityPolicy.isPending(status) && AccountabilityPolicy.isDue(target, now)) {
          status = AccountabilityStatus.missed;
        }
        final pending = AccountabilityPolicy.isPending(status);
        final canRecover = status == AccountabilityStatus.missed && AccountabilityPolicy.canRecover(target, now);
        final raw = liveRef.watch(habitFocusProgressProvider).asData?.value[target.occurrenceId] ?? initialProgress;
        final actual = raw['actualDurationMinutes'] as int? ?? 0;
        final remaining = original - actual;
        final partial = !high && status == AccountabilityStatus.completed &&
            raw['completionType'] == 'small_step' && remaining > 0 && actual > 0 &&
            AccountabilityPolicy.sameDay(target.date, now);
        final local = liveRef.watch(activeFocusSessionProvider).asData?.value;
        final activeHere = local?.id == target.occurrenceId;
        final remote = AccountabilityPolicy.isActive(status) && raw['remoteView'] == true;
        final categoryColor = folderColor(habit, AccountabilityStatus.scheduled);
        final controlInk = categoryColor == folderDark || categoryColor == folderPurple
            ? Colors.white : categoryColor;

        void returnToFocus(String id) {
          if (!sourceContext.mounted || !sheetContext.mounted) return;
          FocusSessionHost.openExisting(sourceContext, id);
          Navigator.of(sheetContext).pop();
        }

        Future<bool> checkStartAvailability() async {
          // Do not bypass the repository's one-active-session invariant.
          final running = await focusRepo.watchActive().first;
          if (!context.mounted) return false;
          if (running != null) {
            if (running.id == target.occurrenceId) {
              returnToFocus(running.id);
            } else {
              setState(() => error = running.isExpiredAt(DateTime.now())
                  ? 'The previous focus session is saving its result. Return to Focus Session and retry.'
                  : 'Another focus session is active: ${running.title}. Return to Focus Session first.');
            }
            return false;
          }
          final all = await vm.repository.watchStatuses().first;
          if (!context.mounted) return false;
          for (final entry in all.entries) {
            if (!AccountabilityPolicy.isActive(entry.value)) continue;
            final progress = await focusVm.readProgress(entry.key);
            if (!context.mounted) return false;
            if (progress['remoteView'] == true) {
              setState(() => error = 'A focus session is active on another device. Finish it there and sync before starting another.');
            } else {
              setState(() => error = 'A focus session is already active. Return to Focus Session and retry.');
            }
            return false;
          }
          return true;
        }

        Future<void> execute(AccountabilityAction action) async {
          if (busy) return;
          if (high &&
              [
                AccountabilityAction.reschedule,
                AccountabilityAction.skip,
                AccountabilityAction.completeDirect,
              ].contains(action)) {
            return;
          }
          setState(() {
            busy = true;
            error = null;
          });
          try {
            final starting = action == AccountabilityAction.start || action == AccountabilityAction.recover;
            if (starting && !(await checkStartAvailability())) return;
            if (!context.mounted) return;
            if (FocusLockPlatform.supported &&
                (high || settings['appLockEnabled'] == true) &&
                (action == AccountabilityAction.start ||
                    action == AccountabilityAction.recover)) {
              await requestAppLockAccess(context, platform);
              if (!context.mounted) return;
              final problem = await platform.readinessProblem();
              if (problem != null) {
                if (context.mounted) setState(() => error = problem);
                return;
              }
            }
            int? minutes;
            if (!context.mounted) return;
            if (action == AccountabilityAction.reschedule) {
              final picked = await showTimePicker(
                context: context,
                useRootNavigator: false,
                initialTime: TimeOfDay(
                  hour: habit['startHour'] as int,
                  minute: habit['startMinute'] as int,
                ),
              );
              if (picked == null || !context.mounted) return;
              minutes = picked.hour * 60 + picked.minute;
            }
            if (action == AccountabilityAction.skip) {
              final ok = await showDialog<bool>(
                context: context,
                useRootNavigator: false,
                builder: (c) => AlertDialog(
                  title: const Text('Skip habit?'),
                  content: const Text('Only this occurrence will be skipped.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Skip'),
                    ),
                  ],
                ),
              );
              if (ok != true || !context.mounted) return;
            }
            // The existing ViewModel resolves Start vs Recovery against the
            // current persisted status, not the status when the sheet opened.
            final result = await vm.perform(
              target,
              starting ? AccountabilityAction.start : action,
              startMinutes: minutes,
            );
            if (!context.mounted) return;
            if (result == null) {
              if (starting) {
                returnToFocus(target.occurrenceId);
              } else {
                Navigator.pop(sheetContext);
              }
              return;
            }
            if (starting && result == 'Habit status has changed.') {
              // Another writer may have started a session after the preflight.
              if (!(await checkStartAvailability())) return;
              if (!context.mounted) return;
              final latest = await vm.repository.readStatus(target);
              if (!context.mounted) return;
              setState(() => error = 'Unable to start: current status is ${accountabilityLabel(latest)}. Check the schedule and try again.');
              return;
            }
            setState(() => error = result);
          } catch (e) {
            if (context.mounted) {
              setState(
                () => error = 'Unable to update habit. Check its schedule or permissions.',
              );
            }
          } finally {
            if (context.mounted) setState(() => busy = false);
          }
        }

        Future<void> smallStep(
          int minutes, {
          bool fullRemaining = false,
        }) async {
          if (busy || high) return;
          setState(() {
            busy = true;
            error = null;
          });
          try {
            if (!(await checkStartAvailability()) || !context.mounted) return;
            if (FocusLockPlatform.supported &&
                settings['appLockEnabled'] == true) {
              await requestAppLockAccess(context, platform);
              if (!context.mounted) return;
            }
            final result = fullRemaining
                ? await focusVm.continueRemaining(target)
                : await focusVm.startSmallStep(target, minutes);
            if (!context.mounted) return;
            if (result == null) {
              returnToFocus(target.occurrenceId);
              return;
            }
            setState(() => error = result);
          } catch (e) {
            if (context.mounted) {
              setState(() => error = 'Unable to start Small Step.');
            }
          } finally {
            if (context.mounted) setState(() => busy = false);
          }
        }

        Widget action(
          IconData icon,
          String label,
          VoidCallback? onPressed, {
          bool main = false,
        }) => Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: label,
                child: Material(
                  color: folder == null ? (main ? homeOrange : homeGlass) : const Color(0xFF252525),
                  shape: const CircleBorder(),
                  child: IconButton(
                    icon: Icon(icon),
                    color: folder == null ? (main ? homeBackground : homeHighlight) : controlInk,
                    disabledColor: const Color(0xFF838383),
                    iconSize: main ? 38 : 24,
                    padding: EdgeInsets.all(
                      folder == null ? (main ? 21 : 13) : (main ? 15 : 12),
                    ),
                    onPressed: onPressed,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: folder == null ? hdsInk : null,
                ),
              ),
            ],
          ),
        );
        final controls = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (folder == null)
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          habit['title']?.toString() ?? 'Habit',
                          style: const TextStyle(
                            fontSize: 22,
                            color: hdsInk,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          partial
                              ? '$actual / $original min · Done (Small Step)'
                              : '$original min · ${high ? "High" : "Low"} · ${accountabilityLabel(status)}',
                          style: const TextStyle(color: hdsMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: busy ? null : () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            if (folder == null) const SizedBox(height: 24),
            if (!activeHere && !high && (pending || canRecover || partial))
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (!high && !partial)
                    action(
                      Icons.skip_next_rounded,
                      'Skip',
                      busy || !pending
                          ? null
                          : () => execute(AccountabilityAction.skip),
                    ),
                  action(
                    Icons.play_arrow_rounded,
                    partial ? 'Continue' : 'Play',
                    busy ||
                            !AccountabilityPolicy.sameDay(
                              target.date,
                              DateTime.now(),
                            )
                        ? null
                        : () {
                            if (partial) {
                              smallStep(0, fullRemaining: true);
                            } else {
                              execute(
                                AccountabilityAction.start,
                              );
                            }
                          },
                    main: true,
                  ),
                  if (!high && !partial)
                    action(
                      Icons.event_repeat,
                      'Reschedule',
                      busy || !pending
                          ? null
                          : () => execute(AccountabilityAction.reschedule),
                    ),
                ],
              ),
            if (!activeHere && !high &&
                AccountabilityPolicy.sameDay(target.date, now) &&
                target.startAt != null &&
                !now.isBefore(target.startAt!) &&
                (partial ||
                    pending ||
                    status == AccountabilityStatus.missed ||
                    status == AccountabilityStatus.skipped) &&
                (partial ? remaining >= 5 : original > 5)) ...[
              const SizedBox(height: 24),
              Text(
                'Start with something small.',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: folder == null ? hdsInk : null,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : () => smallStep(5),
                icon: const Icon(Icons.spa_outlined),
                label: const Text('Start 5 minutes'),
              ),
            ],
            if (high && pending)
              Text(
                'Starts automatically at the scheduled time. App Lock requires selected apps and Android Accessibility permission.',
                style: TextStyle(color: folder == null ? hdsMuted : null),
              ),
            if (high &&
                (pending || status == AccountabilityStatus.missed) &&
                FocusLockPlatform.supported)
              OutlinedButton.icon(
                onPressed: busy ? null : () => showFocusLockSettings(context),
                icon: const Icon(Icons.lock_outline),
                label: const Text('App Lock settings'),
              ),
            if (activeHere)
              Row(children: [
                action(Icons.play_arrow_rounded, 'Return to Focus Session', busy ? null : () => returnToFocus(target.occurrenceId), main: true),
              ]),
            if (remote)
              const Text('Focus session is running on another device. Manage it there.'),
            if (!activeHere && !remote && AccountabilityPolicy.isActive(status))
              const Text('Focus session is running. Return to the timer to manage it.'),
            if (!activeHere && local != null)
              TextButton.icon(
                onPressed: busy ? null : () => returnToFocus(local.id),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Return to active Focus Session'),
              ),
            if (status == AccountabilityStatus.failed)
              const Text('This habit failed.'),
            if (status == AccountabilityStatus.missed && (high || !canRecover))
              Text(
                high ? 'The scheduled High priority session was missed.' : 'Full recovery has ended. Small Step may still be available.',
              ),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
            if (busy) const LinearProgressIndicator(),
          ],
        );
        return PopScope(
          canPop: !busy,
          child: folder != null
              ? folder(context, controls, busy)
              : SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: controls,
                  ),
                ),
        );
      },
      ),
    ),
  );
  if (folder == null) {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: homeBackground,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: true,
      builder: content,
    );
    return;
  }
  final route = RawDialogRoute<void>(
    barrierDismissible: false,
    transitionDuration: homeReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 390),
    pageBuilder: (ctx, _, _) => content(ctx),
    transitionBuilder: (ctx, animation, _, child) {
      final size = MediaQuery.sizeOf(ctx);
      final source = animation.status == AnimationStatus.reverse
          ? returnOrigin?.call() ?? origin : origin;
      final insets = MediaQuery.paddingOf(ctx);
      final anchor = Offset(
        (size.width + insets.left - insets.right) / 2,
        (size.height + insets.top - insets.bottom) / 2,
      );
      final center = source?.center ?? anchor;
      final t = Curves.easeInOutCubic.transform(animation.value);
      final target = detailSize?.call() ?? Size(
        (size.width - 32).clamp(1.0, 536.0),
        (size.height - insets.vertical - 32).clamp(1.0, 520.0),
      );
      final scaleX = ((source?.width ?? target.width) / target.width.clamp(1.0, double.infinity)).clamp(.1, 1.0);
      final scaleY = ((source?.height ?? target.height) / target.height.clamp(1.0, double.infinity)).clamp(.1, 1.0);
      // Source moves from the real folder rect while the original keeps its layout.
      return Opacity(
        opacity: (t * 5).clamp(0.0, 1.0),
        child: Transform.translate(
          offset: (center - anchor) * (1 - t),
          child: Transform.scale(
            scaleX: scaleX + (1 - scaleX) * t,
            scaleY: scaleY + (1 - scaleY) * t,
            child: child,
          ),
        ),
      );
    },
  );
  await Navigator.of(context).push(route);
  await route.completed;
}
