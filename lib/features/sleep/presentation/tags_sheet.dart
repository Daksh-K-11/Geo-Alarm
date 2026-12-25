import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/survey.dart';
import '../../../core/ui/elements.dart';
import '../application/sleep_controller.dart';
import '../domain/sleep_night.dart';

/// Rename or remove tags on every night at once.
Future<void> showTagsSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (_) => const _TagsSheet(),
    );

class _TagsSheet extends ConsumerWidget {
  const _TagsSheet();

  Future<void> _rename(BuildContext context, WidgetRef ref, String tag) async {
    final TextEditingController text = TextEditingController(text: tag);
    final String? to = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Rename tag'),
        content: TextField(
          controller: text,
          autofocus: true,
          maxLength: 24,
          onSubmitted: (String v) => Navigator.of(context).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(text.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    // Clearing the field is not a request to delete the tag.
    if (to == null || SleepController.cleanTag(to).isEmpty) return;
    await ref.read(sleepControllerProvider).renameTag(tag, to);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String tag) async {
    final bool sure = await showSurveyConfirm(
      context,
      title: 'Remove #$tag?',
      message: 'It is taken off every night. The nights stay.',
      confirmLabel: 'Remove',
    );
    if (sure) await ref.read(sleepControllerProvider).renameTag(tag, '');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Survey s = Survey.of(context);
    final Map<String, int> count = <String, int>{};
    for (final SleepNight n
        in ref.watch(nightsProvider).value ?? const <SleepNight>[]) {
      for (final String t in n.tags) {
        count[t] = (count[t] ?? 0) + 1;
      }
    }
    final List<String> tags = count.keys.toList()..sort();
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(22, 22, 12, 30),
      children: <Widget>[
        Text('Tags', style: s.display(34)),
        const SizedBox(height: 8),
        if (tags.isEmpty)
          Text('No tags left.', style: s.sans(15, color: s.inkMuted)),
        for (final String t in tags)
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '#$t · ${nightsLabel(count[t]!)}',
                  overflow: TextOverflow.ellipsis,
                  style: s.sans(15.5, weight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Rename $t',
                onPressed: () => _rename(context, ref, t),
                icon: Icon(Icons.edit_outlined, color: s.inkMuted),
              ),
              IconButton(
                tooltip: 'Remove $t',
                onPressed: () => _remove(context, ref, t),
                icon: Icon(Icons.delete_outline_rounded, color: s.signal),
              ),
            ],
          ),
      ],
    );
  }
}
