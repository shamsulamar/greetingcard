import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../greeting_wall.dart';
import '../send_counter.dart';

const _treeAsset = 'assets/images/wishing_tree.webp';
const _treeAspect = 1662 / 1191;

const _ink = Color(0xFF5B3527);
const _string = Color(0xFFB8894A);

const _tagColors = [
  Color(0xFFFFF4DC),
  Color(0xFFFBD9DF),
  Color(0xFFFFE2CC),
  Color(0xFFEDE0F5),
  Color(0xFFF7E6B8),
];

/// Points along the lower edge of the canopy, as fractions of the tree
/// image, in the order they are filled. They alternate sides so a few notes
/// already spread across the tree.
const _anchors = [
  Offset(0.26, 0.57),
  Offset(0.69, 0.55),
  Offset(0.38, 0.49),
  Offset(0.77, 0.49),
  Offset(0.20, 0.51),
  Offset(0.62, 0.51),
  Offset(0.85, 0.44),
  Offset(0.14, 0.47),
  Offset(0.32, 0.54),
  Offset(0.48, 0.47),
  Offset(0.55, 0.43),
  Offset(0.90, 0.43),
];

/// Sideways shifts from an anchor, as fractions of the tree width, so a tag
/// on a longer string can hang beside the one above it.
const _shifts = [0.0, -0.055, 0.055];

/// Tag widths to try, as fractions of the tree width: the largest one that
/// fits every note on the tree wins.
const _tagScales = [0.12, 0.105, 0.092, 0.08];

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  int _count = 0;
  List<PublicNote> _notes = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _treeRequested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Start loading the tree while the notes are fetched.
    if (!_treeRequested) {
      _treeRequested = true;
      precacheImage(const AssetImage(_treeAsset), context);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    if (!kIsWeb) {
      setState(() {
        _count = 0;
        _notes = const [];
        _loading = false;
      });
      return;
    }
    try {
      final notes = await todaysPublicNotes();
      if (!mounted) {
        return;
      }
      setState(() {
        _notes = notes;
        _count = notes.length;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = 'Could not load the wall.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _ink,
        title: const Text('Greetings today'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF8EF), Color(0xFFFBE6E2), Color(0xFFF6DCC8)],
          ),
        ),
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _ink))
              : _error != null
              ? Center(
                  child: Text(_error!, style: const TextStyle(color: _ink)),
                )
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                        child: Column(
                          children: [
                            Text(
                              malaysiaTodayLabel(),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: _ink.withValues(alpha: 0.75),
                              ),
                            ),
                            Text(
                              '$_count',
                              style: theme.textTheme.displayMedium?.copyWith(
                                fontFamily: 'serif',
                                color: _ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Greetings sent today',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontFamily: 'serif',
                                color: _ink,
                              ),
                            ),
                            if (_notes.isEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                'No public notes yet.\nSend a greeting to hang one on the tree.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _ink.withValues(alpha: 0.75),
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 40),
                      sliver: SliverToBoxAdapter(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 960),
                            child: _WishingTree(notes: _notes),
                          ),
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

class _Placement {
  const _Placement(this.note, this.anchor, this.drop, this.phase);

  final PublicNote note;

  /// Where the string is tied, as fractions of the tree image.
  final Offset anchor;

  /// String length in pixels.
  final double drop;
  final double phase;
}

class _Layout {
  const _Layout({
    required this.tagWidth,
    required this.tagHeight,
    required this.placed,
    required this.taken,
    required this.overflow,
  });

  final double tagWidth;
  final double tagHeight;
  final List<_Placement> placed;
  final List<Rect> taken;
  final List<PublicNote> overflow;
}

/// Hangs as many notes as fit on the tree, newest first, without tags
/// overlapping. Each tier of strings is one tag lower than the last.
_Layout _layoutTags(
  List<PublicNote> notes,
  double width,
  double height,
  double scale,
) {
  final tagWidth = (width * scale).clamp(64.0, 120.0);
  final tagHeight = tagWidth * 1.25;
  final queue = notes.reversed.toList();
  final placed = <_Placement>[];
  final taken = <Rect>[];
  final shortest = height * 0.02;
  for (var tier = 0; tier < 4; tier++) {
    for (final shift in _shifts) {
      for (final base in _anchors) {
        if (queue.isEmpty) {
          break;
        }
        final anchor = Offset(base.dx + shift, base.dy);
        final drop = shortest + tier * (tagHeight + 12) + (shift == 0 ? 0 : 6);
        final rect = Rect.fromLTWH(
          anchor.dx * width - tagWidth / 2,
          anchor.dy * height + drop + 8,
          tagWidth,
          tagHeight,
        );
        if (rect.left < 0 ||
            rect.right > width ||
            rect.bottom > height * 1.02 ||
            taken.any((other) => other.inflate(5).overlaps(rect))) {
          continue;
        }
        taken.add(rect);
        final note = queue.removeAt(0);
        placed.add(
          _Placement(note, anchor, drop, (note.text.hashCode % 628) / 100),
        );
      }
    }
  }
  return _Layout(
    tagWidth: tagWidth,
    tagHeight: tagHeight,
    placed: placed,
    taken: taken,
    overflow: queue,
  );
}

