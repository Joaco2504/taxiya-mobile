---
name: taxiya-ux-system
description: Reglas del sistema visual y de experiencia de usuario móvil (UX/UI) de TaxiYa para aplicaciones Flutter en Belén y Andalgalá. Activar al diseñar o modificar pantallas en taxiya_core, TaxiYa Conductores y TaxiYa Pasajeros.
---

# Sistema Visual y UX Móvil de TaxiYa

Este documento define las pautas visuales y de interacción de las aplicaciones móviles de TaxiYa (`taxiya_core`, `TaxiYa Conductores` y `TaxiYa Pasajeros`). Complementa `.agent/memory.md` y `.agent/textos-app-es-ar.md`.

## 1. Jerarquía Visual y Superficies Elevadas

- **Jerarquía clara por tamaño, peso y aire:**
  - Títulos principales de pantalla: `22–24 px`, peso `w800`, color primario de texto (`#0F172A` en claro, `#F1F5F9` en oscuro).
  - Subtítulos y encabezados de sección: `16–18 px`, peso `w700`.
  - Cuerpo operativo: `14–15 px`, `height: 1.35–1.4`.
  - Etiquetas secundarias y ayudas: `12.5–13 px`, color secundario (`#475569` en claro, `#94A3B8` en oscuro).
- **Superficies elevadas en lugar de bordes grises repetitivos:**
  - Las tarjetas (`Card`) y paneles flotantes se distinguen del fondo por elevación suave (`elevation: 2` en claro con sombra `#140F172A`, `elevation: 1` en oscuro) y bordes muy sutiles (`alpha: 0.45`), radio `18 px`, evitando encerrar cada bloque en recuadros grises gruesos.
  - En **Modo simple (adultos mayores)** sí se conservan bordes marcados de `2 px` por contraste y accesibilidad visual.
- **Hojas inferiores (`BottomSheet`):**
  - Radio superior obligatorio de **`24 px`** (`BorderRadius.vertical(top: Radius.circular(24))`), `showDragHandle: true` y relleno contrastado con la superficie del tema activo.

## 2. Botones y Controles Táctiles (Uso con una mano)

- **Botón principal (`FilledButton` / `TaxiyaTaxiActionButton`):**
  - Altura mínima **`56 px`** (`minimumSize: Size(double.infinity, 56)`), radio **`16 px`** (`BorderRadius.circular(16)`), tipografía `16 px` peso `w700–w800`.
  - En acciones de inicio de sesión o registro, usar `TaxiyaTaxiActionButton`, que desplaza suavemente el ícono del taxi de izquierda a derecha mientras autentica para dar respuesta visual inmediata sin bloquear al usuario con spinners mudos.
- **Botón secundario (`OutlinedButton`):**
  - Altura mínima **`52 px`**, radio **`16 px`**.
- **Modo simple:** mantiene altura mínima de **`62 px`** en botones principales para lectura fácil.

## 3. Retroalimentación Animada y Pantallas `Skeleton`

- **Micro-interacciones con `flutter_animate`:**
  - Entradas breves (`220–320 ms`, `Curves.easeOutCubic`) con fade + desplazamiento corto (`slideY` / `slideX`) en tarjetas, pasos de formularios y diálogos.
  - Nunca animar de más ni retrasar acciones urgentes del chofer (aceptar viaje, botón de pánico, cambios de estado).
- **Prohibido `CircularProgressIndicator` centrado en pantalla blanca como carga inicial:**
  - Reemplazar las pantallas de carga inicial completas por componentes **`Skeleton` pulsantes** (`TaxiyaSkeletonBox`, `DriverHomeSkeleton`) que replican la estructura visual de la pantalla que está por aparecer (barra superior, mapa y tarjeta inferior).
  - En los tests de widgets que rendericen `Skeleton` con animación repetitiva, avanzar con `tester.pump(const Duration(milliseconds: 250))` en lugar de `pumpAndSettle()`.

## 4. Formularios Progresivos y Onboarding Guiado

- **Flujos largos en pasos (`Wizard`):**
  - Dividir formularios extensos (como el alta de legajo) en **3 pasos concretos** con barra de progreso superior (`Paso X de 3`), validación por paso y navegación clara **`Anterior` / `Siguiente`**.
- **Auth sin fricción:**
  - Priorizar una vista limpia de ingreso (logotipo + campos con íconos + botón de acción + enlace inferior `"¿No tenés cuenta? Registrate acá"`) antes que pestañas divididas.
  - Al registrarse desde la app, iniciar sesión automáticamente cuando el servidor entregue sesión o permita ingreso directo, pasando directo al paso siguiente sin obligar a volver al login.
- **Onboarding visual y diagnóstico asistido por marca:**
  - Primer ingreso guiado con **4 diapositivas visuales** (con indicadores animados y opción `"Omitir"`), seguido de un asistente práctico de permisos (notificaciones, ubicación todo el tiempo con divulgación previa estilo Google Play) y ahorro de batería adaptado automáticamente a la marca detectada con `device_info_plus` (**Xiaomi / Redmi / POCO**, **Motorola**, **Samsung**, **Otro Android**), permitiendo también cambiar la marca manualmente.
