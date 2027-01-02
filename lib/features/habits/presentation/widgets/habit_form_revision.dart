import 'package:flutter/material.dart';

import '../../../accountability/domain/accountability.dart';
import '../../../home/presentation/widgets/habit_folder.dart';
import '../../../home/presentation/widgets/hds_dark_theme.dart';

class HabitFormSection extends StatelessWidget {
  const HabitFormSection({super.key, required this.fields});
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: fields);
}

class HabitFormText extends StatelessWidget {
  const HabitFormText({
    super.key,
    required this.controller,
    required this.description,
  });
  final TextEditingController controller;
  final bool description;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        description ? 'Description (optional)' : 'Habit name',
        style: const TextStyle(color: hdsMuted, fontSize: 13),
      ),
      TextField(
        key: ValueKey(description ? 'habit-description' : 'habit-name'),
        controller: controller,
        minLines: 1,
        maxLines: description ? 5 : 1,
        textAlign: TextAlign.start,
        style: TextStyle(
          color: hdsInk,
          fontWeight: description ? FontWeight.w400 : FontWeight.w700,
          fontSize: description ? 15 : 23,
        ),
        decoration: InputDecoration(
          hintText: description
              ? 'Add a short description'
              : 'e.g. Read 10 pages',
          hintStyle: const TextStyle(color: hdsMuted, fontSize: 15),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
        ),
      ),
    ],
  );
}

class HabitCategoryRow extends StatelessWidget {
  const HabitCategoryRow({
    super.key,
    required this.value,
    required this.categories,
    required this.onChanged,
  });
  final String value;
  final List<String> categories;
  final ValueChanged<String>? onChanged;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Expanded(
        child: Text('Category', style: TextStyle(color: hdsMuted)),
      ),
      Expanded(
        child: PopupMenuButton<String>(
          tooltip: 'Category',
          enabled: onChanged != null,
          initialValue: value,
          onSelected: onChanged,
          itemBuilder: (_) => [
            for (final category in categories)
              PopupMenuItem(
                value: category,
                child: Row(
                  children: [
                    Expanded(child: Text(category)),
                    if (value == category)
                      const Icon(Icons.check, color: homeOrange),
                  ],
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, color: homeOrange),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class HabitPrioritySwitch extends StatelessWidget {
  const HabitPrioritySwitch({
    super.key,
    required this.high,
    required this.onChanged,
  });
  final bool high;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text(
      'Priority',
      style: TextStyle(fontWeight: FontWeight.w600),
    ),
    subtitle: Text(
      high ? 'High priority' : 'Low priority',
      style: TextStyle(color: high ? homeOrange : hdsMuted),
    ),
    value: high,
    activeThumbColor: homeBackground,
    activeTrackColor: homeOrange,
    inactiveTrackColor: hdsField,
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    onChanged: onChanged,
  );
}

class HabitSavedResult {
  const HabitSavedResult(
    this.name,
    this.category,
    this.date, {
    required this.edited,
  });
  final String name, category, date;
  final bool edited;
}

Future<void> showHabitSavedOnHome(
  BuildContext context,
  HabitSavedResult result,
) {
  final color = folderColor({
    'category': result.category,
  }, AccountabilityStatus.scheduled);
  final ink = color.computeLuminance() < .24 ? Colors.white : homeBackground;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x99000000),
    transitionDuration: homeReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 250),
    pageBuilder: (c, animation, _) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Material(
              color: color,
              borderRadius: BorderRadius.circular(22),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: .7, end: 1),
                      duration: homeReducedMotion(c)
                          ? Duration.zero
                          : const Duration(milliseconds: 250),
                      builder: (_, scale, child) =>
                          Transform.scale(scale: scale, child: child),
                      child: const CircleAvatar(
                        backgroundColor: homeBackground,
                        foregroundColor: Colors.white,
                        radius: 23,
                        child: Icon(Icons.check, size: 30),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      result.edited
                          ? 'Habit berhasil diedit!'
                          : 'Habit berhasil dibuat!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      result.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ink),
                    ),
                    Text(
                      result.date,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ink, fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: homeBackground,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => Navigator.pop(c),
                        child: const Text('OK'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, animation, _, child) => FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween(begin: .93, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: child,
      ),
    ),
  );
}
