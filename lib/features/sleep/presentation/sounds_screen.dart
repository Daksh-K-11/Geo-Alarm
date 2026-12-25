import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_engine.dart';
import '../domain/sleep_state.dart';
import 'sleep_shell.dart';
import 'widgets/alarm_widgets.dart';
import 'widgets/charts.dart';

/// A mixer of generated sounds. Works offline and never loops.
class SoundsScreen extends ConsumerStatefulWidget {
  const SoundsScreen({super.key});

  @override
  ConsumerState<SoundsScreen> createState() => _SoundsScreenState();
}

class _SoundsScreenState extends ConsumerState<SoundsScreen> {
  static const Map<String, (IconData, String)> _layers =
      <String, (IconData, String)>{
    'rain': (Icons.water_drop_outlined, 'Rain'),
    'ocean': (Icons.waves_rounded, 'Ocean'),
    'wind': (Icons.air_rounded, 'Wind'),
    'fan': (Icons.cyclone_rounded, 'Fan'),
    'brown': (Icons.blur_on_rounded, 'Brown noise'),
    'pink': (Icons.grain_rounded, 'Pink noise'),
    'white': (Icons.noise_aware_rounded, 'White noise'),
    'binaural': (Icons.headphones_rounded, 'Binaural hum (earphones)'),
  };
  static const Map<String, Map<String, double>> _presets =
      <String, Map<String, double>>{
    'Rainy window': <String, double>{'rain': 0.7, 'wind': 0.25},
    'Beach': <String, double>{'ocean': 0.8, 'wind': 0.15},
    'Night train': <String, double>{'brown': 0.8, 'fan': 0.4},
    'Deep hush': <String, double>{'brown': 0.6, 'pink': 0.2},
  };

  Map<String, double> _mix = <String, double>{'rain': 0.6};
  int _minutes = 30;
  bool _adopted = false;

  SleepEngine get _engine => ref.read(sleepEngineProvider);

  Future<void> _play({int? minutes}) async {
    try {
      await _engine.playSound(_mix, minutes: minutes);
    } catch (e) {
      if (mounted) showSurveyToast(context, 'Could not play: $e');
    }
  }

  void _change(Map<String, double> mix, {required bool playing}) {
    setState(() => _mix = mix);
    if (playing) _play();
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final SoundState? sound = ref.watch(sleepSnapshotProvider).value?.sound;
    final bool playing = sound != null;
    // The app was reopened while a mix plays: show that mix.
    if (playing && !_adopted) _mix = Map<String, double>.of(sound.mix);
    _adopted = _adopted || playing;
    final bool silent = _mix.values.every((double v) => v <= 0);

    return TabPage(
      children: <Widget>[
        Text('Sounds', style: s.display(48)),
        const SizedBox(height: 8),
        Text(
          !playing
              ? 'Mix your own. Fades out when the timer ends.'
              : sound.fading
                  ? 'Fading out.'
                  : sound.endsAt == null
                      ? 'Playing until you stop it.'
                      : 'Playing until ${clockOf(sound.endsAt!)}.',
          style: s.sans(15, weight: FontWeight.w400, color: s.inkMuted),
        ),
        const SizedBox(height: 18),
        SignalButton(
          label: playing ? 'Stop' : 'Play',
          icon: playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
          tone: playing ? SignalButtonTone.ink : SignalButtonTone.signal,
          onPressed: playing
              ? _engine.stopSound
              : silent
                  ? null
                  : () => _play(minutes: _minutes),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final MapEntry<String, Map<String, double>> p
                in _presets.entries)
              ChoicePill(
                label: p.key,
                onTap: () => _change(
                  Map<String, double>.of(p.value),
                  playing: playing,
                ),
              ),
          ],
        ),
        const SizedBox(height: 26),
        const SectionLabel('Mix'),
        const SizedBox(height: 8),
        for (final MapEntry<String, (IconData, String)> l in _layers.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: <Widget>[
                Icon(
                  l.value.$1,
                  size: 21,
                  color: (_mix[l.key] ?? 0) > 0 ? s.signal : s.inkFaint,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(l.value.$2, style: s.sans(14.5)),
                      Slider(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        value: (_mix[l.key] ?? 0).clamp(0, 1),
                        semanticFormatterCallback: (double v) =>
                            '${l.value.$2} ${(v * 100).round()} percent',
                        onChanged: (double v) => _change(
                          <String, double>{..._mix, l.key: v < 0.03 ? 0 : v},
                          playing: playing && _mixAudible(l.key, v),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        const SectionLabel('Timer'),
        const SizedBox(height: 12),
        RailSelector<int>(
          options: const <RailOption<int>>[
            RailOption<int>(15, '15 m'),
            RailOption<int>(30, '30 m'),
            RailOption<int>(60, '1 h'),
            RailOption<int>(120, '2 h'),
            RailOption<int>(0, 'Off'),
          ],
          value: _minutes,
          onChanged: (int m) {
            setState(() => _minutes = m);
            if (playing) _play(minutes: m);
          },
        ),
        const SizedBox(height: 10),
        Text(
          'While you track your sleep it can also fade out once you are asleep.',
          style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
        ),
      ],
    );
  }

  /// Sliding the last layer to zero mutes it; Stop is the way to stop.
  bool _mixAudible(String key, double v) =>
      v >= 0.03 ||
      _mix.entries
          .any((MapEntry<String, double> e) => e.key != key && e.value > 0);
}
