import 'dart:async';
import 'dart:math' as math;

import 'package:achievia/core/utils/inline_html.dart';
import 'package:achievia/domain/entities/widgets/medical_abbreviation_entity.dart';
import 'package:achievia/presentation/widgets/supplementals/supplemental_tile_decoration.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'supplemental_detail_screen.dart';

class AbbreviationList extends StatefulWidget {
  final List<MedicalAbbreviation> items;
  final bool enableFastNavigation;

  const AbbreviationList({
    super.key,
    required this.items,
    this.enableFastNavigation = false,
  });

  @override
  State<AbbreviationList> createState() => _AbbreviationListState();
}

class _AbbreviationListState extends State<AbbreviationList> {
  static final _alphabet = ['#', ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')];
  static const _estimatedRowHeight = 72.0;

  final _controller = ScrollController();
  late _HeightIndex _heightIndex;
  Map<String, int> _firstIndexByLetter = const {};
  String? _activeLetter;
  int? _alignmentIndex;
  GlobalKey? _alignmentKey;
  int _alignmentToken = 0;

  @override
  void initState() {
    super.initState();
    _resetIndex();
    _controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant AbbreviationList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items)) {
      _resetIndex();
      if (_controller.hasClients) _controller.jumpTo(0);
      _alignmentIndex = null;
      _alignmentKey = null;
      _alignmentToken++;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  void _resetIndex() {
    _heightIndex = _HeightIndex(widget.items.length, _estimatedRowHeight);
    final first = <String, int>{};
    for (var i = 0; i < widget.items.length; i++) {
      first.putIfAbsent(_letterFor(widget.items[i]), () => i);
    }
    _firstIndexByLetter = first;
    _activeLetter = widget.items.isEmpty
        ? null
        : _letterFor(widget.items.first);
  }

  String _letterFor(MedicalAbbreviation item) {
    final text = InlineHtml.plain(item.expansion).trim();
    final first = text.isEmpty ? item.abbreviation.trim() : text;
    if (first.isEmpty) return '#';
    final character = first[0].toUpperCase();
    return RegExp(r'^[A-Z]$').hasMatch(character) ? character : '#';
  }

  void _onScroll() {
    if (!_controller.hasClients || widget.items.isEmpty) return;
    final index = _heightIndex.indexAtOffset(_controller.position.pixels);
    final letter = _letterFor(widget.items[index]);
    if (letter != _activeLetter && mounted) {
      setState(() => _activeLetter = letter);
    }
  }

  void _recordHeight(int index, double height) {
    _heightIndex.update(index, height);
  }

  void _jumpToLetter(String letter) {
    final index = _firstIndexByLetter[letter];
    if (index == null || !_controller.hasClients) return;

    _alignmentIndex = index;
    _alignmentKey = GlobalKey(debugLabel: 'abbreviation-$letter');
    setState(() => _activeLetter = letter);
    final targetOffset = _heightIndex.prefixHeight(index);
    final position = _controller.position;
    _controller.jumpTo(
      targetOffset.clamp(0, position.maxScrollExtent).toDouble(),
    );
    _alignTarget(index);
  }

  void _alignTarget(int index, {int attempt = 0}) {
    final token = ++_alignmentToken;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _alignmentToken) return;
      final targetContext = _alignmentKey?.currentContext;
      if (targetContext != null) {
        Scrollable.ensureVisible(
          targetContext,
          alignment: 0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
        );
      } else if (attempt < 2 && _controller.hasClients) {
        final offset = _heightIndex.prefixHeight(index);
        _controller.jumpTo(
          offset.clamp(0, _controller.position.maxScrollExtent).toDouble(),
        );
        _alignTarget(index, attempt: attempt + 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const EmptySupplementalSection();
    if (!widget.enableFastNavigation) {
      return Column(
        children: [
          for (var index = 0; index < widget.items.length; index++) ...[
            _AbbreviationTile(item: widget.items[index]),
            if (index < widget.items.length - 1) const SizedBox(height: 8),
          ],
        ],
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: ListView.builder(
            key: const PageStorageKey('supplemental-abbreviations'),
            controller: _controller,
            // The section already supplies the original 8 px title gap.
            padding: const EdgeInsets.fromLTRB(0, 0, 38, 24),
            itemCount: widget.items.length,
            itemBuilder: (context, index) {
              final item = widget.items[index];
              final rowKey = index == _alignmentIndex ? _alignmentKey : null;
              return _MeasuredAbbreviationRow(
                key: rowKey,
                onHeight: (height) => _recordHeight(index, height),
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: index == widget.items.length - 1 ? 0 : 8,
                  ),
                  child: _AbbreviationTile(item: item),
                ),
              );
            },
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          bottom: 0,
          width: 32,
          child: _AlphabetRail(
            letters: _alphabet,
            available: _firstIndexByLetter.keys.toSet(),
            activeLetter: _activeLetter,
            onSelect: _jumpToLetter,
          ),
        ),
      ],
    );
  }
}

class _AlphabetRail extends StatefulWidget {
  final List<String> letters;
  final Set<String> available;
  final String? activeLetter;
  final ValueChanged<String> onSelect;

  const _AlphabetRail({
    required this.letters,
    required this.available,
    required this.activeLetter,
    required this.onSelect,
  });

