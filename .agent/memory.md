Guarda y consulta la identidad de la empresa TaxiYa, su arquitectura técnica, reglas de negocio, localidades operativas (Belén y Andalgalá), flotas, paleta de colores y decisiones clave del proyecto. Activar siempre que se diseñe, programe, tome decisiones de producto o se inicie una nueva sesión sobre TaxiYa.

Instructions
Memory - Identidad y Arquitectura de TaxiYa
Este documento es la memoria viva del proyecto TaxiYa. Se actualiza cada vez que se incorpora una nueva localidad, regla de negocio, empresa privada o cambio técnico.

1. Identidad de la Empresa y Alcance
Nombre oficial: TaxiYa
Propósito: Plataforma de despacho y conexión entre pasajeros y taxis habilitados en localidades del interior, sin intermediación financiera en el cobro de viajes.
Localidades activas iniciales (esquema `taxiya.localities` / slugs `core.localities`):
- Belén (Catamarca, Argentina — `locality_id = 6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d`, slug `belen`): Opera con 2 empresas privadas de taxis + taxis independientes. Todos con habilitación municipal obligatoria.
- Andalgalá (Catamarca, Argentina — `locality_id = dd97e662-feff-42db-a84a-bf3752e9e714`, slug `andalgala`): Opera únicamente con taxis independientes con habilitación municipal obligatoria.
Escalabilidad: Arquitectura multi-zona preparada para sumar nuevas localidades y flotas sin modificar el código base.

2. Reglas de Negocio Inamovibles
Sin cálculo de tarifas: La plataforma nunca estima ni muestra precios de viaje. El cobro se rige por reloj taxímetro físico o acuerdo directo según ordenanza municipal.
Sin pasarela de pagos por viaje: No se procesan tarjetas, transferencias ni billeteras virtuales para pagar traslados.
Sin comisiones por viaje: No se descuenta porcentaje sobre los recorridos completados.
Monetización directa:
- Suscripciones mensuales vía RevenueCat + Google Play Billing (y a futuro Apple App Store): Plan Gratuito ($0 USD con publicidad), Plan Sin Publicidad ($2 USD/mes) y Plan Premium ($3 USD/mes).
- Publicidad centralizada desde `platform-admin` sobre `core.ad_campaigns` (`core.get_active_banner` + `core.track_ad_event`) mostrada únicamente a usuarios gratuitos, con respaldo automático de Google AdMob si no hay campaña activa en `core`.

3. Ecosistema, Stack Técnico y Entorno Verificado (Costo inicial $0)
Repositorios y Panel Administrativo:
- `taxiya-mobile` (Monorepo Flutter / Dart 3 con `taxiya_core`, `TaxiYa Conductores` y `TaxiYa Pasajeros`).
- Panel maestro multi-app vigente: `platform-admin` (`https://platform-admin-plum.vercel.app`).
- Panel web legado `taxiya-admin` (`Taxi_ya/Panel Web`): **DEPRECADO** (retiro definitivo el **20/12/2026**). **No se crea código nuevo en `Panel Web`.**

Backend y Base de Datos: Supabase (`jblsngzlpstojzwsdchb`, PostgreSQL + PostGIS + Auth + Realtime + Storage) dividido en dos esquemas sincronizados:
- Esquema `core` (plataforma multi-app): `core.apps`, `core.profiles`, `core.app_memberships`, `core.user_activity_daily`, `core.localities` (slugs `belen`, `andalgala`), `core.device_tokens`, `core.ad_campaigns`, `core.get_active_banner`, `core.track_ad_event`, `core.push_logs`, `core.sync_errors`.
  * Regla estricta: prohibido escribir directo desde Flutter en `core` salvo en `core.device_tokens`; todo pasa por `CorePlatformService` usando el cliente autenticado del usuario.
  * `core.record_activity` se invoca con slug (`belen` / `andalgala`, nunca UUID crudo) y throttle mínimo de 15 minutos, difiriendo gates de mantenimiento o versión mínima si existe un viaje activo.
  * `TaxiyaAdBannerWidget` consume exclusivamente `core.get_active_banner` y `core.track_ad_event` (`'impression'` y `'click'`) con respaldo de Google AdMob solo para usuarios `free`. Sin referencias activas a `taxiya.ad_banners` ni a `taxiya-admin` en las apps móviles.
