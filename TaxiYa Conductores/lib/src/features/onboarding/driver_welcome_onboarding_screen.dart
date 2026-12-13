import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../battery/driver_background_diagnostic_screen.dart';

/// Bienvenida visual inicial (4 diapositivas ilustradas + asistente de permisos
/// y ahorro de batería) que se muestra la primera vez que el chofer ingresa.
class DriverWelcomeOnboardingScreen extends StatefulWidget {
  const DriverWelcomeOnboardingScreen({
    super.key,
    required this.onFinished,
    this.initialBrand,
    this.manufacturerLoader,
  });

  final VoidCallback onFinished;
  final DriverPhoneBrand? initialBrand;
  final Future<String?> Function()? manufacturerLoader;

  @override
  State<DriverWelcomeOnboardingScreen> createState() =>
      _DriverWelcomeOnboardingScreenState();
}

class _DriverWelcomeOnboardingScreenState
    extends State<DriverWelcomeOnboardingScreen> {
  final PageController _pageController = PageController();
  int _page = 0;
  bool _showPermissionsPhase = false;

  static const List<_WelcomeSlideData> _slides = <_WelcomeSlideData>[
    _WelcomeSlideData(
      badge: '1 · En línea',
      title: 'Conexión en vivo y mapa libre',
      description:
          'Activá el interruptor En línea para aparecer en el radar. Podés mover y hacer zoom en el mapa sin rebotes y volver a tu posición tocando Mi ubicación.',
      mainIcon: Icons.explore_rounded,
      accentKind: _SlideIllustrationKind.liveMap,
      assetPath: 'assets/onboarding/onboarding_1_mapa.png',
    ),
    _WelcomeSlideData(
      badge: '2 · Pedidos',
      title: 'Aceptá con un toque y lectura por voz',
      description:
          'Cada pedido cercano suena y la app te lo lee en voz alta para que no quites la vista de la calle. Tocá el botón grande de ancho completo para tomarlo primero.',
      mainIcon: Icons.record_voice_over_rounded,
      accentKind: _SlideIllustrationKind.oneTapVoice,
      assetPath: 'assets/onboarding/onboarding_2_pedidos.png',
    ),
    _WelcomeSlideData(
      badge: '3 · En la calle',
      title: 'Ocupado en la calle y taxímetro privado',
      description:
          'Si subís un pasajero en la esquina, tocá Ocupado (viaje de la calle) para pausar pedidos sin desconectarte. También tenés un taxímetro local de referencia.',
      mainIcon: Icons.speed_rounded,
      accentKind: _SlideIllustrationKind.streetAndMeter,
      assetPath: 'assets/onboarding/onboarding_3_herramientas.png',
    ),
    _WelcomeSlideData(
      badge: '4 · Insignias',
      title: '30 insignias y Turno Nocturno',
      description:
          'Subí de Madera a Obsidiana en 5 categorías, incluido el Turno Nocturno (00:00 a 06:00 hs). Ganás hasta 8 segundos de ventaja en pedidos y estadísticas por zona.',
      mainIcon: Icons.workspace_premium_rounded,
      accentKind: _SlideIllustrationKind.badges,
      assetPath: 'assets/onboarding/onboarding_4_insignias.png',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _openPermissionsAssistant() {
    setState(() => _showPermissionsPhase = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_showPermissionsPhase) {
      return DriverBackgroundDiagnosticScreen(
        embeddedInOnboarding: true,
        initialBrand: widget.initialBrand,
        manufacturerLoader: widget.manufacturerLoader,
        onBackToSlides: () => setState(() => _showPermissionsPhase = false),
        onCompleted: widget.onFinished,
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 14, 6),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Guía rápida · ${_page + 1} de ${_slides.length}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _openPermissionsAssistant,
                    child: const Text('Omitir'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _slides.length,
                onPageChanged: (int value) => setState(() => _page = value),
                itemBuilder: (BuildContext context, int index) {
                  final slide = _slides[index];
                  return LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints constraints) {
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - 22)
                                .clamp(0.0, double.infinity),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _WelcomeIllustrationCard(slide: slide)
                                  .animate(key: ValueKey<int>(index))
                                  .fadeIn(duration: 260.ms)
                                  .slideY(begin: 0.05),
                              const SizedBox(height: 20),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.secondary.withValues(
                                      alpha: 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    slide.badge,
                                    style: TextStyle(
                                      color: scheme.secondary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                slide.title,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                slide.description,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  height: 1.4,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List<Widget>.generate(_slides.length, (int i) {
                  final active = i == _page;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 28 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active ? scheme.primary : colors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  );
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Row(
                children: [
                  if (_page > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pageController.previousPage(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                          );
                        },
                        child: const Text('Anterior'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () {
                        if (_page < _slides.length - 1) {
                          _pageController.nextPage(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                          );
                        } else {
                          _openPermissionsAssistant();
                        }
                      },
                      child: Text(
                        _page < _slides.length - 1
                            ? 'Siguiente'
                            : 'Configurar permisos',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SlideIllustrationKind {
  liveMap,
  oneTapVoice,
  streetAndMeter,
  badges,
}

class _WelcomeSlideData {
  const _WelcomeSlideData({
    required this.badge,
    required this.title,
    required this.description,
    required this.mainIcon,
    required this.accentKind,
    required this.assetPath,
  });

  final String badge;
  final String title;
  final String description;
  final IconData mainIcon;
  final _SlideIllustrationKind accentKind;
  final String assetPath;
}

class _WelcomeIllustrationCard extends StatelessWidget {
  const _WelcomeIllustrationCard({required this.slide});

  final _WelcomeSlideData slide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Container(
        height: 184,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              scheme.primary.withValues(alpha: 0.16),
              scheme.secondary.withValues(alpha: 0.10),
            ],
          ),
        ),
        child: Image.asset(
          slide.assetPath,
          width: double.infinity,
          height: 184,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => Padding(
            padding: const EdgeInsets.all(18),
            child: _buildFallbackArtwork(context),
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackArtwork(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    return switch (slide.accentKind) {
          _SlideIllustrationKind.liveMap => Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _MiniPill(
                    icon: Icons.power_settings_new_rounded,
                    label: 'En línea',
                    color: colors.success,
                  ),
                  _MiniPill(
                    icon: Icons.my_location_rounded,
                    label: 'Mi ubicación',
                    color: scheme.secondary,
                  ),
                ],
              ),
              Icon(Icons.local_taxi_rounded, size: 68, color: scheme.primary),
              Text(
                'GPS cada 3 s · Belén y Andalgalá',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          _SlideIllustrationKind.oneTapVoice => Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.volume_up_rounded, color: scheme.secondary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Nuevo viaje desde Hospital Zonal...',
                      style: TextStyle(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              Icon(slide.mainIcon, size: 60, color: scheme.primary),
              Container(
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Aceptar viaje',
                  style: TextStyle(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          _SlideIllustrationKind.streetAndMeter => Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _MiniPill(
                icon: Icons.directions_car_filled_rounded,
                label: 'Ocupado (viaje de la calle)',
                color: colors.warning,
              ),
              Icon(slide.mainIcon, size: 60, color: scheme.secondary),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calculate_outlined, size: 18),
                    SizedBox(width: 8),
                    Text(
                      'Taxímetro local en Hive',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
          _SlideIllustrationKind.badges => Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _BadgeTierDot(label: 'Madera', color: Color(0xFF8B5A2B)),
                  _BadgeTierDot(label: 'Plata', color: Color(0xFF94A3B8)),
                  _BadgeTierDot(label: 'Oro', color: Color(0xFFF59E0B)),
                  _BadgeTierDot(label: 'Obsidiana', color: Color(0xFF312E81)),
                ],
              ),
              Icon(slide.mainIcon, size: 62, color: scheme.primary),
              Text(
                'Turno Nocturno 00:00 a 06:00 hs · +8 s ventaja',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        };
  }
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _BadgeTierDot extends StatelessWidget {
  const _BadgeTierDot({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: color,
          child: const Icon(Icons.star_rounded, size: 16, color: Colors.white),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
