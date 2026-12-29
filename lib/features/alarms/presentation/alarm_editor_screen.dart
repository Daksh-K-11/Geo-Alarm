import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/contour_backdrop.dart';
import '../../../core/ui/controls.dart';
import '../../../core/ui/elements.dart';
import '../../../core/ui/instruments.dart';
import '../../../core/utils/distance_utils.dart';
import '../../../providers/app_providers.dart';
import '../../../services/audio_service.dart';
import '../../../services/background_location_service.dart';
import '../../../services/vibration_service.dart';
import '../../location/application/location_providers.dart';
import '../../location/domain/geo_point.dart';
import '../../location/presentation/location_disclosure.dart';
import '../../location/presentation/map_picker_screen.dart';
import '../../settings/application/readiness.dart';
import '../../settings/application/settings_controller.dart';
import '../../settings/presentation/permissions_screen.dart';
import '../../settings/presentation/settings_button.dart';
import '../application/alarm_controller.dart';
import '../domain/alarm.dart';
import '../domain/alarm_enums.dart' as alarm;
import 'widgets/distance_selector.dart';
import 'widgets/ringtone_selector.dart';
import 'widgets/schedule_selector.dart';
import 'widgets/vibration_selector.dart';

/// Create ("new") or edit an existing alarm.
///
/// The screen keeps a local [Alarm] draft and only writes to the repository on
/// Save, so backing out never leaves a half-edited row behind. Leaving with
/// unsaved edits asks first.
class AlarmEditorScreen extends ConsumerStatefulWidget {
  const AlarmEditorScreen({this.alarmId, super.key});

  /// `null` => create mode.
  final String? alarmId;

  @override
  ConsumerState<AlarmEditorScreen> createState() => _AlarmEditorScreenState();
}

class _AlarmEditorScreenState extends ConsumerState<AlarmEditorScreen> {
  final TextEditingController _title = TextEditingController();

  late final AudioService _audioService;
  late final VibrationService _vibrationService;

  Alarm? _draft;
  Alarm? _original;
  String _originalTitle = '';
  bool _loading = true;
  bool _previewing = false;
  bool _saving = false;

  /// Set right before a deliberate exit so the unsaved-changes guard lets the
  /// route go.
  bool _leaving = false;

  bool get _isNew => widget.alarmId == null;

  bool get _dirty =>
      _draft != null &&
      (_draft != _original || _title.text.trim() != _originalTitle.trim());

  @override
  void initState() {
    super.initState();
    _audioService = ref.read(audioServiceProvider);
    _vibrationService = ref.read(vibrationServiceProvider);
    _title.addListener(_onTitle);
    _load();
  }

  void _onTitle() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    // Leaving the editor must never leave a preview sounding or vibrating.
    _audioService.stop();
    _vibrationService.stop();
    _title
      ..removeListener(_onTitle)
      ..dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final AlarmController controller = ref.read(alarmControllerProvider);

    if (_isNew) {
      final GeoPoint? here =
          await currentGeoPoint(ref.read(locationServiceProvider));
      _draft = controller.draft(
        latitude: here?.latitude ?? 0,
        longitude: here?.longitude ?? 0,
        address: here?.address ?? '',
      );
    } else {
      _draft = await ref.read(alarmRepositoryProvider).getById(widget.alarmId!);
    }

