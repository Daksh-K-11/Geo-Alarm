import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/survey.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/utils/time_format.dart';
import '../../../providers/app_providers.dart';
import '../../alarms/application/alarm_controller.dart';
import '../../alarms/domain/alarm.dart';
import '../../sleep/application/sleep_controller.dart';
import '../../sleep/data/sleep_transfer.dart';
import '../../sleep/domain/sleep_night.dart';
import '../../sleep/domain/sleep_state.dart';

/// Backup and restore of everything, and the nights as a spreadsheet.
class DataPanel extends ConsumerStatefulWidget {
  const DataPanel({super.key});

  @override
  ConsumerState<DataPanel> createState() => _DataPanelState();
}

class _DataPanelState extends ConsumerState<DataPanel> {
  /// Decades of nights are a few MB; more is not a backup.
  static const int _maxBytes = 64 * 1024 * 1024;

  bool _busy = false;

  Future<void> _run(String failed, Future<String?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? say;
    try {
      say = await action();
    } on FormatException catch (e) {
      say = e.message;
    } catch (e) {
      say = '$failed: $e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (say != null) showSurveyToast(context, say);
  }

  Future<String?> _saveFile(String name, String text) =>
      FilePicker.platform.saveFile(
        fileName: name,
        bytes: Uint8List.fromList(utf8.encode(text)),
      );

  Future<String?> _backup() async {
    final List<SleepNight> nights =
        await ref.read(sleepRepositoryProvider).getAll(withDetail: true);
    final SleepSnapshot snap = await ref.read(sleepSnapshotProvider.future);
    final String? path = await _saveFile(
      'alarms-and-sleep-${isoDateLabel(DateTime.now())}.json',
      SleepTransfer.backup(
        nights: nights,
        alarms: snap.alarms,
        settings: snap.settings,
        places: await ref.read(alarmRepositoryProvider).getAll(),
      ),
    );
    return path == null ? null : 'Backup saved';
  }

  Future<String?> _csv() async {
    final List<SleepNight> nights =
        await ref.read(sleepRepositoryProvider).getAll();
    if (nights.isEmpty) return 'There are no nights to export yet.';
    final String? path = await _saveFile(
      'sleep-${isoDateLabel(DateTime.now())}.csv',
      SleepTransfer.csv(nights),
    );
    return path == null ? null : 'Saved ${nightsLabel(nights.length)}';
  }

  Future<String?> _restore() async {
    final FilePickerResult? picked = await FilePicker.platform.pickFiles();
    final String? path = picked?.files.singleOrNull?.path;
    if (path == null) return null;
    final File file = File(path);
    if (await file.length() > _maxBytes) {
      return 'This file is too large to be a backup.';
    }
    final String text =
        utf8.decode(await file.readAsBytes(), allowMalformed: true);
    final SleepImport done =
        await ref.read(sleepControllerProvider).import(text);
    for (final Alarm p in done.places) {
      await ref.read(alarmControllerProvider).save(p);
    }
    String some(int n, String one, String many) => '$n ${n == 1 ? one : many}';
    final List<String> parts = <String>[
      if (done.nights.isNotEmpty) nightsLabel(done.nights.length),
      if (done.alarms.isNotEmpty)
        some(done.alarms.length, 'alarm', 'alarms and reminders'),
      if (done.places.isNotEmpty)
        '${some(done.places.length, 'place', 'places')} (switched off)',
    ];
    return '${parts.isEmpty ? 'Nothing to restore' : 'Restored ${parts.join(', ')}'}'
        '${done.skipped == 0 ? '' : '; ${done.skipped} could not be read'}';
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Back up and restore',
            style: s.sans(16, weight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'One file with your alarms, reminders, app alarms, places, nights '
            'and sleep settings. It is saved where you choose and is not encrypted. '
            'Sound clips and your own ringtones are not in it. Restore adds '
            'to what is here; it also reads nightly CSV exports of some other '
            'sleep trackers.',
            style: s.sans(
              13.5,
              weight: FontWeight.w400,
              color: s.inkMuted,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: SignalButton(
                  label: 'Back up',
                  tone: SignalButtonTone.ink,
                  height: 50,
                  onPressed:
                      _busy ? null : () => _run('Could not back up', _backup),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SignalButton(
                  label: 'Restore',
                  tone: SignalButtonTone.ghost,
                  height: 50,
                  onPressed:
                      _busy ? null : () => _run('Could not restore', _restore),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SignalButton(
            label: 'Nights as a spreadsheet',
            tone: SignalButtonTone.ghost,
            height: 50,
            onPressed: _busy ? null : () => _run('Could not export', _csv),
          ),
        ],
      ),
    );
  }
}
