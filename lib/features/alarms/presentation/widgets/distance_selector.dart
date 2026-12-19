import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../../../core/ui/radius_dial.dart';
import '../../../../core/utils/distance_utils.dart';
import '../../domain/alarm.dart';

/// Trigger radius: rotary dial, common presets and exact entry.
class DistanceSelector extends StatelessWidget {
  const DistanceSelector({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final double value;
  final ValueChanged<double> onChanged;

  static const List<double> _presets = <double>[200, 500, 1000, 2000, 5000];

  Future<void> _enterExact(BuildContext context) async {
    final double? metres = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext context) => _ExactRadiusSheet(initial: value),
    );
    if (metres != null) onChanged(metres);
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Column(
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: RadiusDial(
            value: value,
            onChanged: onChanged,
            onTapValue: () => _enterExact(context),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Rings when you are within this distance of the waypoint',
          textAlign: TextAlign.center,
          style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final double preset in _presets)
              _PresetPill(
                label: DistanceUtils.format(preset),
                selected: value.round() == preset.round(),
                onTap: () => onChanged(preset),
              ),
          ],
        ),
      ],
    );
  }
}

/// Distance snooze: when Snooze is tapped on a ringing alarm, it rings again
/// this close to the waypoint. Offered as fractions of the radius, shown in
/// metres, so the snooze ring is always inside the radius whatever the radius
/// becomes later.
class SnoozeSelector extends StatelessWidget {
  const SnoozeSelector({
    required this.radius,
    required this.fraction,
    required this.onChanged,
    super.key,
  });

  final double radius;
  final double fraction;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final List<(double, double)> options = <(double, double)>[
      for (final double f in AppConstants.snoozeFractions)
        if (Alarm.snoozeMetresFor(radius, f) != null)
          (f, Alarm.snoozeMetresFor(radius, f)!),
    ];
    final bool off = fraction <= 0 || options.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.snooze_rounded, size: 18, color: s.inkMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Snooze rings again at',
                style: s.sans(15, weight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          options.isEmpty
              ? 'This radius is too small for a closer ring. Snooze is off.'
              : 'Tap Snooze on the alarm and it goes quiet, then rings again '
                  'when you get this close.',
          style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
        ),
        if (options.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _PresetPill(
                label: 'Off',
                selected: off,
                onTap: () => onChanged(0),
              ),
              for (final (double f, double metres) in options)
                _PresetPill(
                  label: DistanceUtils.format(metres),
                  selected: !off && (fraction - f).abs() < 0.01,
                  onTap: () => onChanged(f),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PresetPill extends StatelessWidget {
  const _PresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Semantics(
      selected: selected,
      child: PressScale(
        onTap: onTap,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: Survey.medium,
          curve: Survey.settle,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? s.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(40),
            border:
                Border.all(color: selected ? s.ink : s.hairline, width: 1.2),
          ),
          child: Text(
            label.toUpperCase(),
            style: s.mono(
              11.5,
              color: selected ? s.ground : s.ink,
              weight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _ExactRadiusSheet extends StatefulWidget {
  const _ExactRadiusSheet({required this.initial});

  final double initial;

  @override
  State<_ExactRadiusSheet> createState() => _ExactRadiusSheetState();
}

class _ExactRadiusSheetState extends State<_ExactRadiusSheet> {
  late final TextEditingController _c =
      TextEditingController(text: widget.initial.round().toString());
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final double? v = double.tryParse(_c.text.trim());
    const double lo = AppConstants.minTriggerDistance;
    const double hi = AppConstants.maxTriggerDistance;
    if (v == null || v < lo || v > hi) {
      setState(
        () => _error = 'Between ${lo.round()} and ${hi.round()} metres',
      );
      return;
    }
    Navigator.of(context).pop(v.roundToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Exact radius', style: s.display(34)),
          const SizedBox(height: 18),
          TextField(
            controller: _c,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(5),
            ],
            onSubmitted: (_) => _submit(),
            style: s.display(44),
            decoration: InputDecoration(
              suffixText: 'METRES',
              suffixStyle: s.mono(12, color: s.signal, weight: FontWeight.w700),
              errorText: _error,
            ),
          ),
          const SizedBox(height: 20),
          SignalButton(label: 'Set radius', onPressed: _submit),
        ],
      ),
    );
  }
}