- Esquema `taxiya` (operación exclusiva de taxis): `localities`, `taxi_companies` (con parseo opcional de `phone` / `whatsapp` / `contact_phone`), `profiles`, `driver_details` (incluyendo `is_street_busy`, `permit_expiry_date`, `license_expiry_date`, `insurance_expiry_date`, `rtv_expiry_date`), `trips`, `trip_messages`, `ratings`, `driver_badges`, `badge_configs`, `landmarks`, `support_tickets`.
  * `trips` columnas e historial auditado verificados: `id, passenger_id, driver_id, locality_id, status (searching, requested, accepted, arriving, in_door, in_progress, waiting, waiting_return, completed, cancelled), origin_address, origin_point, dest_address, dest_point, is_round_trip, wait_minutes, scheduled_for, cancel_reason, cancelled_by, accepted_at, arrived_at, started_at, completed_at, updated_at, created_at, rider_name, rider_phone, trip_needs, event_log`.
  * Aceptación atómica por RPC: `taxiya.claim_trip(p_trip_id, p_driver_id)`.
  * `trip_messages`: `id, trip_id, sender_id, message, created_at`.
  * `ratings`: `id, trip_id, passenger_id, driver_id, stars, comment, created_at`.
  * `driver_badges`: `id, driver_id, badge_code, level (1..6), awarded_at, expires_at`.
  * `badge_configs`: `id, locality_id, badge_code, thresholds (integer[6]), updated_at`.
  * `support_tickets`: `id, user_id, trip_id, locality_id, category, description, is_emergency, status (open, in_review, in_progress, resolved, closed), created_at`.
- Buckets de Storage:
  * `taxiya_private` (URLs firmadas de 60 s para selfies de validación, carnets de conducir y habilitaciones municipales).
  * `taxiya_public` (avatares, fotos de autos y `companies/`).
  * `core_public` (creativos WebP de publicidad unificada).

Mapas, Notificaciones Firebase y Geolocalización:
- Mapas: Mapbox GL (`mapbox_maps_flutter` sin `scaleBar`/`logo`/`attribution` en móvil). Token y constantes móviles inyectadas con `--dart-define-from-file=../env.local.json`.
- Notificaciones Push Firebase (proyecto `taxi-ya-78dd0`): `getToken()` / `onTokenRefresh` sobre `core.device_tokens` (`onConflict: 'user_id,app_id,fcm_token'`) y limpieza excluyente del token del dispositivo actual antes de `signOut()`, junto con `flutter_local_notifications` (`22.0.0`), `audioplayers` (`6.8.1`) y `flutter_tts` (`4.2.5`, con query `TTS_SERVICE` en Android).
- Configuración Android verificada:
  * Paquetes y SDK Android: `ar.com.taxiya.pasajeros` (solo permisos GPS en primer plano `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`) y `ar.com.taxiya.conductores` (con divulgación previa obligatoria estilo Google Play antes de `ACCESS_BACKGROUND_LOCATION` y pantalla de diagnóstico **"Evitar cierre en segundo plano"** con guía Motorola/Samsung/Xiaomi).
  * Ambos con `minSdk 24`, `compileSdk 37`, Gradle `8.14`, AGP `8.11.1`, Kotlin `2.2.20`, `JavaVersion.VERSION_17`, R8 `isMinifyEnabled = true` + `isShrinkResources = true` + `proguard-rules.pro`.
