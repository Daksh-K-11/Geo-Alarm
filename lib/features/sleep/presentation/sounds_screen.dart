import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../settings/presentation/settings_button.dart';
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
    'binaural': (Icons.headphones_rounded, 'Binaural hum'),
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

  Map<String, double> get _audible => <String, double>{
        for (final MapEntry<String, double> e in _mix.entries)
          if (e.value > 0) e.key: e.value,
      };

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
        const TabTitle('Sounds'),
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
                selected: mapEquals(_audible, p.value),
                onTap: () => _change(
                  Map<String, double>.of(p.value),
                  playing: playing,
                ),
              ),
          ],
        ),
        const SizedBox(height: 26),
        const SectionLabel('Mix'),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final int columns = box.maxWidth >= 520 ? 4 : 2;
            final double width = (box.maxWidth - 10 * (columns - 1)) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final MapEntry<String, (IconData, String)> l
                    in _layers.entries)
                  SizedBox(
                    width: width,
                    child: _LayerTile(
                      icon: l.value.$1,
                      label: l.value.$2,
                      on: (_mix[l.key] ?? 0) > 0,
                      onTap: () {
                        final double v = (_mix[l.key] ?? 0) > 0 ? 0 : 0.6;
                        _change(
                          <String, double>{..._mix, l.key: v},
                          playing: playing && _mixAudible(l.key, v),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        for (final MapEntry<String, (IconData, String)> l in _layers.entries)
          if ((_mix[l.key] ?? 0) > 0)
            Row(
              children: <Widget>[
                Icon(l.value.$1, size: 21, color: s.signal),
                const SizedBox(width: 12),
                Expanded(
                  child: Slider(
                    value: _mix[l.key]!.clamp(0.05, 1),
                    min: 0.05,
                    semanticFormatterCallback: (double v) =>
                        '${l.value.$2} ${(v * 100).round()} percent',
                    onChanged: (double v) => _change(
                      <String, double>{..._mix, l.key: v},
                      playing: playing,
                    ),
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(_mix[l.key]! * 100).round()} %',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: s.mono(11, color: s.inkMuted),
                  ),
                ),
              ],
            ),
        if ((_mix['binaural'] ?? 0) > 0)
          Text(
            'The binaural hum needs earphones: each ear gets its own tone.',
            style: s.sans(13, weight: FontWeight.w400, color: s.inkMuted),
          ),
        if (silent)
          Text(
            'Tap a sound to add it.',
            style: s.sans(14.5, weight: FontWeight.w400, color: s.inkMuted),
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

  /// Without a layer left it plays on as it was; Stop is the way to stop.
  bool _mixAudible(String key, double v) =>
      v > 0 ||
      _mix.entries
          .any((MapEntry<String, double> e) => e.key != key && e.value > 0);
}

/// One sound of the mix, on or off.
class _LayerTile extends StatelessWidget {
  const _LayerTile({
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Semantics(
      selected: on,
      child: PressScale(
        onTap: onTap,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: Survey.medium,
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: on ? s.ink : s.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: on ? s.ink : s.hairline),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: on ? s.signal : s.inkMuted),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  style: s.sans(
                    14.5,
                    weight: FontWeight.w600,
                    color: on ? s.ground : s.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
