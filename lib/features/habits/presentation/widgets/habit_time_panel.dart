import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../home/presentation/widgets/hds_dark_theme.dart';

String _digits(int n) => n.toString().padLeft(2, '0');
String _clock(int t) => '${_digits((t ~/ 60) % 24)}:${_digits(t % 60)}';

class HabitTimePanel extends StatelessWidget {
  const HabitTimePanel({
    super.key,
    required this.start,
    required this.minutes,
    required this.mode,
    required this.onApply,
  });
  final int start, minutes;
  final String mode;
  final void Function(int, int, String) onApply;

  Future<void> _show(BuildContext context) async {
    final draft = await showLinkedTime(context, start, minutes);
    if (context.mounted && draft != null) {
      onApply(draft.$1, draft.$2, "Duration");
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value) => InkWell(
      onTap: () => _show(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(color: hdsMuted)),
            ),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: hdsInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: homeHighlight,
              size: 19,
            ),
          ],
        ),
      ),
    );
    return Column(
      children: [
        row('Time', '${_clock(start)} – ${_clock(start + minutes)}'),
        const Divider(height: 1, color: hdsLine),
        row('Duration', '$minutes min'),
      ],
    );
  }
}

Future<(int, int)?> showLinkedTime(
  BuildContext context,
  int start,
  int minutes, {
  bool overnight = false,
  bool fixed = false,
}) => showModalBottomSheet<(int, int)>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: homeGlass,
  constraints: const BoxConstraints(maxWidth: 540),
  builder: (c) => Theme(
    data: hdsDarkTheme(c),
    child: _TimeDraft(start, minutes, overnight, fixed),
  ),
);

class _TimeDraft extends StatefulWidget {
  const _TimeDraft(this.start, this.minutes, this.overnight, this.fixed);
  final bool overnight, fixed;
  final int start, minutes;
  @override
  State<_TimeDraft> createState() => _TimeDraftState();
}

class _TimeDraftState extends State<_TimeDraft> {
  static const presets = {
    1: '1m',
    15: '15m',
    30: '30m',
    45: '45m',
    60: '1h',
    90: '1.5h',
  };
  late int start = widget.start;
  late int minutes = widget.minutes;
  late int end;
  late bool custom = !presets.containsKey(minutes);
  late final input = TextEditingController(text: minutes.toString());
  int revision = 0, startRevision = 0;
  @override
  void initState() {
    super.initState();
    // Initialize the linked end even when the first action changes the start.
    end = (start + minutes) % 1440;
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _link(int duration) {
    minutes = duration;
    end = (start + duration) % 1440;
    revision++;
  }

  Widget _wheel(bool from, bool hours) {
    final value = from ? start : end;
    final generation = revision;
    return Expanded(
      child: _Wheel(
        key: ValueKey((from, hours, from ? startRevision : generation)),
        label: '${from ? "Start" : "End"} ${hours ? "hour" : "minute"}',
        count: hours ? 24 : 60,
        initial: hours ? value ~/ 60 : value % 60,
        onChanged: (v) {
          if (!mounted || (!from && generation != revision)) {
            return;
          }
          final current = from ? start : end;
          final next = hours ? v * 60 + current % 60 : (current ~/ 60) * 60 + v;
          if (current == next) {
            return;
          }
          setState(() {
            if (from) {
              start = next;
              _link(minutes);
            } else {
              end = next;
              if (widget.fixed) {
                start = (end - minutes) % 1440;
                startRevision++;
              } else {
                minutes = widget.overnight
                    ? (end - start) % 1440
                    : (end == 0 ? 1440 : end) - start;
              }
              custom = !presets.containsKey(minutes);
              input.text = minutes > 0 ? minutes.toString() : '';
            }
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        minutes > 0 &&
        (widget.overnight ? minutes < 1440 : start + minutes <= 1440);
    Widget chip(int? n, String label) {
      final selected = n == null ? custom : !custom && minutes == n;
      return Padding(
        padding: const EdgeInsets.only(right: 5),
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(36, 36),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            foregroundColor: selected ? homeBackground : hdsInk,
            backgroundColor: selected ? homeOrange : hdsField,
            textStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: () => setState(() {
            custom = n == null;
            if (n != null) {
              _link(n);
              input.text = n.toString();
            }
          }),
          child: Text(label),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Time & duration',
                    style: TextStyle(
                      color: hdsInk,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, color: hdsInk),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.overnight)
              const Row(
                children: [
                  Expanded(
                    child: Center(
                      child: Text(
                        'Start time',
                        style: TextStyle(color: hdsMuted),
                      ),
                    ),
                  ),
                  SizedBox(width: 34),
                  Expanded(
                    child: Center(
                      child: Text(
                        'End time',
                        style: TextStyle(color: hdsMuted),
                      ),
                    ),
                  ),
                ],
              )
            else
              const Center(
                child: Text('Start time', style: TextStyle(color: hdsMuted)),
              ),
            const SizedBox(height: 8),
            Container(
              height: 176,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: hdsField,
                borderRadius: BorderRadius.circular(17),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFF48484C),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  Row(
                    children: [
                      _wheel(true, true),
                      _wheel(true, false),
                      if (widget.overnight) ...[
                        const SizedBox(
                          width: 34,
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            color: homeHighlight,
                          ),
                        ),
                        _wheel(false, true),
                        _wheel(false, false),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (!widget.fixed) ...[
              const Text(
                'Duration',
                style: TextStyle(color: hdsInk, fontWeight: FontWeight.bold),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final e in presets.entries) chip(e.key, e.value),
                    chip(null, 'Custom'),
                  ],
                ),
              ),
              if (custom) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: input,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Custom duration (minutes)',
                    suffixText: 'min',
                  ),
                  onChanged: (v) => setState(() => _link(int.tryParse(v) ?? 0)),
                ),
              ],
              const SizedBox(height: 8),
            ] else
              const Text(
                'Duration stays fixed. Move either wheel to shift the time.',
                style: TextStyle(color: hdsMuted),
              ),
            Text(
              valid
                  ? '$minutes min · ${_clock(start)} – ${_clock(end)}'
                  : widget.overnight
                  ? 'Choose 1 to 1439 minutes.'
                  : 'Choose a positive duration ending by midnight.',
              style: TextStyle(
                fontSize: 13,
                color: valid ? hdsMuted : const Color(0xFFFFB4AB),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: valid
                  ? () => Navigator.pop(context, (start, minutes))
                  : null,
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Wheel extends StatefulWidget {
  const _Wheel({
    super.key,
    required this.label,
    required this.count,
    required this.initial,
    required this.onChanged,
  });
  final String label;
  final int count, initial;
  final ValueChanged<int> onChanged;
  @override
  State<_Wheel> createState() => _WheelState();
}

class _WheelState extends State<_Wheel> {
  late final controller = FixedExtentScrollController(
    initialItem: widget.initial,
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: CupertinoPicker.builder(
      scrollController: controller,
      itemExtent: 34,
      selectionOverlay: null,
      childCount: widget.count,
      onSelectedItemChanged: widget.onChanged,
      itemBuilder: (_, i) => Center(
        child: FittedBox(
          child: Text(
            _digits(i),
            style: TextStyle(
              fontSize: i == widget.initial ? 21 : 16,
              color: i == widget.initial ? hdsInk : hdsMuted,
              fontWeight: i == widget.initial
                  ? FontWeight.bold
                  : FontWeight.normal,
            ),
          ),
        ),
      ),
    ),
  );
}