- Suscripciones y Publicidad: `purchases_flutter` (`11.0.4`) + `google_mobile_ads` (`9.2.0`). Claves opcionales vía `--dart-define-from-file=../env.local.json`: `REVENUECAT_ANDROID_API_KEY`, `REVENUECAT_IOS_API_KEY` (con modo Sandbox cuando están vacías) y `ADMOB_BANNER_UNIT_ID`.
- Iconos oficiales, avatares y 30 insignias progresivas:
  * Lanzadores: `TaxiYa Conductores/assets/icon/TaxiYa_Conductores.png` y `TaxiYa Pasajeros/assets/icon/TaxiYa_Pasajeros.png`.
  * 24 avatares PNG en `taxiya_core/assets/avatars/` (`conductor_masc_1..8`, `conductor_fem_1..4`, `pasajero_masc_1..6`, `pasajero_fem_1..6`).
  * 30 insignias PNG completas y verificadas (5 categorías × 6 niveles) en `taxiya_core/assets/badges/` (`puntual`, `favorito`, `impecable`, `nocturno`, `veterano` × `1_madera` .. `6_obsidiana`).
Cuentas de prueba QA en Belén: `chofer@taxiya.com` y `pasajero@taxiya.com` (contraseña `TaxiYa2026!`).
Persistencia Offline: `hive_flutter` para operar en zonas periféricas con cortes de señal 4G (perfil, legajo, `last_known_gps` permanente para SMS de pánico, `pending_gps`, último viaje activo, historial de viajes completados `passenger_trip_history_*`, cola cronológica de mutaciones/eventos de viaje, banner cacheado de `core`, horas en línea, metas `badge_configs`, niveles conocidos, `passenger_simple_mode`, `driver_tts_enabled` y configuración local privada `driver_taximeter_config`).

4. Identidad Visual (Paleta de Colores)
Modo Claro (Daylight Mode — contraste reforzado):
- Fondo principal: #F8FAFC
- Superficies / Tarjetas: #FFFFFF (borde #CBD5E1)
- Color primario: #F59E0B (texto sobre primario #0F172A)
- Color secundario: #0284C7
- Texto principal: #0F172A | Texto secundario: #334155
- Estados: Éxito #16A34A | Alerta #EA580C | Error #DC2626
Modo Oscuro (Night Shift Mode):
- Fondo principal: #0B0F19
- Superficies / Tarjetas: #151C2C (borde #263147)
- Color primario: #FBBF24 (texto sobre primario #0B0F19)
- Color secundario: #38BDF8
- Texto principal: #F1F5F9 | Texto secundario: #94A3B8
- Estados: Éxito #22C55E | Alerta #FB923C | Error #F87171

5. Funcionalidades Diferenciales por Fase (Fases 1 a 6C Implementadas)
- Prevención de fallos y blindaje de viajes (Fases 3, 4 y 6A):
  * Aceptación atómica exclusivamente por RPC `taxiya.claim_trip(p_trip_id, p_driver_id)`; si otro móvil tomó el pedido milisegundos antes devuelve vacío, avisa `"Este viaje ya fue tomado por otro móvil"` y refresca la lista sin errores.
  * Interpolación GPS cada 3 s (marcador gris tras 15 s sin señal), seguimiento inteligente de cámara (`_followUserLocation` con botón `"Mi ubicación"`), confirmación visual de pin cuando el error GPS supera 20 m.
  * Watchdog de 4 minutos sin acercamiento protegido contra cortes de 4G (`DriverGhostWatchdogEvaluator`): exige conexión reciente (`last_location_at < 45 s` y sin fallo de envío GPS) antes de contar inactividad; si el chofer pierde señal en camino congela el conteo, extiende margen de gracia al reconectar y sincroniza el avance en cuanto vuelve la señal.
  * Auditoría completa de tiempos en `trips`: envía `updated_at`, `arrived_at` al marcar `in_door`, y `event_log` con estado, actor y timestamp local; ante cortes de 4G, Hive acumula eventos en orden cronológico y `flushPendingTripMutations` los sincroniza en orden estricto al recuperar internet.
