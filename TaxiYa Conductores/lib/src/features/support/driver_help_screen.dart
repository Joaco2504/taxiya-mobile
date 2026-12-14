import 'package:flutter/material.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../onboarding/driver_welcome_onboarding_screen.dart';

/// Abre "Ayuda y guía de uso" con guía inicial de 4 pasos, tarjetas y preguntas frecuentes del conductor.
Future<void> openDriverHelpScreen({
  required BuildContext context,
  required Profile profile,
  required String localityName,
  String? activeTripId,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TaxiyaHelpGuideScreen(
        profile: profile,
        roleLabel: 'Chofer',
        localityName: localityName,
        activeTripId: activeTripId,
        topBanner: const _ReplayWelcomeBanner(),
        guideCards: const <TaxiyaHelpGuideCardData>[
          TaxiyaHelpGuideCardData(
            stepLabel: 'Paso 1',
            title: 'Conectate con GPS en vivo',
            description:
                'Tocá En línea para compartir tu móvil cada 3 segundos. Si falla el 4G, se respalda en Hive.',
            icon: Icons.power_settings_new_rounded,
          ),
          TaxiyaHelpGuideCardData(
            stepLabel: 'Paso 2',
            title: 'Tomá pedidos con un toque',
            description:
                'Los viajes cercanos suenan, se leen en voz alta y trazan la ruta directa hasta el pasajero.',
            icon: Icons.notifications_active_rounded,
          ),
          TaxiyaHelpGuideCardData(
            stepLabel: 'Paso 3',
            title: 'Marcá cada etapa y esperas',
            description:
                'Usá el botón principal grande con una sola mano: En camino, En la puerta, En curso y Fin.',
            icon: Icons.touch_app_rounded,
          ),
          TaxiyaHelpGuideCardData(
            stepLabel: 'Paso 4',
            title: 'Sumá insignias y 0% comisión',
            description:
                'Cobrás directo al pasajero sin comisiones. Con puntualidad y Turno Nocturno ganás prioridad.',
            icon: Icons.workspace_premium_rounded,
          ),
        ],
        faqItems: const <TaxiyaFaqItemData>[
          TaxiyaFaqItemData(
            question: '¿TaxiYa descuenta comisiones por viaje?',
            answer:
                'No. TaxiYa nunca descuenta porcentaje por tus viajes ni fija tarifas. Trabajás con reloj taxímetro o tarifa habilitada local.',
          ),
          TaxiyaFaqItemData(
            question: '¿Para qué sirve el botón Ocupado (viaje de la calle)?',
            answer:
                'Si levantás un pasajero en la calle, activalo para pausar alertas de la app sin desconectarte ni perder el conteo de horas trabajadas. Al terminar lo desactivás con un toque.',
          ),
          TaxiyaFaqItemData(
            question: '¿Cómo funciona el Taxímetro de referencia privado?',
            answer:
                'Calcula un importe referencial en tu teléfono según tu bajada de bandera, ficha cada 100 metros y espera configuradas. Es 100% privado, no se envía al pasajero ni al servidor.',
          ),
          TaxiyaFaqItemData(
            question: '¿Cómo uso el taxímetro sin perder de vista el mapa?',
            answer:
                'Al tocar Taxímetro desde el mapa libre o desde la barra de un viaje activo, se abre una cápsula digital oscura en la parte superior del mapa para iniciar, pausar o ajustar valores sin tapar la ruta ni tu GPS.',
          ),
          TaxiyaFaqItemData(
            question:
                '¿Cómo minimizo la tarjeta del viaje para ver el mapa más grande?',
            answer:
                'Deslizá hacia abajo sobre la tarjeta del viaje activo o tocá la flecha arriba a la derecha para ocultarle el detalle. Quedan siempre fijos el botón principal de etapa y la barra inferior de 5 acciones.',
          ),
          TaxiyaFaqItemData(
            question:
                '¿Cómo activo o desactivo la lectura de pedidos en voz alta?',
            answer:
                'Entrá en Configuración y activá o apagá "Leer pedidos en voz alta". Podés probar cómo suena el anuncio antes de salir a trabajar.',
          ),
          TaxiyaFaqItemData(
            question:
                '¿Cómo funcionan los 6 niveles de insignias (Madera a Obsidiana)?',
            answer:
                'Las 5 categorías (Puntual, Favorito del Pueblo, Servicio Impecable, Turno Nocturno de 00:00 a 06:00 y Veterano Local) suben de Madera a Cobre, Plata, Oro, Diamante y Obsidiana. Suman hasta 8 segundos de prioridad, bordes destacados y estadísticas por zona.',
          ),
          TaxiyaFaqItemData(
            question:
                '¿Qué pasa si acepto un viaje y no avanzo hacia el origen?',
            answer:
                'Con señal activa, a los 3 minutos sin acercarte suena un aviso preventivo y a los 4 minutos el pedido se libera para otro móvil. Si perdés 4G en camino, la liberación se pausa.',
          ),
          TaxiyaFaqItemData(
            question: '¿Cómo funciona la espera en viajes de ida y vuelta?',
            answer:
                'Si la espera pedida es de 5 o 10 minutos, marcás En espera hasta emprender el regreso. Si supera los 10 minutos, elegís en pantalla si esperás o liberás el viaje para seguir trabajando.',
          ),
        ],
        ticketCategories: const <String>[
          'Problema con un pasajero',
          'Falla de GPS o mapa',
          'Renovación de habilitación',
          'Insignias y rendimiento',
          'Suscripción / publicidad',
          'Otro reclamo',
        ],
      ),
    ),
  );
}

class _ReplayWelcomeBanner extends StatelessWidget {
  const _ReplayWelcomeBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;

    return Card(
      elevation: 3,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => DriverWelcomeOnboardingScreen(
                onFinished: () => Navigator.of(context).pop(),
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.slideshow_rounded,
                  color: scheme.primary,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Ver guía inicial de 4 pasos',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Repasá mapa libre, pedidos por voz, taxímetro e insignias.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
