import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/survey.dart';
import '../../../core/ui/elements.dart';
import '../../../providers/app_providers.dart';
import '../../settings/application/settings_controller.dart';

/// Google Play's "prominent disclosure" for location used in the background.
///
/// Play requires an in-app explanation, shown during normal use and *before*
/// the system permission prompt, of what location data is collected and that
/// it is used while the app is closed. A privacy policy alone does not count.
/// Shown once; accepting is remembered in settings. Declining is respected:
/// the caller must not open the permission prompt.
Future<bool> ensureLocationDisclosure(
  BuildContext context,
  WidgetRef ref, {
  bool background = false,
}) async {
  final bool accepted = (await ref.read(settingsRepositoryProvider).load())
      .locationDisclosureAccepted;
  if (accepted) return true;
  if (!context.mounted) return false;

  final bool ok = await showSurveyConfirm(
    context,
    title: 'Your location',
    message:
        '${AppConstants.appName} collects location data to ring your alarms when you '
        'reach a place you chose, even when the app is closed or not in use.',
    details: _DisclosurePoints(background: background),
    confirmLabel: 'Continue',
    cancelLabel: 'Not now',
    destructive: false,
    barrierDismissible: false,
  );
  if (ok) await ref.read(settingsControllerProvider).acceptLocationDisclosure();
  return ok;
}

class _DisclosurePoints extends StatelessWidget {
  const _DisclosurePoints({required this.background});

  final bool background;

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, size: 18, color: s.signal),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: s.sans(14, weight: FontWeight.w400, height: 1.4),
                ),
              ),
            ],
          ),
        );
    return Column(
      children: <Widget>[
        point(
          Icons.phone_android_rounded,
          'Your location is checked on this phone only. It is never '
          'uploaded, shared or sold.',
        ),
        point(
          Icons.notifications_active_outlined,
          'Only while at least one place alarm is on, and a notification always '
          'shows while it is watching.',
        ),
        point(
          Icons.lock_open_rounded,
          background
              ? 'Next, choose "Allow all the time" so alarms can ring with '
                  'the screen off or the app closed.'
              : 'Next, Android asks for location access. You can change it '
                  'any time in Settings.',
        ),
      ],
    );
  }
}
