import 'dart:math' as math;

import 'package:flutter/material.dart';

class AnimatedTomatoIcon extends StatefulWidget {
  const AnimatedTomatoIcon({super.key, this.size = 64});

  final double size;

  @override
  State<AnimatedTomatoIcon> createState() => _AnimatedTomatoIconState();
}

class _AnimatedTomatoIconState extends State<AnimatedTomatoIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Tomato',
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          child: Text('🍅', style: TextStyle(fontSize: widget.size, height: 1)),
          builder: (context, child) {
            final sway = math.sin((_controller.value - 0.5) * math.pi);
            final bob = math.sin(_controller.value * math.pi);
            return Transform.translate(
              offset: Offset(0, -4 * bob),
              child: Transform.rotate(
                angle: 0.08 * sway,
                child: Transform.scale(
                  scale: 1 + 0.025 * bob,
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}