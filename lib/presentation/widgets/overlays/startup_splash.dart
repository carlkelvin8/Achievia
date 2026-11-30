import 'dart:async';

import 'package:achievia/core/constants/app_assets.dart';
import 'package:flutter/material.dart';

/// Covers the router only on process startup; the router owns all navigation.
class StartupSplash extends StatefulWidget {
  const StartupSplash({
    super.key,
    required this.initialize,
    required this.child,
  });

  final Future<void> Function() initialize;
  final Widget child;

  @override
  State<StartupSplash> createState() => _StartupSplashState();
}

class _StartupSplashState extends State<StartupSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _ready = false;
  bool _finished = false;
  Object? _error;
  bool _started = false;
  bool _fadeComplete = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await widget.initialize().timeout(const Duration(seconds: 20));
      if (mounted) setState(() => _ready = true);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
        _finished = true;
      } else {
        _startAnimation();
      }
    }
  }

  Future<void> _startAnimation() async {
    await precacheImage(const AssetImage(achieviaWordmark), context);
    if (!mounted) return;
    _controller.forward().whenCompleteOrCancel(() {
      if (mounted) setState(() => _finished = true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final showSplash = !_ready || !_finished;
    final reveal = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.04, 0.48, curve: Curves.easeOut),
    );
    final settle = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.04, 0.72, curve: Curves.easeOutCubic),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_ready && _finished) widget.child,
          if (showSplash || !_ready)
            DecoratedBox(
              decoration: _splashBackground,
              child: Center(
                child: _error != null
                    ? const Text(
                        'Unable to start Achievia. Please close and reopen the app.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xff243b5a),
                          fontSize: 16,
                        ),
                      )
                    : FadeTransition(
                        opacity: reveal,
                        child: ScaleTransition(
                          scale: Tween<double>(
                            begin: reduceMotion ? 1 : .80,
                            end: 1,
                          ).animate(settle),
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: reduceMotion
                                  ? Offset.zero
                                  : const Offset(0, .12),
                              end: Offset.zero,
                            ).animate(settle),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 36,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 260,
                                ),
                                child: Image.asset(
                                  achieviaWordmark,
                                  semanticLabel: 'Achievia',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          if (_ready && _finished && !_fadeComplete)
            IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: reduceMotion ? 0 : 1, end: 0),
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
                onEnd: () {
                  if (mounted) setState(() => _fadeComplete = true);
                },
                builder: (context, opacity, child) =>
                    Opacity(opacity: opacity, child: child),
                child: DecoratedBox(
                  decoration: _splashBackground,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Image.asset(achieviaWordmark),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const _splashBackground = BoxDecoration(
  color: Colors.white,
  gradient: RadialGradient(
    center: Alignment.center,
    radius: .8,
    colors: [Color(0xfff4f8fc), Colors.white],
    stops: [0, 1],
  ),
);
