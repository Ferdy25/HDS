import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';

Future<TimeOfDay?> showHabitWheelTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
}) {
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _HabitWheelTimePicker(initialTime: initialTime),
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
  late int _period;
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;
  late final FixedExtentScrollController _periodController;

  @override
  void initState() {
    super.initState();
    _hour = (widget.initialTime.hour + 11) % 12;
    _minute = widget.initialTime.minute;
    _period = widget.initialTime.hour >= 12 ? 1 : 0;
    _hourController = FixedExtentScrollController(initialItem: _hour);
    _minuteController = FixedExtentScrollController(initialItem: _minute);
    _periodController = FixedExtentScrollController(initialItem: _period);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    _periodController.dispose();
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
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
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
                  List.generate(12, (i) => '${i + 1}'.padLeft(2, '0')),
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
                _wheel(
                  'AM / PM',
                  const ['AM', 'PM'],
                  _periodController,
                  (i) => _period = i,
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFF68B13),
              ),
              onPressed: () => Navigator.pop(
                context,
                TimeOfDay(
                  hour: (_hour + 1) % 12 + _period * 12,
                  minute: _minute,
                ),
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
