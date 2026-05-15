import 'package:flutter/widgets.dart';

/// Masks its child content from Clarity session recordings.
///
/// On non-web platforms this widget is a no-op and simply renders its child.
class ClarityMask extends StatelessWidget {
  /// The widget subtree to mask from session recordings.
  final Widget child;

  /// Creates a widget that masks its child from Clarity recordings.
  const ClarityMask({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

/// Unmasks its child content within a [ClarityMask] ancestor.
///
/// On non-web platforms this widget is a no-op and simply renders its child.
class ClarityUnmask extends StatelessWidget {
  /// The widget subtree to unmask (make visible) in session recordings.
  final Widget child;

  /// Creates a widget that unmasks its child within a masked area.
  const ClarityUnmask({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}
