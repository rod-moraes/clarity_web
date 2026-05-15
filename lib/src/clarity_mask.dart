/// ClarityMask and ClarityUnmask widgets for masking sensitive content
/// in Microsoft Clarity session recordings.
///
/// These widgets track their child's screen position and sync mask regions
/// to JavaScript, where they are applied as black rectangles over the
/// captured canvas frames.
@JS()
library;

import 'dart:js_interop';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// JS interop for syncing mask regions to the canvas mirror in clarity_web.js
@JS('window.clarityMaskRects')
external set _jsMaskRects(JSArray<JSNumber> value);

@JS('window.clarityUnmaskRects')
external set _jsUnmaskRects(JSArray<JSNumber> value);

// ---------------------------------------------------------------------------
// Registry (internal)
// ---------------------------------------------------------------------------

class _MaskEntry {
  final GlobalKey key;
  _MaskEntry({required this.key});
}

/// Tracks all active [ClarityMask] / [ClarityUnmask] widgets and syncs their
/// screen-space rectangles to `window.clarityMaskRects` and
/// `window.clarityUnmaskRects` every frame so the JS canvas-mirror can
/// black-out masked regions.
class _ClarityMaskRegistry {
  static final _ClarityMaskRegistry instance = _ClarityMaskRegistry._();
  _ClarityMaskRegistry._();

  final Map<int, _MaskEntry> _maskEntries = {};
  final Map<int, _MaskEntry> _unmaskEntries = {};
  int _nextId = 0;
  bool _callbackRegistered = false;

  int register(GlobalKey key, {required bool isMask}) {
    final id = _nextId++;
    if (isMask) {
      _maskEntries[id] = _MaskEntry(key: key);
    } else {
      _unmaskEntries[id] = _MaskEntry(key: key);
    }
    _ensureCallbackRegistered();
    return id;
  }

  void unregister(int id, {required bool isMask}) {
    if (isMask) {
      _maskEntries.remove(id);
    } else {
      _unmaskEntries.remove(id);
    }
    // Clear JS arrays when no entries remain so the JS side stops masking.
    if (_maskEntries.isEmpty && _unmaskEntries.isEmpty) {
      _jsMaskRects = <JSNumber>[].toJS;
      _jsUnmaskRects = <JSNumber>[].toJS;
    }
  }

  // Registers a persistent frame callback (once) that fires after every
  // Flutter frame to push updated positions to JS.
  void _ensureCallbackRegistered() {
    if (_callbackRegistered) return;
    _callbackRegistered = true;
    SchedulerBinding.instance.addPersistentFrameCallback(_onFrame);
  }

  void _onFrame(Duration _) {
    if (_maskEntries.isEmpty && _unmaskEntries.isEmpty) return;
    _jsMaskRects = _rectsFrom(_maskEntries);
    _jsUnmaskRects = _rectsFrom(_unmaskEntries);
  }

  /// Collects screen-space rectangles (in logical pixels) for all entries
  /// whose render objects are currently laid out.
  JSArray<JSNumber> _rectsFrom(Map<int, _MaskEntry> entries) {
    final rects = <JSNumber>[];
    for (final entry in entries.values) {
      final renderBox =
          entry.key.currentContext?.findRenderObject() as RenderBox?;
      if (renderBox == null || !renderBox.hasSize) continue;
      final position = renderBox.localToGlobal(Offset.zero);
      final size = renderBox.size;
      rects.addAll([
        position.dx.toJS,
        position.dy.toJS,
        size.width.toJS,
        size.height.toJS,
      ]);
    }
    return rects.toJS;
  }
}

// ---------------------------------------------------------------------------
// Public widgets
// ---------------------------------------------------------------------------

/// Masks its child content from Clarity session recordings.
///
/// Wrap sensitive widgets with [ClarityMask] to prevent their visual content
/// from being captured. The masked region will appear as a solid black
/// rectangle in recordings.
///
/// Use [ClarityUnmask] inside a [ClarityMask] to selectively reveal
/// non-sensitive parts.
///
/// **Example:**
/// ```dart
/// ClarityMask(
///   child: Column(
///     children: [
///       Text('This text is hidden in recordings'),
///       ClarityUnmask(
///         child: Text('But this text remains visible'),
///       ),
///     ],
///   ),
/// )
/// ```
class ClarityMask extends StatefulWidget {
  /// The widget subtree to mask from session recordings.
  final Widget child;

  /// Creates a widget that masks its child from Clarity recordings.
  const ClarityMask({super.key, required this.child});

  @override
  State<ClarityMask> createState() => _ClarityMaskState();
}

class _ClarityMaskState extends State<ClarityMask> {
  final _childKey = GlobalKey();
  late final int _registryId;

  @override
  void initState() {
    super.initState();
    _registryId =
        _ClarityMaskRegistry.instance.register(_childKey, isMask: true);
  }

  @override
  void dispose() {
    _ClarityMaskRegistry.instance.unregister(_registryId, isMask: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: _childKey, child: widget.child);
  }
}

/// Unmasks its child content within a [ClarityMask] ancestor.
///
/// Use [ClarityUnmask] to selectively reveal non-sensitive content inside a
/// region that is otherwise masked by [ClarityMask].
///
/// Has no effect when used outside of a [ClarityMask].
///
/// **Example:**
/// ```dart
/// ClarityMask(
///   child: Card(
///     child: Column(
///       children: [
///         Text('Account number: ****1234'),  // masked
///         ClarityUnmask(
///           child: Text('Account type: Savings'),  // visible
///         ),
///       ],
///     ),
///   ),
/// )
/// ```
class ClarityUnmask extends StatefulWidget {
  /// The widget subtree to unmask (make visible) in session recordings.
  final Widget child;

  /// Creates a widget that unmasks its child within a masked area.
  const ClarityUnmask({super.key, required this.child});

  @override
  State<ClarityUnmask> createState() => _ClarityUnmaskState();
}

class _ClarityUnmaskState extends State<ClarityUnmask> {
  final _childKey = GlobalKey();
  late final int _registryId;

  @override
  void initState() {
    super.initState();
    _registryId =
        _ClarityMaskRegistry.instance.register(_childKey, isMask: false);
  }

  @override
  void dispose() {
    _ClarityMaskRegistry.instance.unregister(_registryId, isMask: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: _childKey, child: widget.child);
  }
}