/// The tree with notes hanging from its canopy. Notes that do not fit on the
/// tree are shown as tags below it.
class _WishingTree extends StatefulWidget {
  const _WishingTree({required this.notes});

  final List<PublicNote> notes;

  @override
  State<_WishingTree> createState() => _WishingTreeState();
}

class _WishingTreeState extends State<_WishingTree>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSway();
  }

  @override
  void didUpdateWidget(covariant _WishingTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSway();
  }

  void _syncSway() {
    final still = MediaQuery.of(context).disableAnimations;
    if (widget.notes.isEmpty || still) {
      _sway.stop();
    } else if (!_sway.isAnimating) {
      _sway.repeat();
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = width / _treeAspect;

        late _Layout layout;
        for (final scale in _tagScales) {
          layout = _layoutTags(widget.notes, width, height, scale);
          if (layout.overflow.isEmpty) {
            break;
          }
        }
        final tagWidth = layout.tagWidth;
        final tagHeight = layout.tagHeight;
        final placed = layout.placed;
        final overflow = layout.overflow;
        final taken = layout.taken;
        final bottom = taken.fold<double>(
          height,
          (value, rect) => math.max(value, rect.bottom),
        );

        return Column(
          children: [
            SizedBox(
              width: width,
              height: bottom,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    width: width,
                    height: height,
                    child: Image.asset(
                      _treeAsset,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                  // Longest strings first, so the tags hanging above cover
                  // the strings that pass behind them.
                  for (final spot in placed.reversed)
                    Positioned(
                      left: spot.anchor.dx * width - tagWidth / 2,
                      top: spot.anchor.dy * height - 3,
                      width: tagWidth,
                      child: AnimatedBuilder(
                        animation: _sway,
                        builder: (context, child) => Transform.rotate(
                          alignment: Alignment.topCenter,
                          angle:
                              math.sin(_sway.value * 2 * math.pi + spot.phase) *
                              0.05,
                          child: child,
                        ),
                        child: _HangingTag(
                          note: spot.note,
                          stringLength: spot.drop,
                          width: tagWidth,
                          height: tagHeight,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (overflow.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                'More greetings',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontFamily: 'serif',
                  color: _ink,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  for (final note in overflow)
                    _NoteTag(note: note, width: tagWidth, height: tagHeight),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _HangingTag extends StatelessWidget {
  const _HangingTag({
    required this.note,
    required this.stringLength,
    required this.width,
    required this.height,
  });

  final PublicNote note;
  final double stringLength;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5,
          height: 5,
          decoration: const BoxDecoration(
            color: _string,
            shape: BoxShape.circle,
          ),
        ),
        Container(width: 1.4, height: stringLength + 6, color: _string),
        _NoteTag(note: note, width: width, height: height),
      ],
    );
  }
}

class _NoteTag extends StatelessWidget {
  const _NoteTag({
    required this.note,
    required this.width,
    required this.height,
  });

  final PublicNote note;
  final double width;
  final double height;

  void _open(BuildContext context, Color color) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 28, 28, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                note.text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'serif',
                  fontSize: 20,
                  height: 1.45,
                  color: _ink,
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _tagColors[note.text.hashCode.abs() % _tagColors.length];
    final fontSize = (width * 0.115).clamp(9.5, 13.5);
    return Semantics(
      button: true,
      label: note.text,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => _open(context, color),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            width: width,
            height: height,
            padding: EdgeInsets.fromLTRB(
              width * 0.1,
              width * 0.16,
              width * 0.1,
              width * 0.1,
            ),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFD9B47A), width: 1),
              boxShadow: [
                BoxShadow(
                  color: _ink.withValues(alpha: 0.18),
                  blurRadius: 6,
                  offset: const Offset(1, 4),
                ),
              ],
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: -width * 0.11,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        border: Border.all(color: _string),
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    note.text,
                    textAlign: TextAlign.center,
                    maxLines: ((height - width * 0.26) / (fontSize * 1.3))
                        .floor()
                        .clamp(1, 8),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: fontSize,
                      height: 1.3,
                      color: _ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
