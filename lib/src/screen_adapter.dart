import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nop/utils.dart';

abstract class ScreenPixelRatio {
  const ScreenPixelRatio();
  double? resolvePixelRatio(ui.Size size, double devicePixelRatio);
}

typedef RatioScaleRange = ({double min, double max});

/// iPhone Duo unfolded
/// const duoE = 0.70;
/// iPhone Duo folded
/// const duoS = 0.68;
/// Generic ratio
/// const custom = 0.45;
class ScreenPixelRatioSize extends ScreenPixelRatio {
  const new({
    this.designSize = const .new(402, 874),
    this.desktopScaleFactor = 0.92,
    this.range = (min: 0.92, max: 1.12),
  });

  /// Design size; adjusts devicePixelRatio based on [ui.Size.shortestSide]
  final ui.Size designSize;
  final RatioScaleRange range;
  final double desktopScaleFactor;

  @override
  double? resolvePixelRatio(ui.Size size, double devicePixelRatio) {
    var newPixelRatio = devicePixelRatio;

    switch (defaultTargetPlatform) {
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        newPixelRatio = newPixelRatio * desktopScaleFactor;
      case .iOS || .android || .fuchsia:
        final ratio = (size.shortestSide / designSize.shortestSide).clamp(
          range.min,
          range.max,
        );
        newPixelRatio =
            devicePixelRatio /
            ratio; // logical short side = physical short side x ratio
    }

    return newPixelRatio;
  }
}

mixin ScreenAdapterBinding on WidgetsBinding {
  /// [GestureBinding]
  @override
  void initInstances() {
    super.initInstances();

    platformDispatcher.onPointerDataPacket = _handlePointerDataPacket;
  }

  @override
  void unlocked() {
    super.unlocked();
    _flushPointerEventQueue();
  }

  final Queue<PointerEvent> _pendingPointerEvents = Queue<PointerEvent>();

  void _handlePointerDataPacket(ui.PointerDataPacket packet) {
    // We convert pointer data to logical pixels so that e.g. the touch slop can be
    // defined in a device-independent manner.
    try {
      _pendingPointerEvents.addAll(
        PointerEventConverter.expand(packet.data, _devicePixelRatioForView),
      );
      if (!locked) {
        _flushPointerEventQueue();
      }
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'gestures library',
          context: ErrorDescription('while handling a pointer data packet'),
        ),
      );
    }
  }

  double? _devicePixelRatioForView(int viewId) {
    final newPixelRatio = _screens[viewId];
    if (newPixelRatio case var d?) {
      return d;
    }
    _screens.removeWhere((id, _) => platformDispatcher.view(id: id) == null);

    final view = platformDispatcher.view(id: viewId);
    return getPixelRatio(view?.display) ?? view?.devicePixelRatio;
  }

  @override
  void cancelPointer(int pointer) {
    if (_pendingPointerEvents.isEmpty && !locked) {
      scheduleMicrotask(_flushPointerEventQueue);
    }
    _pendingPointerEvents.addFirst(PointerCancelEvent(pointer: pointer));
  }

  void _flushPointerEventQueue() {
    assert(!locked);

    while (_pendingPointerEvents.isNotEmpty) {
      handlePointerEvent(_pendingPointerEvents.removeFirst());
    }
  }

  /// [GestureBinding] -- end

  ScreenPixelRatio? _screenPixelRatio;
  set screenPixelRatio(ScreenPixelRatio? v) {
    _screenPixelRatio = v;
    Log.w('layout changed.');
    handleMetricsChanged();
  }

  double? _resolvePixelRatio(ui.Size size, double devicePixelRatio) {
    return _screenPixelRatio?.resolvePixelRatio(size, devicePixelRatio);
  }

  final _screens = <int, double>{};

  double? getPixelRatio(ui.Display? display) {
    if (display == null) return null;

    final physicalSize = display.size;
    final devicePixelRatio = display.devicePixelRatio;
    final size = physicalSize / devicePixelRatio;
    return _resolvePixelRatio(size, devicePixelRatio);
  }

  @override
  ViewConfiguration createViewConfigurationFor(RenderView renderView) {
    final rate = renderView.flutterView.display.refreshRate;
    if (resamplingEnabled) {
      samplingOffset = .new(milliseconds: -1000 ~/ rate - 1);
    }

    final newPixelRatio = getPixelRatio(renderView.flutterView.display);
    if (newPixelRatio == null) {
      return ViewConfiguration.fromView(renderView.flutterView);
    }
    _screens[renderView.flutterView.viewId] = newPixelRatio;

    final physicalConstraints = BoxConstraints.fromViewConstraints(
      renderView.flutterView.physicalConstraints,
    );

    return .new(
      physicalConstraints: physicalConstraints,
      logicalConstraints: physicalConstraints / newPixelRatio,
      devicePixelRatio: newPixelRatio,
    );
  }
}

final class MyFlutterBinding extends WidgetsFlutterBinding
    with ScreenAdapterBinding {
  MyFlutterBinding._() {
    _instance = this;
  }

  static MyFlutterBinding? _instance;
  static MyFlutterBinding get instance => BindingBase.checkInstance(_instance);
  static MyFlutterBinding ensureInitialized() {
    if (_instance == null) {
      MyFlutterBinding._();
    }
    return MyFlutterBinding.instance;
  }
}