- Seguridad y Pánico con respaldo sin señal (Fase 6A): `showTaxiyaEmergencySheet` accesible en viaje activo (Pasajeros y Conductores); intenta registrar `support_tickets` (`is_emergency: true`, timeout 6 s) y ofrece en un toque **Llamar al 911 (`tel:911`)** y **Enviar SMS (`sms:?body=...`)** precargado con últimas coordenadas GPS desde Hive, patente y nombre de chofer/pasajero.
- Permisos Google Play y batería Android (Fase 6A): `TaxiYa Pasajeros` solo usa ubicación en primer plano; `TaxiYa Conductores` muestra divulgación previa obligatoria antes de pedir `ACCESS_BACKGROUND_LOCATION` e incluye diagnóstico en vivo **Evitar cierre en segundo plano** (`DriverBackgroundDiagnosticScreen`) con apertura directa a ajustes del sistema y guías para Motorola, Samsung y Xiaomi.
- Experiencia, seguridad y accesibilidad en Pasajeros y vista en Conductores (Fase 6B):
  * Ficha reforzada del chofer (`PassengerActiveTripCard`): aviso de seguridad fijo `"Comprobá la patente y el color del auto antes de subir"`, avatar/foto, insignias con nivel/material, calificación promedio, badge de empresa con color o `"Taxi independiente"`, marca/modelo/color, foto clickeable del vehículo, habilitación y patente en recuadro de alto contraste respetando `show_plate_public` y `show_permit_public`.
  * Necesidades especiales (`TripNeed` -> `trip_needs`: `large_luggage` Equipaje grande, `wheelchair` Silla de ruedas, `pet` Viajo con mascota) visibles para el chofer en la tarjeta de pedido entrante y viaje activo antes y después de aceptar.
  * Pedido para otra persona (`¿Viaja otra persona?` -> `rider_name` y `rider_phone`): aviso `"Pasajero tercero: [Nombre]"` en Conductores con botones directos **Llamar** y **WhatsApp** al tercero sin perder el **Chat** interno con quien solicitó el taxi.
  * Salida de emergencia tras 2 minutos en `searching` (`PassengerSearchFallbackCard`): mantiene la búsqueda activa y muestra contacto directo a agencias registradas en la localidad (`taxiya.taxi_companies` cuando carguen `phone`/`whatsapp`) y atención/soporte TaxiYa sin inventar números.
  * Historial y objetos olvidados (`PassengerTripHistoryScreen`): lista viajes `completed`, habilita **`"Olvidé algo en este auto"`** dentro de las primeras 24 horas (`support_tickets` vinculado a `trip_id` y `locality_id`) con envío directo prellenado al chofer o soporte por WhatsApp.
  * **Modo simple (letra grande)** para adultos mayores (`simpleModeProvider` en Hive, escala de texto 1.25x, botones ampliados vía `TaxiyaTheme.applySimpleMode`, `PassengerSimpleHomeView` con botón superior discreto **Modo normal** y dos botones gigantes: **`"Mandame un taxi a casa"`** y **`"Pedir taxi donde estoy ahora"`**).
