import 'package:flutter/material.dart';

import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../../../core/ui/instruments.dart';
import '../../domain/alarm_enums.dart';

/// Vibration presets, each drawn as its real rhythm. Choosing one previews it.
class VibrationSelector extends StatelessWidget {
  const VibrationSelector({
    required this.preset,
    required this.onChanged,
    super.key,
  });

  final VibrationPreset preset;
  final ValueChanged<VibrationPreset> onChanged;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double w = (box.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (final VibrationPreset value in VibrationPreset.values)
              SizedBox(
                width: w,
                child: Semantics(
                  selected: value == preset,
                  inMutuallyExclusiveGroup: true,
                  child: PressScale(
                    onTap: () => onChanged(value),
                    semanticLabel: 'Vibration ${value.label}',
                    child: AnimatedContainer(
                      duration: Survey.medium,
                      curve: Survey.settle,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      decoration: BoxDecoration(
                        color: value == preset ? s.ink : s.raised,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            value.label,
                            style: s.sans(
                              15,
                              weight: FontWeight.w600,
                              color: value == preset ? s.ground : s.ink,
                            ),
                          ),
                          const SizedBox(height: 10),
                          PatternBars(
                            pattern: value.pattern,
                            color: value == preset ? s.signal : s.inkMuted,
                            height: 14,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
