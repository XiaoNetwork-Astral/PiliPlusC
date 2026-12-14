import 'dart:async' show scheduleMicrotask;
import 'dart:math' show min;

import 'package:flutter/foundation.dart' show ValueListenable, clampDouble;
import 'package:material_ui/material_ui.dart';

// Keep the entry above ordinary routes but out of the way of dialogs.
class MiniPlayerOverlay<T extends Object> extends NavigatorObserver {
  MiniPlayerOverlay({required this.session, required this.builder}) {
    session.addListener(_sync);
  }

  final ValueListenable<T?> session;
  final Widget Function(T) builder;
  OverlayEntry? _entry;
  bool _covered = false;

  void _sync() {
    if (session.value == null) {
      _entry
        ?..remove()
        ..dispose();
      _entry = null;
    } else if (_entry != null) {
      _entry!.markNeedsBuild();
    } else if (navigator?.overlay case final overlay?) {
      final entry = OverlayEntry(
        builder: (_) {
          final value = session.value;
          if (value == null) return const SizedBox.shrink();
          return Visibility(
            visible: !_covered,
            maintainState: true,
            child: builder(value),
          );
        },
      );
      overlay.insert(entry);
      _entry = entry;
    }
  }

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _covered = topRoute is ModalRoute && !topRoute.opaque;
    scheduleMicrotask(_sync);
  }
}

class MiniPlayerWindow extends StatefulWidget {
  const MiniPlayerWindow({
    super.key,
    required this.onRestore,
    required this.onClose,
    required this.child,
  });

  final VoidCallback onRestore;
  final VoidCallback onClose;
  final Widget child;

  @override
  State<MiniPlayerWindow> createState() => _MiniPlayerWindowState();
}

class _MiniPlayerWindowState extends State<MiniPlayerWindow> {
  Offset _anchor = const Offset(1, 1);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.all(12),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom + 64,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const ratio = 16 / 9;
            final width = min(
              min(constraints.maxWidth * 0.42, 280.0),
              constraints.maxHeight * ratio,
            );
            if (width <= 0) return const SizedBox.shrink();
            final height = width / ratio;
            final dx = constraints.maxWidth - width;
            final dy = constraints.maxHeight - height;
            return Stack(
              children: [
                Positioned(
                  left: _anchor.dx * dx,
                  top: _anchor.dy * dy,
                  width: width,
                  height: height,
                  child: GestureDetector(
                    onPanUpdate: (details) {
                      setState(() {
                        _anchor = Offset(
                          dx == 0
                              ? 0
                              : clampDouble(
                                  _anchor.dx + details.delta.dx / dx,
                                  0,
                                  1,
                                ),
                          dy == 0
                              ? 0
                              : clampDouble(
                                  _anchor.dy + details.delta.dy / dy,
                                  0,
                                  1,
                                ),
                        );
                      });
                    },
                    child: _buildWindow(),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildWindow() => Material(
    color: Colors.black,
    elevation: 6,
    borderRadius: const BorderRadius.all(Radius.circular(8)),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Center(child: FittedBox(child: widget.child)),
        Semantics(
          label: '恢复视频详情',
          child: InkWell(onTap: widget.onRestore),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: Semantics(
            label: '关闭播放小窗',
            child: IconButton(
              color: Colors.white,
              style: const ButtonStyle(
                backgroundColor: WidgetStatePropertyAll(Colors.black54),
              ),
              iconSize: 18,
              onPressed: widget.onClose,
              icon: const Icon(Icons.close),
            ),
          ),
        ),
      ],
    ),
  );
}
