import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';

import '../../../home/presentation/widgets/hds_dark_theme.dart';

Future<TimeOfDay?> showHabitWheelTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
}) {
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: homeGlass,
    builder: (c) => Theme(
      data: hdsDarkTheme(c),
      child: _HabitWheelTimePicker(initialTime: initialTime),
    ),
  );
}

class _HabitWheelTimePicker extends StatefulWidget {
  final TimeOfDay initialTime;
  const _HabitWheelTimePicker({required this.initialTime});

  @override
  State<_HabitWheelTimePicker> createState() => _HabitWheelTimePickerState();
}

class _HabitWheelTimePickerState extends State<_HabitWheelTimePicker> {
  late int _hour;
  late int _minute;
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;

  @override
  void initState() {
    super.initState();
    _hour = widget.initialTime.hour;
    _minute = widget.initialTime.minute;
    _hourController = FixedExtentScrollController(initialItem: _hour);
    _minuteController = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  Widget _wheel(
    String label,
    List<String> values,
    FixedExtentScrollController controller,
    ValueChanged<int> onChanged, {
    bool looping = false,
  }) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: hdsMuted)),
          const SizedBox(height: 8),
          SizedBox(
            height: 156,
            child: CupertinoPicker(
              scrollController: controller,
              itemExtent: 44,
              looping: looping,
              onSelectedItemChanged: onChanged,
              children: values
                  .map(
                    (value) => Center(
                      child: Text(
                        value,
                        style: const TextStyle(
                          fontSize: 23,
                          color: hdsInk,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Choose time',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _wheel(
                  'Hour',
                  List.generate(24, (i) => '$i'.padLeft(2, '0')),
                  _hourController,
                  (i) => _hour = i,
                  looping: true,
                ),
                _wheel(
                  'Minute',
                  List.generate(60, (i) => '$i'.padLeft(2, '0')),
                  _minuteController,
                  (i) => _minute = i,
                  looping: true,
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: homeOrange),
              onPressed: () => Navigator.pop(
                context,
                TimeOfDay(hour: _hour, minute: _minute),
              ),
              child: const Text('Done'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