  @override
  State<_AlphabetRail> createState() => _AlphabetRailState();
}

class _AlphabetRailState extends State<_AlphabetRail> {
  String? _dragLetter;
  Timer? _hideIndicator;

  @override
  void dispose() {
    _hideIndicator?.cancel();
    super.dispose();
  }

  void _selectAt(double dy, double height) {
    if (widget.letters.isEmpty) return;
    final index = (dy / height * widget.letters.length).floor().clamp(
      0,
      widget.letters.length - 1,
    );
    final letter = widget.letters[index];
    if (!widget.available.contains(letter)) return;
    _hideIndicator?.cancel();
    setState(() => _dragLetter = letter);
    widget.onSelect(letter);
  }

  void _tapLetter(String letter) {
    setState(() => _dragLetter = letter);
    widget.onSelect(letter);
    _finishDrag();
  }

  void _finishDrag() {
    _hideIndicator?.cancel();
    _hideIndicator = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _dragLetter = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          key: const ValueKey('abbreviation-alphabet-rail'),
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (details) =>
              _selectAt(details.localPosition.dy, constraints.maxHeight),
          onVerticalDragUpdate: (details) =>
              _selectAt(details.localPosition.dy, constraints.maxHeight),
          onVerticalDragEnd: (_) => _finishDrag(),
          onVerticalDragCancel: _finishDrag,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                children: [
                  for (final letter in widget.letters)
                    Expanded(
                      child: Semantics(
                        button: true,
                        enabled: widget.available.contains(letter),
                        label: letter == '#'
                            ? 'Numbers and symbols'
                            : 'Letter $letter',
                        onTap: widget.available.contains(letter)
                            ? () => _tapLetter(letter)
                            : null,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.available.contains(letter)
                              ? () => _tapLetter(letter)
                              : null,
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 100),
                              style: theme.textTheme.labelSmall!.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: !widget.available.contains(letter)
                                    ? theme.colorScheme.onSurface.withValues(
                                        alpha: 0.24,
                                      )
                                    : letter == widget.activeLetter
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              child: Text(letter),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_dragLetter != null)
                Positioned(
                  right: 36,
                  top:
                      ((widget.letters.indexOf(_dragLetter!) + 0.5) /
                                  widget.letters.length *
                                  constraints.maxHeight -
                              20)
                          .clamp(0.0, math.max(0, constraints.maxHeight - 40)),
                  child: IgnorePointer(
                    child: Material(
                      key: const ValueKey('abbreviation-letter-indicator'),
                      elevation: 3,
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(18),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Text(
                          _dragLetter == '#' ? '# 0–9' : _dragLetter!,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Estimated row extents are corrected as lazy list children are laid out.
/// Prefix queries and offset-to-index lookups stay logarithmic during drags.
class _HeightIndex {
  final List<double> _tree;
  final List<double> _values;

  _HeightIndex(int length, double estimate)
    : _tree = List<double>.filled(length + 1, 0),
      _values = List<double>.filled(length, estimate) {
    for (var i = 1; i <= length; i++) {
      _tree[i] = estimate * (i & -i);
    }
  }

  void _add(int index, double delta) {
    for (var i = index + 1; i < _tree.length; i += i & -i) {
      _tree[i] += delta;
    }
  }

  void update(int index, double value) {
    if (index < 0 || index >= _values.length) return;
    final delta = value - _values[index];
    if (delta.abs() < 0.5) return;
    _values[index] = value;
    _add(index, delta);
  }

  double prefixHeight(int count) {
    var sum = 0.0;
    for (var i = count.clamp(0, _values.length).toInt(); i > 0; i -= i & -i) {
      sum += _tree[i];
    }
    return sum;
  }

  int indexAtOffset(double offset) {
    if (_values.isEmpty) return 0;
    var index = 0;
    var sum = 0.0;
    var bit = 1;
    while ((bit << 1) < _tree.length) {
      bit <<= 1;
    }
    while (bit != 0) {
      final next = index + bit;
      if (next < _tree.length && sum + _tree[next] <= offset) {
        index = next;
        sum += _tree[next];
      }
      bit >>= 1;
    }
    return index.clamp(0, _values.length - 1).toInt();
  }
}

class _MeasuredAbbreviationRow extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onHeight;

  const _MeasuredAbbreviationRow({
    super.key,
    required this.onHeight,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _MeasuredAbbreviationRender(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _MeasuredAbbreviationRender renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _MeasuredAbbreviationRender extends RenderProxyBox {
  _MeasuredAbbreviationRender(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

class _AbbreviationTile extends StatelessWidget {
  final MedicalAbbreviation item;

  const _AbbreviationTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: supplementalTileDecoration(theme),
        child: InkWell(
          onTap: () => SupplementalDetailScreen.open(
            context,
            title: item.abbreviation,
            content: item.expansion,
            description: item.description,
          ),
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: theme.colorScheme.primary,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: InlineHtmlText(
                          item.abbreviation,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InlineHtmlText(
                      item.expansion,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // One simple arrow: the item can be opened.
                  Icon(
                    Icons.chevron_right,
                    key: const ValueKey('abbreviation-chevron'),
                    color: theme.colorScheme.onSurfaceVariant,
                    size: 26,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
