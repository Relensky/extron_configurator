import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

// ============================================================================
// [PINCH ZOOM]: pinch on a trackpad (a MacBook's, a Windows precision
// touchpad) to make the whole app larger or smaller - the Interface Size in
// App Config, in the same steps as its list.
//
// One ScaleGestureRecognizer at the root, for trackpad gestures only.
// Flutter's gesture arena gives a pinch to the deepest widget that wants it,
// so the floor plans, drawings and every InteractiveViewer still zoom
// themselves, and a two-finger scroll still scrolls. Only a pinch nothing
// else claims reaches here. A widget that reads raw trackpad events instead
// of gestures (a Listener's onPointerPanZoom...) wraps itself in
// [ClaimTrackpadPinch]. Same as the CTS Dashboard's (lib/widgets/app_scale.dart).
// ============================================================================

/// The Interface Size steps, smallest to largest - App Config's list
/// without "Follow the system".
const List<double> kInterfaceSizeSteps = [
  0.5, 0.6, 0.7, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, //
];

/// The step closest to [scale] (0, "follow the system", counts as 100%).
double nearestInterfaceSize(double scale) {
  final s = scale <= 0 ? 1.0 : scale;
  var best = kInterfaceSizeSteps.first;
  for (final step in kInterfaceSizeSteps) {
    if ((step - s).abs() < (best - s).abs()) best = step;
  }
  return best;
}

class TrackpadPinchZoom extends StatefulWidget {
  const TrackpadPinchZoom({
    super.key,
    required this.scale,
    required this.onScale,
    required this.child,
  });

  /// The Interface Size now; 0 follows the system.
  final double scale;

  /// Told each new step as the pinch passes it.
  final ValueChanged<double> onScale;
  final Widget child;

  @override
  State<TrackpadPinchZoom> createState() => _TrackpadPinchZoomState();
}

class _TrackpadPinchZoomState extends State<TrackpadPinchZoom> {
  double? _start;
  double? _last;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: <Type, GestureRecognizerFactory>{
          ScaleGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
            () => ScaleGestureRecognizer(
                supportedDevices: const {PointerDeviceKind.trackpad}),
            (r) => r
              ..onStart = (_) {
                _start = widget.scale <= 0 ? 1.0 : widget.scale;
                _last = nearestInterfaceSize(widget.scale);
              }
              ..onUpdate = (d) {
                final start = _start;
                // A two-finger pan has no scale - left to scroll.
                if (start == null || (d.scale - 1).abs() < 0.02) return;
                final z = nearestInterfaceSize(start * d.scale);
                if (z == _last) return;
                _last = z;
                widget.onScale(z);
              }
              ..onEnd = (_) {
                _start = null;
                _last = null;
              },
          ),
        },
        child: widget.child,
      );
}

/// For a widget that handles a trackpad pinch itself from raw pointer events
/// (a Listener's onPointerPanZoom...): takes the pinch in the gesture arena
/// so the app-wide pinch zoom leaves it alone.
class ClaimTrackpadPinch extends StatelessWidget {
  const ClaimTrackpadPinch({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: <Type, GestureRecognizerFactory>{
          ScaleGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
            () => ScaleGestureRecognizer(
                supportedDevices: const {PointerDeviceKind.trackpad}),
            (r) => r..onStart = (_) {},
          ),
        },
        child: child,
      );
}
