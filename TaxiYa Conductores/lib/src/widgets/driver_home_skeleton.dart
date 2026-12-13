import 'package:flutter/material.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Skeleton pulsante inicial para reemplazar pantallas de carga vacías mientras
/// cargan el perfil del chofer, su legajo y el mapa.
class DriverHomeSkeleton extends StatelessWidget {
  const DriverHomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: Column(
                children: [
                  const SizedBox(height: 112),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          const TaxiyaSkeletonBox(
                            width: double.infinity,
                            height: double.infinity,
                            borderRadius: 24,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.local_taxi_rounded,
                                  color: scheme.primary,
                                  size: 22,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Preparando mapa y datos...',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 220),
                ],
              ),
            ),
          ),
          // Barra superior flotante en formato skeleton.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Material(
                  color: scheme.surface,
                  elevation: 3,
                  shadowColor: Colors.black.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        TaxiyaSkeletonBox(width: 38, height: 38, isCircle: true),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TaxiyaSkeletonBox(
                                width: 140,
                                height: 15,
                                borderRadius: 8,
                              ),
                              SizedBox(height: 6),
                              TaxiyaSkeletonBox(
                                width: 96,
                                height: 11,
                                borderRadius: 6,
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 12),
                        TaxiyaSkeletonBox(
                          width: 78,
                          height: 30,
                          borderRadius: 999,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Hoja inferior elevada simulando el panel de conexión.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Material(
              color: scheme.surface,
              elevation: 8,
              shadowColor: Colors.black.withValues(alpha: 0.16),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colors.border.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TaxiyaSkeletonBox(
                                  width: 170,
                                  height: 18,
                                  borderRadius: 8,
                                ),
                                SizedBox(height: 8),
                                TaxiyaSkeletonBox(
                                  width: 220,
                                  height: 13,
                                  borderRadius: 6,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 14),
                          TaxiyaSkeletonBox(
                            width: 58,
                            height: 34,
                            borderRadius: 999,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Row(
                        children: [
                          Expanded(
                            child: TaxiyaSkeletonBox(
                              height: 52,
                              borderRadius: 16,
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: TaxiyaSkeletonBox(
                              height: 52,
                              borderRadius: 16,
                            ),
                          ),
                        ],
                      ),
                    ],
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