    _original = _draft;
    _title.text = _draft?.title ?? '';
    _originalTitle = _title.text;
    if (mounted) setState(() => _loading = false);
  }

  void _update(Alarm Function(Alarm) transform) {
    if (_draft == null) return;
    setState(() => _draft = transform(_draft!));
  }

  /// Leaves the editor, bypassing the unsaved-changes guard.
  Future<void> _exit() async {
    if (!mounted) return;
    setState(() => _leaving = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.places);
    }
  }

  /// Plays the first 10 seconds of the currently selected tone. The service
  /// stops itself on a timer, so the button state is reset here too.
  Future<void> _previewRingtone() async {
    final Alarm? draft = _draft;
    if (draft == null || !mounted) return;

    setState(() => _previewing = true);
    try {
      await _audioService.preview(draft);
      await Future<void>.delayed(AudioService.previewDuration);
    } catch (_) {
      if (mounted) _toast('Could not play that tone. Pick another one.');
    }
    if (mounted) setState(() => _previewing = false);
  }

  Future<void> _stopPreview() async {
    await _audioService.stop();
    if (mounted) setState(() => _previewing = false);
  }

  Future<void> _pickLocation() async {
    final Alarm? draft = _draft;
    if (draft == null) return;

    final GeoPoint? picked = await context.push<GeoPoint>(
      AppRoutes.mapPicker,
      extra: MapPickerArgs(
        point: draft.latitude == 0 && draft.longitude == 0
            ? null
            : GeoPoint(
                latitude: draft.latitude,
                longitude: draft.longitude,
                address: draft.address,
              ),
        radiusMetres: draft.triggerDistance,
      ),
    );

    if (picked == null || !mounted) return;
    _update(
      (Alarm a) => a.copyWith(
        latitude: picked.latitude,
        longitude: picked.longitude,
        address:
            picked.address.isEmpty ? picked.coordinateLabel : picked.address,
      ),
    );
  }

  Future<void> _more() async {
    final Alarm? draft = _draft;
    if (draft == null || _saving) return;
    final String? action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (BuildContext context) {
        final Survey s = Survey.of(context);
        Widget row(String id, IconData icon, String label, {Color? color}) =>
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(icon, color: color ?? s.ink),
              title: Text(
                label,
                style: s.sans(
                  16,
                  weight: FontWeight.w600,
                  color: color ?? s.ink,
                ),
              ),
              onTap: () => Navigator.of(context).pop(id),
            );
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              row('duplicate', Icons.copy_all_rounded, 'Duplicate waypoint'),
              row(
                'delete',
                Icons.delete_outline_rounded,
                'Delete waypoint',
                color: s.signal,
              ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    if (action == 'duplicate') await _duplicate(draft);
    if (action == 'delete') await _delete(draft);
  }

  Future<void> _duplicate(Alarm draft) async {
    setState(() => _saving = true);
    try {
      await ref.read(alarmControllerProvider).duplicate(draft);
      await _exit();
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        _toast('Could not duplicate this waypoint.');
      }
    }
  }

  Future<void> _delete(Alarm draft) async {
    final bool confirmed = await showSurveyConfirm(
      context,
      title: 'Delete waypoint?',
      message:
          '"${draft.title.isEmpty ? 'This waypoint' : draft.title}" will be removed permanently.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await _audioService.stop();
      await ref.read(alarmControllerProvider).delete(draft.id);
      await _exit();
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        _toast('Could not delete this waypoint.');
      }
    }
  }

  Future<void> _save() async {
    final Alarm? draft = _draft;
    if (draft == null || _saving) return;

    if (draft.latitude == 0 && draft.longitude == 0) {
      _toast('Choose a place on the map first.');
      return;
    }

    setState(() => _saving = true);

    try {
      final Alarm toSave = draft.copyWith(
        title: _title.text.trim().isEmpty
            ? (draft.address.isEmpty
                ? 'Place alarm'
                : draft.address.split(',').first)
            : _title.text.trim(),
        // Saving re-arms the alarm from scratch: a pending distance snooze
        // belonged to the old settings.
        snoozeTargetMetres: null,
        // Editing a completed alarm re-arms it.
        state: draft.isEnabled
            ? alarm.AlarmState.monitoring
            : alarm.AlarmState.idle,
      );

      await _audioService.stop();

      // A fresh install never asked for location, so the alarm was saved but
      // could not be monitored. Ask at the moment it matters.
      bool canMonitor = true;
      if (toSave.isEnabled) {
        canMonitor = await BackgroundLocationService.hasLocationPermission();
        // Play's prominent disclosure comes before the system prompt.
        if (!canMonitor &&
            mounted &&
            await ensureLocationDisclosure(context, ref)) {
          try {
            await Geolocator.requestPermission();
          } catch (_) {}
          canMonitor = await BackgroundLocationService.hasLocationPermission();
        }
      }
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

      await ref.read(alarmControllerProvider).save(toSave);
      ref.invalidate(permissionStatusProvider);

      if (!mounted) return;
      if (toSave.isEnabled &&
          await guideToPermissions(
            context,
            ref,
            Feature.place,
            replace: true,
          )) {
        return;
      }
      if (!canMonitor) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Saved, but it cannot ring until location access is allowed. '
              'See Settings, Permissions.',
            ),
          ),
        );
      }

      await _exit();
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        _toast('Could not save this waypoint.');
      }
    }
  }

  void _toast(String message) => showSurveyToast(context, message);

  Future<void> _confirmDiscard() async {
    final bool discard = await showSurveyConfirm(
      context,
      title: 'Discard changes?',
      message: 'Your edits to this waypoint will be lost.',
      confirmLabel: 'Discard',
    );
    if (discard) await _exit();
  }

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);

    if (_loading) {
      return Scaffold(
        body: Center(
          child: RadiusGlyph(
            radiusMetres: 500,
            color: s.inkFaint,
            sweeping: true,
            size: 72,
          ),
        ),
      );
    }

    final Alarm? draft = _draft;
    if (draft == null) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                RoundIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go(AppRoutes.places),
                ),
                const Spacer(),
                Text('This waypoint\nno longer exists.', style: s.display(40)),
                const Spacer(flex: 2),
              ],
            ),
          ),
        ),
      );
    }

    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    final double side = readableSide(context);
    final String cta = !draft.isEnabled
        ? 'Save waypoint'
        : _isNew
            ? 'Arm waypoint'
            : 'Save changes';

    return PopScope(
      canPop: _leaving || !_dirty,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && !_saving) _confirmDiscard();
      },
      child: Scaffold(
        body: Stack(
          children: <Widget>[
            const Positioned.fill(child: ContourBackdrop(opacity: 0.7)),
            CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: <Widget>[
                TopBarSliver(
                  onBack: () => Navigator.of(context).maybePop(),
                  title: _isNew ? 'NEW WAYPOINT' : 'EDIT WAYPOINT',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const SettingsButton(),
                      if (!_isNew) ...<Widget>[
                        const SizedBox(width: 8),
                        RoundIconButton(
                          icon: Icons.more_horiz_rounded,
                          tooltip: 'More',
                          filled: true,
                          onPressed: _saving ? null : _more,
                        ),
                      ],
                    ],
                  ),
                ),
                SliverPadding(
                  padding:
                      EdgeInsets.fromLTRB(side, 28, side, 140 + bottomInset),
                  sliver: SliverList.list(
                    children: <Widget>[
                      TextField(
                        controller: _title,
                        textCapitalization: TextCapitalization.sentences,
                        maxLines: 2,
                        minLines: 1,
                        style: s.display(46),
                        decoration: InputDecoration(
                          filled: false,
                          isCollapsed: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: 'Name this place',
                          hintStyle: s.display(46, color: s.inkFaint),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'OPTIONAL · DEFAULTS TO THE PLACE NAME',
                        style: s.mono(9.5, color: s.inkFaint),
                      ),
                      const SizedBox(height: 32),
                      const SectionLabel('Place', index: 1),
                      const SizedBox(height: 14),
                      _PlacePlate(alarm: draft, onTap: _pickLocation),
                      const SizedBox(height: 36),
                      const SectionLabel('Radius', index: 2),
                      const SizedBox(height: 10),
                      DistanceSelector(
                        value: draft.triggerDistance,
                        onChanged: (double v) => _update(
                          (Alarm a) => a.copyWith(triggerDistance: v),
                        ),
                      ),
                      const SizedBox(height: 26),
                      SnoozeSelector(
                        radius: draft.triggerDistance,
                        fraction: draft.snoozeFraction,
                        onChanged: (double f) => _update(
                          (Alarm a) => a.copyWith(snoozeFraction: f),
                        ),
                      ),
                      const SizedBox(height: 36),
                      SectionLabel(
                        'When',
                        index: 3,
                        trailing: Flexible(
                          child: Text(
                            draft.scheduleSummary.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.mono(9.5, color: s.signal),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ScheduleSelector(
                        alarm: draft,
                        onChanged: (Alarm updated) =>
                            setState(() => _draft = updated),
                      ),
                      const SizedBox(height: 36),
                      const SectionLabel('Sound', index: 4),
                      const SizedBox(height: 6),
                      RingtoneSelector(
                        choice: RingtoneChoice(
                          source: draft.ringtoneSource,
                          name: draft.ringtoneName,
                          path: draft.ringtonePath,
                        ),
                        isPreviewing: _previewing,
                        onPreview: _previewRingtone,
                        onStopPreview: _stopPreview,
                        onChanged: (RingtoneChoice choice) async {
                          await _stopPreview();
                          _update(
                            (Alarm a) => a.copyWith(
                              ringtoneSource: choice.source,
                              ringtoneName: choice.name,
                              ringtonePath: choice.path,
                            ),
                          );
                        },
                      ),
                      if (draft.ringtoneSource !=
                          alarm.RingtoneSource.none) ...<Widget>[
                        const SizedBox(height: 6),
                        SwitchRow(
                          title: 'Earphones only',
                          subtitle: draft.ringInEarphones
                              ? 'With earphones in, only you hear it. '
                                  'Without them, it rings out loud.'
                              : 'Rings out loud, even with earphones in.',
                          value: draft.ringInEarphones,
                          last: true,
                          onChanged: (bool on) async {
                            await _stopPreview();
                            _update(
                              (Alarm a) => a.copyWith(ringInEarphones: on),
                            );
                          },
                        ),
                      ],
                      const SizedBox(height: 36),
                      const SectionLabel('Haptics', index: 5),
                      const SizedBox(height: 16),
                      VibrationSelector(
                        preset: draft.vibrationPreset,
                        onChanged: (alarm.VibrationPreset preset) {
                          _vibrationService.preview(preset);
                          _update(
                            (Alarm a) => a.copyWith(vibrationPreset: preset),
                          );
                        },
                      ),
                      const SizedBox(height: 36),
                      const SectionLabel('Watch', index: 6),
                      const SizedBox(height: 14),
                      Panel(
                        padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    draft.isEnabled ? 'Armed' : 'Not armed',
                                    style: s.display(28),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    draft.isEnabled
                                        ? 'Rings within ${DistanceUtils.format(draft.triggerDistance)}'
                                        : 'Saved, but nothing is watched',
                                    style: s.sans(
                                      13,
                                      weight: FontWeight.w400,
                                      color: s.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PillSwitch(
                              value: draft.isEnabled,
                              semanticLabel: 'Armed',
                              onChanged: (bool v) => _update(
                                (Alarm a) => a.copyWith(isEnabled: v),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Stack(
                children: <Widget>[
                  // The fade is decoration only: a swipe that starts on it
                  // (just above the button) must still scroll the page.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const <double>[0, 0.45],
                            colors: <Color>[
                              s.ground.withValues(alpha: 0),
                              s.ground,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding:
                        EdgeInsets.fromLTRB(side, 34, side, 18 + bottomInset),
                    child: SignalButton(
                      label: cta,
                      icon: draft.isEnabled
                          ? Icons.my_location_rounded
                          : Icons.check_rounded,
                      busy: _saving,
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ),
            const StatusBarScrim(),
          ],
        ),
      ),
    );
  }
}

/// The chosen place, with the radius glyph drawn to scale. Tap to change.
class _PlacePlate extends StatelessWidget {
  const _PlacePlate({required this.alarm, required this.onTap});

  final Alarm alarm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final bool hasPlace = !(alarm.latitude == 0 && alarm.longitude == 0);

    return PressScale(
      onTap: onTap,
      semanticLabel: hasPlace
          ? 'Place: ${alarm.address}. Change on map'
          : 'Choose a place on the map',
      child: Panel(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: <Widget>[
            RadiusGlyph(
              radiusMetres: alarm.triggerDistance,
              color: hasPlace ? s.signal : s.inkFaint,
              size: 70,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    hasPlace
                        ? (alarm.address.isEmpty
                            ? 'Dropped pin'
                            : alarm.address)
                        : 'Choose a place',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: hasPlace
                        ? s.sans(16, weight: FontWeight.w600)
                        : s.display(28),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hasPlace
                        ? '${alarm.latitude.toStringAsFixed(5)}  ${alarm.longitude.toStringAsFixed(5)}'
                        : 'SEARCH OR TAP THE MAP',
                    style: s.mono(10.5, color: s.inkFaint),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          hasPlace ? 'CHANGE ON MAP' : 'OPEN MAP',
                          overflow: TextOverflow.ellipsis,
                          style: s.mono(
                            10.5,
                            color: s.signal,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: s.signal,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
