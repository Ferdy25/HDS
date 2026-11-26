import 'package:flutter/material.dart';

enum RecurringScope {
  thisOccurrence,
  followingOccurrences,
  selectedDates,
}

class RecurringScopeResult {
  final RecurringScope scope;
  final List<DateTime> selectedDates;

  const RecurringScopeResult({
    required this.scope,
    this.selectedDates = const [],
  });
}

class RecurringScopePicker {
  static Future<RecurringScopeResult?> show({
    required BuildContext context,
    required DateTime selectedDate,
    required String action,
  }) async {
    RecurringScope selectedScope = RecurringScope.thisOccurrence;
    final selectedDates = <DateTime>[];

    return showDialog<RecurringScopeResult>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            final theme = Theme.of(context);
            final isSelectDates =
                selectedScope == RecurringScope.selectedDates;

            Future<void> addDate() async {
              final picked = await showDatePicker(
                context: dialogContext,
                initialDate: selectedDate,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );

              if (picked == null) return;

              final normalized = DateTime(
                picked.year,
                picked.month,
                picked.day,
              );

              final exists = selectedDates.any(
                (d) =>
                    d.year == normalized.year &&
                    d.month == normalized.month &&
                    d.day == normalized.day,
              );

              if (!exists) {
                setState(() {
                  selectedDates.add(normalized);
                  selectedDates.sort();
                });
              }
            }

            final options = [
              _ScopeOptionData(
                scope: RecurringScope.thisOccurrence,
                title: 'This occurrence',
                subtitle: 'Only this scheduled date',
                icon: Icons.event_available_rounded,
              ),
              _ScopeOptionData(
                scope: RecurringScope.followingOccurrences,
                title: 'This and following',
                subtitle: 'This date and future occurrences',
                icon: Icons.arrow_forward_rounded,
              ),
              _ScopeOptionData(
                scope: RecurringScope.selectedDates,
                title: 'Selected dates',
                subtitle: 'Only dates you choose',
                icon: Icons.calendar_month_rounded,
              ),
            ];

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary
                                  .withAlpha(25),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.edit_calendar_rounded,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$action recurring habit',
                                  style: theme.textTheme.titleLarge
                                      ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Choose how this change applies',
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(
                                    color: theme.colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      ...options.map((option) {
                        final isSelected =
                            selectedScope == option.scope;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              setState(() {
                                selectedScope = option.scope;
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(
                                milliseconds: 180,
                              ),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isSelected
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.outline
                                          .withAlpha(70),
                                  width: isSelected ? 1.6 : 1,
                                ),
                                color: isSelected
                                    ? theme.colorScheme.primary
                                        .withAlpha(18)
                                    : theme.colorScheme.surface,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                              .withAlpha(25)
                                          : theme.colorScheme
                                              .surfaceContainerHighest,
                                      borderRadius:
                                          BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      option.icon,
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme
                                              .onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          option.title,
                                          style: const TextStyle(
                                            fontWeight:
                                                FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          option.subtitle,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            color: theme.colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    isSelected
                                        ? Icons
                                            .check_circle_rounded
                                        : Icons
                                            .radio_button_unchecked,
                                    color: isSelected
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme
                                            .onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),

                      if (isSelectDates) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: theme.colorScheme
                                .surfaceContainerLow,
                          ),
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Dates to apply',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: addDate,
                                    icon: const Icon(
                                      Icons.add_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Add'),
                                  ),
                                ],
                              ),
                              if (selectedDates.isEmpty)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    'Add at least one date.',
                                    style: theme.textTheme.bodySmall
                                        ?.copyWith(
                                      color: theme.colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              if (selectedDates.isNotEmpty)
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: selectedDates.map((date) {
                                    return InputChip(
                                      label: Text(
                                        '${date.day}/${date.month}/${date.year}',
                                      ),
                                      onDeleted: () {
                                        setState(() {
                                          selectedDates.remove(date);
                                        });
                                      },
                                    );
                                  }).toList(),
                                ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 20),

                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                Navigator.pop(dialogContext);
                              },
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: isSelectDates &&
                                      selectedDates.isEmpty
                                  ? null
                                  : () {
                                      Navigator.pop(
                                        dialogContext,
                                        RecurringScopeResult(
                                          scope: selectedScope,
                                          selectedDates:
                                              List<DateTime>.from(
                                            selectedDates,
                                          ),
                                        ),
                                      );
                                    },
                              child: Text(action),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ScopeOptionData {
  final RecurringScope scope;
  final String title;
  final String subtitle;
  final IconData icon;

  const _ScopeOptionData({
    required this.scope,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}