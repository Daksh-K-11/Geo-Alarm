import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/survey.dart';
import '../../../../core/ui/controls.dart';
import '../../domain/wake_alarm.dart';

/// The task between a sleeper and silence. Calls [onSolved] exactly once and
/// [onProgress] on every bit of effort (which keeps the ring soft).
///
/// Every puzzle except sums offers "sums instead": some people cannot see,
/// type or shake well, and nobody should be trapped with a ringing phone.
class PuzzleView extends StatefulWidget {
  const PuzzleView({
    required this.puzzle,
    required this.level,
    required this.ink,
    required this.field,
    required this.onSolved,
    required this.shakes,
    this.onProgress,
    this.random,
    super.key,
  });

  final WakePuzzle puzzle;
  final int level;
  final Color ink;
  final Color field;
  final VoidCallback onSolved;
  final VoidCallback? onProgress;
  final Stream<void> Function() shakes;
  final math.Random? random;

  @override
  State<PuzzleView> createState() => _PuzzleViewState();
}

class _PuzzleViewState extends State<PuzzleView> {
  late final math.Random _random = widget.random ?? math.Random();
  late WakePuzzle _puzzle = widget.puzzle;
  bool _done = false;

  void _solved() {
    if (_done) return;
    _done = true;
    HapticFeedback.heavyImpact();
    widget.onSolved();
  }

  void _progress() => widget.onProgress?.call();

  @override
  Widget build(BuildContext context) {
    final Survey s = Survey.of(context);
    final _Look look = _Look(widget.ink, widget.field, s);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        switch (_puzzle) {
          WakePuzzle.none => const SizedBox.shrink(),
          WakePuzzle.math =>
            _Sums(look, widget.level, _random, _solved, _progress),
          WakePuzzle.memory =>
            _Memory(look, widget.level, _random, _solved, _progress),
          WakePuzzle.sheep =>
            _Sheep(look, widget.level, _random, _solved, _progress),
          WakePuzzle.typing =>
            _Typing(look, widget.level, _random, _solved, _progress),
          WakePuzzle.shake =>
            _Shake(look, widget.level, widget.shakes, _solved, _progress),
        },
        if (_puzzle != WakePuzzle.math && _puzzle != WakePuzzle.none)
          TextButton(
            onPressed: () => setState(() => _puzzle = WakePuzzle.math),
            child: Text(
              'Do sums instead',
              style: s.sans(14, color: widget.ink.withValues(alpha: 0.75)),
            ),
          ),
      ],
    );
  }
}

class _Look {
  const _Look(this.ink, this.field, this.s);
  final Color ink;
  final Color field;
  final Survey s;
  Color get soft => ink.withValues(alpha: 0.12);
  TextStyle label() => s.mono(11, color: ink.withValues(alpha: 0.8));
}

/// A number pad of our own: no system keyboard over the lock screen.
class _Pad extends StatelessWidget {
  const _Pad(this.look, this.onKey);
  final _Look look;
  final ValueChanged<String> onKey;

