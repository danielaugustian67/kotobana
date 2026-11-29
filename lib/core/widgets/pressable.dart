import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Wraps [callback] so it fires a light haptic first; null stays null so buttons keep their disabled state.
VoidCallback? withHaptic(VoidCallback? callback) => callback == null
    ? null
    : () {
        HapticFeedback.lightImpact();
        callback();
      };

/// iOS-style press feedback: the child shrinks and dims while held, then fires a light haptic.
/// With [onTap] null it only adds the visual effect, so it can wrap a widget that handles taps itself.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.semanticLabel});

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  var _down = false;
  Offset? _origin;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    Widget child = AnimatedScale(
      scale: _down ? 0.97 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: AnimatedOpacity(
        opacity: _down ? 0.8 : 1,
        duration: const Duration(milliseconds: 120),
        child: widget.child,
      ),
    );
    if (onTap != null) {
      child = Semantics(
        button: true,
        label: widget.semanticLabel,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: withHaptic(onTap), child: child),
      );
    }
    // Listener sees raw pointers outside the gesture arena, so it never steals a tap from the child.
    return Listener(
      onPointerDown: (e) {
        _origin = e.position;
        _set(true);
      },
      // A drag means the user is scrolling, not pressing; release like iOS does.
      onPointerMove: (e) {
        final origin = _origin;
        if (origin != null && (e.position - origin).distance > kTouchSlop) _set(false);
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: child,
    );
  }
}
