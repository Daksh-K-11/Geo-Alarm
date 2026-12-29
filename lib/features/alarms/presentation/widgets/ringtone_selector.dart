import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../../../core/ui/elements.dart';
import '../../../../core/ui/instruments.dart';
import '../../../../core/utils/app_paths.dart';
import '../../domain/alarm_enums.dart';

/// The ringtone chosen in the editor.
class RingtoneChoice {
  const RingtoneChoice({
    required this.source,
    required this.name,
    this.path,
  });

  final RingtoneSource source;
  final String name;
  final String? path;
}

/// Tone list. The selected tone carries a play/stop control that previews the
/// first 10 seconds on the alarm stream.
class RingtoneSelector extends StatelessWidget {
  const RingtoneSelector({
    required this.choice,
    required this.onChanged,
    required this.onPreview,
    required this.onStopPreview,
    required this.isPreviewing,
    super.key,
  });

  final RingtoneChoice choice;
  final ValueChanged<RingtoneChoice> onChanged;
  final VoidCallback onPreview;
  final VoidCallback onStopPreview;
  final bool isPreviewing;

  Future<void> _pickFile(BuildContext context) async {
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
      );
      final PlatformFile? file = result?.files.singleOrNull;
      final String? pickedPath = file?.path;
      if (file == null || pickedPath == null) return;

      // file_picker hands back a copy in the app's *cache*, which Android may
      // wipe at any time; the alarm would then silently fall back to the
      // bundled tone. Keep our own copy in persistent app storage.
      final Directory dir = await AppPaths.ringtonesDir();
      final String safeName = file.name.replaceAll(RegExp(r'[^\w.\-]'), '_');
      final String target = p.join(
        dir.path,
        '${DateTime.now().millisecondsSinceEpoch}_$safeName',
      );
      await File(pickedPath).copy(target);

      onChanged(
        RingtoneChoice(
          source: RingtoneSource.customFile,
          name: file.name,
          path: target,
        ),
      );
    } catch (_) {
      if (context.mounted) {
        showSurveyToast(context, 'Could not open that audio file.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool custom = choice.source == RingtoneSource.customFile;

    return Column(
      children: <Widget>[
        for (final MapEntry<String, String> tone in BundledTones.all.entries)
          _ToneRow(
            title: tone.key,
            caption: BundledTones.about[tone.key]!,
            selected: choice.source == RingtoneSource.bundled &&
                choice.path == tone.value,
            playing: isPreviewing,
            onSelect: () => onChanged(
              RingtoneChoice(
                source: RingtoneSource.bundled,
                name: tone.key,
                path: tone.value,
              ),
            ),
            onPlay: onPreview,
            onStop: onStopPreview,
          ),
        _ToneRow(
          title: custom ? choice.name : 'Your own sound',
          caption: custom
              ? 'From your files · tap to change'
              : 'Choose an audio file',
          icon: Icons.folder_open_rounded,
          selected: custom,
          playing: isPreviewing,
          onSelect: () => _pickFile(context),
          onPlay: onPreview,
          onStop: onStopPreview,
        ),
        _ToneRow(
          title: 'Silent',
          caption: 'Vibration only',
          icon: Icons.volume_off_rounded,
          selected: choice.source == RingtoneSource.none,
          playing: false,
          onSelect: () => onChanged(
            const RingtoneChoice(source: RingtoneSource.none, name: 'Silent'),
          ),
          last: true,
        ),
      ],
    );
  }
}

class _ToneRow extends StatelessWidget {
  const _ToneRow({
    required this.title,
    required this.caption,
    required this.selected,
    required this.playing,
    required this.onSelect,
    this.onPlay,
    this.onStop,
    this.icon,
    this.last = false,
  });

  final String title;
  final String caption;
  final bool selected;
  final bool playing;
  final VoidCallback onSelect;
  final VoidCallback? onPlay;
  final VoidCallback? onStop;
  final IconData? icon;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final bool canPlay = selected && onPlay != null;
    final bool isPlaying = canPlay && playing;

    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: PressScale(
        onTap: onSelect,
        scale: 0.985,
        semanticLabel: '$title. $caption',
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: last ? null : Border(bottom: BorderSide(color: s.hairline)),
          ),
          child: Row(
            children: <Widget>[
              AnimatedContainer(
                duration: Survey.medium,
                curve: Survey.snap,
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? s.signal : s.inkFaint,
                    width: selected ? 7 : 1.4,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.sans(16, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      caption,
                      style: s.sans(
                        13,
                        weight: FontWeight.w400,
                        color: s.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: Survey.quick,
                transitionBuilder: (Widget c, Animation<double> a) =>
                    ScaleTransition(scale: a, child: c),
                child: canPlay
                    ? Tooltip(
                        key: const ValueKey<String>('play'),
                        message: isPlaying ? 'Stop preview' : 'Play 10 seconds',
                        child: PressScale(
                          onTap: isPlaying ? onStop : onPlay,
                          scale: 0.9,
                          semanticLabel:
                              isPlaying ? 'Stop preview' : 'Play 10 seconds',
                          child: AnimatedContainer(
                            duration: Survey.medium,
                            height: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: isPlaying ? s.signal : s.ink,
                              borderRadius: BorderRadius.circular(40),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                isPlaying
                                    ? Equalizer(
                                        playing: true,
                                        color: s.onSignal,
                                        size: 16,
                                      )
                                    : Icon(
                                        Icons.play_arrow_rounded,
                                        size: 18,
                                        color: s.ground,
                                      ),
                                const SizedBox(width: 8),
                                Text(
                                  isPlaying ? 'STOP' : 'PLAY',
                                  style: s.mono(
                                    10.5,
                                    weight: FontWeight.w700,
                                    color: isPlaying ? s.onSignal : s.ground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : icon == null
                        ? const SizedBox(
                            key: ValueKey<String>('none'),
                            width: 40,
                          )
                        : Icon(
                            icon,
                            key: const ValueKey<String>('icon'),
                            color: s.inkFaint,
                            size: 20,
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