- Herramientas operativas en `TaxiYa Conductores` (Fase 6C):
  * Estado **"Ocupado (viaje de la calle)"** (`is_street_busy`): el chofer permanece `is_online = true` en `platform-admin` y conserva el conteo de horas trabajadas, pero deja de recibir alertas de pedidos y desaparece del radar de taxis libres en `TaxiYa Pasajeros` (`watchOnlineDrivers`).
  * Semáforo preventivo de documentación (`DriverDocumentExpiryEvaluator` + `DriverDocumentExpiryBanner`): alerta amarilla a **30 días o menos**, naranja a **15 días o menos** y roja **vencida** (bloqueante para conectarse solo si vence `permit_expiry_date`), con carga/edición directa de fechas para `permit_expiry_date`, `license_expiry_date`, `insurance_expiry_date` y `rtv_expiry_date` desde Legajo y Configuración.
  * Lectura en voz alta de pedidos entrantes (`flutter_tts` + `DriverTtsService` + interruptor **"Leer pedidos en voz alta"** en `driverTtsEnabledProvider`) anunciando origen, destino, ida y vuelta, necesidades y tercero, junto con botón inferior gigante de ancho completo **"Aceptar viaje"** en `DriverIncomingOrderCard`.
  * **Taxímetro de referencia** privado y 100% local (`DriverTaximeterScreen` + `driverTaximeterProvider`, tarifas guardadas solo en Hive y nunca enviadas a Supabase ni a `TaxiYa Pasajeros`): medición GPS por cuadras de 100 m + espera, con aviso fijo *"Herramienta referencial de uso interno. Respetá las tarifas oficiales vigentes de tu municipio"*.
- Motor de viajes, chat y puntos de referencia (Fases 3 y 4): Puntos personales (tope 2 en Gratuito/Sin Publicidad e ilimitados en Premium) y puntos públicos; pedido inmediato, repetir último viaje, reserva programada (30 min antes; tope 1 activa fuera de Premium), ida y vuelta con espera inteligente (umbral 10 min), chat en tiempo real con cierre 15 min post-viaje y compartir viaje por WhatsApp.
- Sistema de 30 Insignias Progresivas (5 categorías × 6 niveles): `punctual`, `local_fav`, `impeccable`, `night_shift` (00:00–06:00), `veteran` de Madera a Obsidiana con prioridades escalonadas (+2 s / +5 s / +8 s), bordes destacados y acceso temporal a estadísticas zonales.
- Suscripciones y Publicidad (Fase 5 y migración `core`): Pantalla **Planes y Suscripciones** (`TaxiyaPlansScreen`), Taxistas Favoritos (+10 s de ventaja en Premium), Mapa de calor/zonas y tonos personalizados para Conductores Premium, y banners vía `core.get_active_banner` + `core.track_ad_event` (respaldo AdMob) únicamente para plan `free`.
- Rediseño UX/UI móvil — Entrega UX-1 (`taxiya_core` + `TaxiYa Conductores`):
  * Sistema visual móvil documentado en `.agent/taxiya-ux-system.md` (sincronizado en `taxiya_core/.agent/`, `TaxiYa Conductores/.agent/` y `TaxiYa Pasajeros/.agent/`): superficies elevadas en lugar de bordes repetitivos, hojas inferiores con radio `24 px`, botones principales de altura `56 px` y radio `16 px` (Modo simple conserva `62 px`), micro-interacciones con `flutter_animate` y pantallas `Skeleton` pulsantes (`TaxiyaSkeletonBox`, `DriverHomeSkeleton`).
  * `DriverAuthScreen` sin selector de pestañas superior: logotipo oficial (`assets/icon/TaxiYa_Conductores.png`), botón `TaxiyaTaxiActionButton` (`Ingresar`) con animación de taxi arrancando de izquierda a derecha mientras autentica, enlace `"¿No tenés cuenta? Registrate acá"` hacia vista de registro con `"Crear cuenta"` e inicio de sesión automático directo hacia el legajo.
  * `DriverOnboardingScreen` reorganizado en Wizard de 3 pasos con progreso superior y botones `Anterior` / `Siguiente` / `Enviar legajo`: Paso 1 (Tus datos y modalidad: DNI + localidad + empresa o independiente), Paso 2 (Tu vehículo + foto frontal/lateral del auto), Paso 3 (Documentación habilitante + fechas de vencimiento).
  * `DriverWelcomeOnboardingScreen`: bienvenida de 4 diapositivas ilustradas persistida en Hive (`driver_welcome_onboarding_seen` / `driverWelcomeOnboardingProvider`) que desemboca en `DriverBackgroundDiagnosticScreen`, el cual detecta la marca del teléfono con `device_info_plus` (`Xiaomi / Redmi / POCO`, `Motorola`, `Samsung`, `Otro Android`), permite cambiarla manualmente, muestra un carrusel visual paso a paso con esquemas de pantalla y ofrece botones directos para notificaciones, ubicación todo el tiempo (con divulgación previa obligatoria) y optimización de batería.