  static const List<List<String>> _rows = <List<String>>[
    <String>['1', '2', '3'],
    <String>['4', '5', '6'],
    <String>['7', '8', '9'],
    <String>['⌫', '0', 'OK'],
  ];

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final List<String> row in _rows)
              Row(
                children: <Widget>[
                  for (final String k in row)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: PressScale(
                          onTap: () => onKey(k),
                          semanticLabel: k == '⌫' ? 'Delete' : k,
                          child: Container(
                            height: 50,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: k == 'OK' ? look.ink : look.soft,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: ExcludeSemantics(
                              child: Text(
                                k,
                                style: look.s.sans(
                                  20,
                                  weight: FontWeight.w600,
                                  color: k == 'OK' ? look.field : look.ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      );
}

/// Shared by sums and sheep: a question answered on the pad.
class _NumberEntry extends StatefulWidget {
  const _NumberEntry({
    required this.look,
    required this.question,
    required this.answer,
    required this.onRight,
    required this.onKey,
    super.key,
  });
  final _Look look;
  final Widget question;
  final int answer;
  final VoidCallback onRight;
  final VoidCallback onKey;

  @override
  State<_NumberEntry> createState() => _NumberEntryState();
}

class _NumberEntryState extends State<_NumberEntry> {
  String _typed = '';
  bool _wrong = false;

  void _key(String k) {
    widget.onKey();
    setState(() {
      _wrong = false;
      if (k == '⌫') {
        if (_typed.isNotEmpty) {
          _typed = _typed.substring(0, _typed.length - 1);
        }
      } else if (k == 'OK') {
        if (int.tryParse(_typed) == widget.answer) {
          widget.onRight();
        } else {
          _wrong = _typed.isNotEmpty;
          _typed = '';
          HapticFeedback.vibrate();
        }
      } else if (_typed.length < 5) {
        _typed += k;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          widget.question,
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text(
              _wrong ? 'Not quite' : (_typed.isEmpty ? '—' : _typed),
              style: widget.look.s.display(34, color: widget.look.ink),
            ),
          ),
          const SizedBox(height: 6),
          _Pad(widget.look, _key),
        ],
      );
}

class _Sums extends StatefulWidget {
  const _Sums(this.look, this.level, this.random, this.solved, this.progress);
  final _Look look;
  final int level;
  final math.Random random;
  final VoidCallback solved;
  final VoidCallback progress;

  @override
  State<_Sums> createState() => _SumsState();
}

class _SumsState extends State<_Sums> {
  late final int _total = widget.level + 2;
  int _done = 0;
  late (String, int) _sum = _next();

  (String, int) _next() {
    int r(int from, int to) => from + widget.random.nextInt(to - from + 1);
    switch (widget.level) {
      case 0:
        final int a = r(3, 20), b = r(3, 20);
        return ('$a + $b', a + b);
      case 1:
        final int a = r(30, 99), b = r(11, 29);
        return widget.random.nextBool()
            ? ('$a + $b', a + b)
            : ('$a − $b', a - b);
      default:
        final int a = r(6, 14), b = r(6, 9), c = r(11, 49);
        return ('$a × $b + $c', a * b + c);
    }
  }

  void _right() {
    if (++_done >= _total) {
      widget.solved();
    } else {
      setState(() => _sum = _next());
    }
  }

  @override
  Widget build(BuildContext context) => _NumberEntry(
        key: ValueKey<int>(_done),
        look: widget.look,
        answer: _sum.$2,
        onRight: _right,
        onKey: widget.progress,
        question: Column(
          children: <Widget>[
            Text(
              'SUM ${math.min(_done + 1, _total)} OF $_total',
              style: widget.look.label(),
            ),
            const SizedBox(height: 6),
            FittedBox(
              child: Text(
                _sum.$1,
                style: widget.look.s.display(46, color: widget.look.ink),
              ),
            ),
          ],
        ),
      );
}

class _Sheep extends StatefulWidget {
  const _Sheep(this.look, this.level, this.random, this.solved, this.progress);
  final _Look look;
  final int level;
  final math.Random random;
  final VoidCallback solved;
  final VoidCallback progress;

  @override
  State<_Sheep> createState() => _SheepState();
}

class _SheepState extends State<_Sheep> {
  late final List<String> _field = _build();
  int get _count => _field.where((String c) => c == '🐑').length;

  List<String> _build() {
    final int sheep = 5 + widget.level * 4 + widget.random.nextInt(5);
    final int goats = 3 + widget.level * 3;
    return <String>[
      for (int i = 0; i < sheep; i++) '🐑',
      for (int i = 0; i < goats; i++) widget.random.nextBool() ? '🐄' : '🐖',
      for (int i = 0; i < 6; i++) '🌿',
    ]..shuffle(widget.random);
  }

  @override
  Widget build(BuildContext context) => _NumberEntry(
        look: widget.look,
        answer: _count,
        onRight: widget.solved,
        onKey: widget.progress,
        question: Column(
          children: <Widget>[
            Text('HOW MANY SHEEP?', style: widget.look.label()),
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 2,
                  children: <Widget>[
                    for (final String c in _field)
                      Text(c, style: const TextStyle(fontSize: 24)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

class _Memory extends StatefulWidget {
  const _Memory(this.look, this.level, this.random, this.solved, this.progress);
  final _Look look;
  final int level;
  final math.Random random;
  final VoidCallback solved;
  final VoidCallback progress;

  @override
  State<_Memory> createState() => _MemoryState();
}

class _MemoryState extends State<_Memory> {
  List<int> _pattern = <int>[];
  int _step = 0;
  int? _lit;
  bool _showing = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _deal();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _deal() {
    _pattern = <int>[
      for (int i = 0; i < 4 + widget.level; i++) widget.random.nextInt(9),
    ];
    _show();
  }

  void _show() {
    _step = 0;
    _showing = true;
    int tick = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 350), (Timer t) {
      setState(() {
        final int i = tick ~/ 2;
        // Lit, dark, lit, dark: the same tile twice stays readable.
        _lit = tick.isEven && i < _pattern.length ? _pattern[i] : null;
        if (i >= _pattern.length) {
          _showing = false;
          t.cancel();
        }
      });
      tick++;
    });
    if (mounted) setState(() {});
  }

  void _tap(int i) {
    if (_showing) return;
    widget.progress();
    if (_pattern[_step] != i) {
      HapticFeedback.vibrate();
      _show();
      return;
    }
    _step++;
    if (_step == _pattern.length) {
      widget.solved();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        children: <Widget>[
          Text(
            _showing ? 'WATCH' : 'REPEAT · $_step OF ${_pattern.length}',
            style: widget.look.label(),
          ),
          const SizedBox(height: 12),
          SizedBox.square(
            dimension: 252,
            child: GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              children: <Widget>[
                for (int i = 0; i < 9; i++)
                  PressScale(
                    onTap: () => _tap(i),
                    semanticLabel: 'Tile ${i + 1}',
                    child: AnimatedContainer(
                      key: ValueKey<String>('tile$i'),
                      duration: const Duration(milliseconds: 90),
                      decoration: BoxDecoration(
                        color: _lit == i ? widget.look.ink : widget.look.soft,
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
}

class _Typing extends StatefulWidget {
  const _Typing(this.look, this.level, this.random, this.solved, this.progress);
  final _Look look;
  final int level;
  final math.Random random;
  final VoidCallback solved;
  final VoidCallback progress;

  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> {
  static const List<List<String>> _lines = <List<String>>[
    <String>['good morning', 'time to get up', 'open the curtains'],
    <String>[
      'today starts with a glass of water',
      'the bed will still be here tonight',
      'one foot out and then the other',
    ],
    <String>[
      'I am getting up now, because future me will be grateful.',
      'No more snoozing: the kettle, the shower and the day await.',
    ],
  ];
  late final String _line =
      _lines[widget.level][widget.random.nextInt(_lines[widget.level].length)];
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  static String _plain(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          children: <Widget>[
            Text('TYPE THIS', style: widget.look.label()),
            const SizedBox(height: 8),
            Text(
              _line,
              textAlign: TextAlign.center,
              style: widget.look.s.sans(
                20,
                weight: FontWeight.w600,
                color: widget.look.ink,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _text,
              autocorrect: false,
              enableSuggestions: false,
              style: widget.look.s.sans(18),
              onChanged: (String v) {
                widget.progress();
                if (_plain(v) == _plain(_line)) widget.solved();
              },
            ),
          ],
        ),
      );
}

class _Shake extends StatefulWidget {
  const _Shake(this.look, this.level, this.shakes, this.solved, this.progress);
  final _Look look;
  final int level;
  final Stream<void> Function() shakes;
  final VoidCallback solved;
  final VoidCallback progress;

  @override
  State<_Shake> createState() => _ShakeState();
}

class _ShakeState extends State<_Shake> {
  late final int _goal = const <int>[15, 30, 50][widget.level];
  int _count = 0;
  bool _broken = false;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.shakes().listen(
      (_) {
        widget.progress();
        setState(() => _count++);
        if (_count >= _goal) widget.solved();
      },
      onError: (Object _) {
        if (mounted) setState(() => _broken = true);
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        children: <Widget>[
          Text(
            _broken ? 'NO MOTION SENSOR: DO SUMS INSTEAD' : 'SHAKE HARD',
            style: widget.look.label(),
          ),
          const SizedBox(height: 10),
          Text(
            '${math.max(0, _goal - _count)}',
            style: widget.look.s.display(96, color: widget.look.ink),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: 240,
            child: LinearProgressIndicator(
              value: (_count / _goal).clamp(0, 1),
              color: widget.look.ink,
              backgroundColor: widget.look.soft,
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ],
      );
}
