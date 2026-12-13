import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

/// Bloque `Skeleton` pulsante para reemplazar indicadores de carga centrados en blanco.
class TaxiyaSkeletonBox extends StatelessWidget {
  const TaxiyaSkeletonBox({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = 12,
    this.isCircle = false,
  });

  final double? width;
  final double height;
  final double borderRadius;
  final bool isCircle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? const Color(0xFF1E293B)
        : const Color(0xFFE2E8F0);

    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: baseColor,
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : BorderRadius.circular(borderRadius),
      ),
    );

    return box
        .animate(onPlay: (AnimationController c) => c.repeat(reverse: true))
        .fade(
          begin: 0.42,
          end: 0.92,
          duration: 850.ms,
          curve: Curves.easeInOut,
        );
  }
}

/// Botón principal de TaxiYa (56 px, radio 16 px) con animación de arranque de taxi
/// de izquierda a derecha con estela luminosa (duración mínima visible de 750 ms).
class TaxiyaTaxiActionButton extends StatefulWidget {
  const TaxiyaTaxiActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.loadingLabel = 'Iniciando...',
    this.icon,
  });

  /// Duración mínima visible de la carrera de taxi al iniciar sesión o enviar.
  static const Duration minLaunchDuration = Duration(milliseconds: 750);

  /// Ejecuta [action] asegurando al menos [minDuration] de espera visible.
  static Future<T> runWithMinLaunchAnimation<T>(
    Future<T> Function() action, {
    Duration minDuration = minLaunchDuration,
  }) async {
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      action(),
      Future<void>.delayed(minDuration),
    ]);
    return results[0] as T;
  }

  final String label;
  final String loadingLabel;
  final bool loading;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  State<TaxiyaTaxiActionButton> createState() => _TaxiyaTaxiActionButtonState();
}

class _TaxiyaTaxiActionButtonState extends State<TaxiyaTaxiActionButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _taxiCtrl;
  Timer? _minHoldTimer;
  bool _holdingMinAnimation = false;

  @override
  void initState() {
    super.initState();
    _taxiCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.loading) {
      _startRace();
    }
  }

  void _startRace() {
    _minHoldTimer?.cancel();
    _holdingMinAnimation = true;
    _taxiCtrl.repeat();
    _minHoldTimer = Timer(
      TaxiyaTaxiActionButton.minLaunchDuration,
      _onMinLaunchElapsed,
    );
  }

  void _onMinLaunchElapsed() {
    if (!mounted) return;
    _holdingMinAnimation = false;
    if (!widget.loading) {
      setState(() {});
      _taxiCtrl
        ..stop()
        ..reset();
    }
  }

  @override
  void didUpdateWidget(covariant TaxiyaTaxiActionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.loading && widget.loading) {
      _startRace();
    } else if (oldWidget.loading && !widget.loading) {
      if (!_holdingMinAnimation) {
        _taxiCtrl
          ..stop()
          ..reset();
      }
    }
  }

  @override
  void dispose() {
    _minHoldTimer?.cancel();
    _taxiCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showLaunchAnimation = widget.loading || _holdingMinAnimation;
    final enabled = !showLaunchAnimation && widget.onPressed != null;

    if (!showLaunchAnimation) {
      return SizedBox(
        height: 56,
        width: double.infinity,
        child: FilledButton(
          onPressed: enabled ? widget.onPressed : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 56,
      width: double.infinity,
      child: Material(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final maxW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 280.0;
            return AnimatedBuilder(
              animation: _taxiCtrl,
              builder: (BuildContext context, Widget? child) {
                final t = Curves.easeInOutCubic.transform(_taxiCtrl.value);
                final taxiLeft = -32.0 + (maxW + 24.0) * t;
                final trailWidth = (taxiLeft + 24.0).clamp(0.0, maxW);
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: trailWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0.0),
                              Colors.white.withValues(alpha: 0.28),
                              scheme.onPrimary.withValues(alpha: 0.16),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      top: 30,
                      child: Container(
                        height: 2,
                        decoration: BoxDecoration(
                          color: scheme.onPrimary.withValues(alpha: 0.24),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      left: taxiLeft,
                      top: 7,
                      child: Icon(
                        Icons.local_taxi_rounded,
                        size: 22,
                        color: scheme.onPrimary,
                      ),
                    ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 6,
                      child: Text(
                        widget.loadingLabel,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onPrimary.withValues(alpha: 0.94),
                          fontSize: 12,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