- Rediseño funcional y visual móvil — Entrega UX-2 (`taxiya_core` + `TaxiYa Conductores`):
  * `TaxiyaDirectionsService` (`taxiya_core`) consume Mapbox Directions API v5 (`mapbox/driving` con `geometries=geojson&overview=full`) con respaldo en línea recta por Haversine si falla la señal. En `DriverHomeScreen`, traza automáticamente con `PolylineAnnotationManager` + marcador en destino cada tramo del viaje activo (`pickup` al aceptar, `destination` al iniciar viaje, `returnOrigin` en regreso de ida y vuelta), muestra píldora con ETA y distancia, y agrega botón **Navegar** en `DriverActiveTripPanel` (`TaxiyaExternalLauncher.openExternalNavigation`).
  * Limpieza del Home en vivo (`DriverHomeScreen`): oculta la tarjeta inferior de estado del vehículo al mostrar `DriverIncomingOrderCard`; muestra `"GPS activo en vivo"` (`TaxiyaDateUtils.driverGpsStatusLabel`) cuando la lectura tiene menos de 15 s; compacta el aviso de batería (`"Configuración pendiente: evitá que Android cierre TaxiYa"`) únicamente cuando la optimización restringe la app; suma botón flotante rápido **Taxímetro** junto a *Mi ubicación* y barra de herramientas uniforme en `DriverActiveTripPanel`.
  * Taxímetro digital (`DriverTaximeterScreen`): tablero oscuro `#0B0F19` de alto contraste con dígitos ámbar tabulares, controles inferiores de `56 px` y configuración de tarifas locales dentro de un modal inferior accesible desde el engranaje en la barra superior.
  * Rendimiento Bento y Mapa de calor real (`DriverPerformanceScreen`): 4 KPIs superiores en grilla Bento Grid, mapa real de Mapbox centrado en Belén o Andalgalá con círculos térmicos (`CircleAnnotationManager`, escala amarillo a rojo) y selector horario deslizable `00:00`–`23:00` sincronizado con `DriverHeatAnalytics.zonesByHour` (sin alterar las 5 ilustraciones de insignias ni su galería de 6 niveles).
  * Ayuda y Apariencia (`driver_help_screen.dart` + `driver_settings_screen.dart`): tarjeta destacada `"Ver guía inicial de 4 pasos"`, FAQs actualizadas y selector horizontal compacto de una sola fila (`DriverCompactThemeSelector`: Claro · Oscuro · Sistema).
- Pulido visual y operativo móvil — Entrega UX-2B (`taxiya_core` + `TaxiYa Conductores`):
  * Ícono monocromático oficial `ic_stat_taxiya.png` (silueta blanca `#FFFFFF` sobre fondo transparente en `drawable-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}`), declarado en `AndroidManifest.xml` (`default_notification_icon` y `default_notification_color` `#F59E0B`), `DriverLocationService` y `DriverHomeScreen` (`@drawable/ic_stat_taxiya` + color `#F59E0B`).
  * `DriverIncomingOrderCard` animada (`flutter_animate` vertical + pulso continuo en borde ámbar) con foto/avatar y nombre del pasajero solicitante (`_PassengerHeaderRow`) y bloque visual de ruta (`_TripRouteVisualBlock`: punto verde Subida + conector + pin rojo Destino). Ante un pedido `searching`, `DriverHomeScreen` consulta el perfil público del solicitante, dibuja pines personalizados **Subida** y **Destino** en el mapa y encuadra la cámara por encima de la tarjeta (`computeDriverMapCameraPadding`).
  * Trazado de ruta en doble capa (`#0F172A` ancho `8.0` como contorno base + línea principal `#F59E0B` o `#0284C7` ancho `5.0`), pines personalizados `PointAnnotation` (`DriverMapPinRenderer` en escala 3x de alta nitidez con tipografía de `38 px` y `iconSize` `1.15` para `Taxi` / `1.05` para `Subida` y `Destino`), orden de capas estricto (`ruta -> pines viaje -> Taxi arriba`) con `setIconAllowOverlap(true)` + `setIconIgnorePlacement(true)`, y encuadre/recentrado inteligente (`computeDriverMapCameraPadding` aplicado también en `_followDriverPosition`, `_centerMapOn` y `_recenterOnDriver` reasegurando el puck pulsante) para no tapar marcadores ni al chofer bajo la tarjeta inferior.
  * `DriverActiveTripPanel`: cabecera con `TaxiyaAvatar` del pasajero, nombre en negrita, subtítulo preciso por etapa (`resolveActiveTripPassengerSubtitle`: `"Esperando recogida"` en `accepted`/`arriving`, `"En la puerta"` en `in_door`, `"Pasajero a bordo"` únicamente en `in_progress`), botón directo de llamada (`Llamar al pasajero`) y bloque visual `_TripRouteVisualBlock`.
  * Ajustes UX-2C previos a Pasajeros (`driver_home_screen.dart`, `driver_trip_widgets.dart`, `driver_taximeter_screen.dart`, `driver_help_screen.dart`):
    - Controles de mapa limpios: botón flotante **Taxímetro** solo en mapa libre (oculto ante pedido entrante o viaje activo para no duplicar el de la barra inferior), botón circular compacto `48x48 px` **Mi ubicación** en el borde derecho ejecutando `easeTo(zoom: 16.2, bearing: 0, padding: _currentCameraPadding())` y manteniendo puck + pin **Taxi** visibles en la capa superior.
    - `DriverActiveTripPanel` colapsable/deslizable (`Expandido` / `Minimizado` con manija superior y flecha): en modo minimizado oculta detalle de pasajero/direcciones liberando >70% de mapa y deja fijos el botón principal de etapa y la barra inferior de 5 acciones.
    - `DriverFloatingTaximeterOverlay` + `showDriverTaximeterRatesSheet`: cápsula digital oscura (`#0B0F19`) en la zona superior del mapa con dígitos ámbar (`#F59E0B`), controles Iniciar/Pausar, Reiniciar, Engranaje y Cerrar sin ocultar la ruta ni el GPS.
    - `DriverOnlineToggleButton`: transición animada (`AnimatedContainer` + `AnimatedSwitcher` + destello radial esmeralda) entre **En línea** (`#16A34A` / `#22C55E`) y **Fuera de línea**.
    - FAQs de conductor ampliadas con el uso de la cápsula flotante de taxímetro y el minimizado de tarjeta de viaje.
  * `TaxiyaTaxiActionButton`: duración mínima visible garantizada de **750 ms** (`minLaunchDuration` + `runWithMinLaunchAnimation`) al tocar **Ingresar** o **Crear cuenta**.
  * Carpetas declaradas en `TaxiYa Conductores/pubspec.yaml` con respaldo vectorial automático: `assets/onboarding/` (`onboarding_1_mapa.png`, `onboarding_2_pedidos.png`, `onboarding_3_herramientas.png`, `onboarding_4_insignias.png`) y `assets/battery_guides/` (`bateria_xiaomi_1.png`, `bateria_xiaomi_2.png`, `bateria_motorola_1.png`, `bateria_motorola_2.png`, `bateria_samsung_1.png`, `bateria_samsung_2.png`, `bateria_generico_1.png`).

6. Protocolo de Actualización
Cuando el usuario pida agregar una localidad, modificar tarifas de suscripción, cambiar reglas de negocio o sumar un módulo, actualizar esta memoria manteniendo la estructura limpia y concreta y sincronizándola en todas las copias `.agent/`.
