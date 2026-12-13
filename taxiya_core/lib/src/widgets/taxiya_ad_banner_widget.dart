import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/taxiya_env.dart';
import '../core_platform/core_platform_helpers.dart';
import '../core_platform/core_platform_models.dart';
import '../core_platform/core_platform_providers.dart';
import '../models/taxiya_models.dart';
import '../providers/core_providers.dart';
import '../screens/taxiya_plans_screen.dart';
import '../theme/taxiya_theme.dart';

/// Inicializador seguro de Google Mobile Ads para Android e iOS.
abstract final class TaxiyaAdRuntime {
  static bool _initialized = false;

  static Future<void> ensureInitialized() async {
    if (_initialized || kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
    } catch (_) {
      // Ignora fallos en emuladores o pruebas headless sin servicios Play.
    }
  }

  static String get resolvedBannerUnitId {
    final overrideId = TaxiyaEnv.adMobBannerUnitId.trim();
    if (overrideId.isNotEmpty) return overrideId;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return TaxiyaEnv.defaultIosTestBannerUnitId;
    }
    return TaxiyaEnv.defaultAndroidTestBannerUnitId;
  }
}

/// Banner unificado conectado a `core.get_active_banner` y `core.track_ad_event`.
/// - Se oculta por completo (`SizedBox.shrink`) para usuarios con `no_ads` o `premium`.
/// - Resuelve la localidad a slug válido (nunca envía UUIDs a `core`).
/// - Registra `'impression'` una única vez por campaña renderizada y `'click'`
///   antes de ejecutar la acción (`whatsapp`, `url`, `deep_link`, `none`).
/// - Si no hay campaña activa en `core`, intenta el respaldo existente de AdMob
///   únicamente para usuarios gratuitos; si tampoco hay anuncio, se oculta sin
///   dejar espacios vacíos.
class TaxiyaAdBannerWidget extends ConsumerStatefulWidget {
  const TaxiyaAdBannerWidget({
    super.key,
    this.localityId,
    this.subscriptionTier,
    this.role,
    this.placement = CoreAdPlacement.homeBanner,
    this.compact = false,
    this.disablePlatformAdsForTest = false,
    this.onOpenSettings,
    this.onOpenHelp,
    this.urlLauncherOverride,
  });

  final String? localityId;
  final SubscriptionTier? subscriptionTier;
  final TaxiyaRole? role;
  final String placement;
  final bool compact;
  final bool disablePlatformAdsForTest;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenHelp;

  @visibleForTesting
  final Future<bool> Function(Uri uri)? urlLauncherOverride;

  @override
  ConsumerState<TaxiyaAdBannerWidget> createState() =>
      _TaxiyaAdBannerWidgetState();
}

class _TaxiyaAdBannerWidgetState extends ConsumerState<TaxiyaAdBannerWidget> {
  BannerAd? _adMobBanner;
  bool _adMobLoaded = false;
  bool _adMobAttempted = false;
  String? _lastScheduledImpressionCampaignId;

  @override
  void dispose() {
    _adMobBanner?.dispose();
    super.dispose();
  }

  void _ensureAdMobFallbackLoaded() {
    if (_adMobAttempted || widget.disablePlatformAdsForTest || kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    _adMobAttempted = true;

    unawaited(() async {
      await TaxiyaAdRuntime.ensureInitialized();
      if (!mounted) return;
      try {
        final banner = BannerAd(
          adUnitId: TaxiyaAdRuntime.resolvedBannerUnitId,
          size: AdSize.banner,
          request: const AdRequest(),
          listener: BannerAdListener(
            onAdLoaded: (Ad ad) {
              if (!mounted) {
                ad.dispose();
                return;
              }
              setState(() {
                _adMobBanner = ad as BannerAd;
                _adMobLoaded = true;
              });
            },
            onAdFailedToLoad: (Ad ad, LoadAdError error) {
              ad.dispose();
              if (mounted) {
                setState(() {
                  _adMobBanner = null;
                  _adMobLoaded = false;
                });
              }
            },
          ),
        );
        await banner.load();
      } catch (_) {
        // Sin AdMob disponible, el contenedor queda colapsado sin espacio vacío.
      }
    }());
  }

  void _openPlans(BuildContext context, TaxiyaRole role) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TaxiyaPlansScreen(role: role)),
    );
  }

  void _scheduleImpressionTracking(String campaignId) {
    if (_lastScheduledImpressionCampaignId == campaignId) return;
    _lastScheduledImpressionCampaignId = campaignId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(corePlatformServiceProvider).trackAdImpression(campaignId),
      );
    });
  }

  Future<void> _launchExternalUri(Uri uri) async {
    try {
      if (widget.urlLauncherOverride != null) {
        await widget.urlLauncherOverride!(uri);
        return;
      }
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // No interrumpe el uso de la app si no hay navegador o WhatsApp instalado.
    }
  }

  Future<void> _onTapCoreBanner(
    BuildContext context,
    CoreBannerAd banner,
    TaxiyaRole role,
  ) async {
    final type = CoreAdActionResolver.normalizeActionType(banner.actionType);
    if (type == CoreAdActionResolver.typeNone) return;

    // Registra el clic en `core.track_ad_event` antes de disparar la acción.
    await ref.read(corePlatformServiceProvider).trackAdClick(banner.campaignId);

    if (type == CoreAdActionResolver.typeDeepLink) {
      final target = CoreAdActionResolver.resolveDeepLink(banner.actionValue);
      if (target != null) {
        if (!context.mounted) return;
        switch (target) {
          case CoreDeepLinkTarget.plans:
            _openPlans(context, role);
            return;
          case CoreDeepLinkTarget.settings:
            widget.onOpenSettings?.call();
            return;
          case CoreDeepLinkTarget.help:
            widget.onOpenHelp?.call();
            return;
        }
      }
      final fallbackUri = CoreAdActionResolver.parseSafeWebUri(
        banner.actionValue,
      );
      if (fallbackUri != null) {
        await _launchExternalUri(fallbackUri);
      }
      return;
    }

    final externalUri = CoreAdActionResolver.resolveExternalUri(
      actionType: type,
      actionValue: banner.actionValue,
      campaignTitle: banner.displayTitle,
    );
    if (externalUri != null) {
      await _launchExternalUri(externalUri);
    }
  }

  List<Locality> _safeReadLocalities() {
    final loaded = ref.watch(localitiesProvider).value;
    if (loaded != null && loaded.isNotEmpty) return loaded;
    try {
      return ref.read(hiveCacheProvider).loadLocalities();
    } catch (_) {
      return const <Locality>[];
    }
  }

  Profile? _safeReadProfile() {
    if (widget.subscriptionTier != null &&
        widget.localityId != null &&
        widget.role != null) {
      return null;
    }
    final live = ref.watch(currentProfileProvider).value;
    if (live != null) return live;
    try {
      return ref.read(hiveCacheProvider).loadProfile();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _safeReadProfile();
    final effectiveTier =
        widget.subscriptionTier ??
        profile?.subscriptionTier ??
        SubscriptionTier.free;

    // Sin Publicidad y Premium ocultan todos los anuncios sin dejar espacio vacío.
    if (effectiveTier.hidesAds) {
      return const SizedBox.shrink();
    }

    final effectiveRole =
        widget.role ?? profile?.role ?? ref.watch(coreAppConfigProvider).role;

    final localities = _safeReadLocalities();
    final rawLocality = widget.localityId ?? profile?.localityId;
    final localitySlug = CoreLocalityNormalizer.resolveLocalitySlug(
      localityIdOrName: rawLocality,
      localities: localities,
    );

    final bannerAsync = ref.watch(
      coreActiveBannerProvider(
        CoreBannerQuery(
          localitySlug: localitySlug,
          placement: widget.placement,
          userId: profile?.id,
        ),
      ),
    );

    final coreBanner = bannerAsync.value?.banner;
    if (coreBanner != null) {
      _scheduleImpressionTracking(coreBanner.campaignId);
      return _CoreSponsorBannerCard(
        banner: coreBanner,
        compact: widget.compact,
        onTapBanner: coreBanner.hasAction
            ? () => unawaited(
                _onTapCoreBanner(context, coreBanner, effectiveRole),
              )
            : null,
        onTapRemoveAds: () => _openPlans(context, effectiveRole),
      );
    }

    if (!bannerAsync.isLoading) {
      _ensureAdMobFallbackLoaded();
    }

    if (_adMobLoaded && _adMobBanner != null) {
      return _AdMobFallbackContainer(
        banner: _adMobBanner!,
        compact: widget.compact,
        onTapRemoveAds: () => _openPlans(context, effectiveRole),
      );
    }

    // Sin campañas activas ni AdMob cargado, se oculta sin dejar espacio vacío.
    return const SizedBox.shrink();
  }
}

class _CoreSponsorBannerCard extends StatelessWidget {
  const _CoreSponsorBannerCard({
    required this.banner,
    required this.compact,
    required this.onTapBanner,
    required this.onTapRemoveAds,
  });

  final CoreBannerAd banner;
  final bool compact;
  final VoidCallback? onTapBanner;
  final VoidCallback onTapRemoveAds;

  @override
  Widget build(BuildContext context) {
    final semantic = Theme.of(context).extension<TaxiyaSemanticColors>()!;
    final scheme = Theme.of(context).colorScheme;
    final imgHeight = compact ? 42.0 : 48.0;
    final actionLabel = banner.actionLabelAr;

    return Container(
      decoration: BoxDecoration(
        color: semantic.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: semantic.border),
      ),
      child: InkWell(
        onTap: onTapBanner,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 10,
            vertical: compact ? 7 : 8,
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: imgHeight * 1.45,
                  height: imgHeight,
                  child: banner.imageUrl != null
                      ? Image.network(
                          banner.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _SponsorThumbPlaceholder(
                            name: banner.displayTitle,
                          ),
                        )
                      : _SponsorThumbPlaceholder(name: banner.displayTitle),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            banner.isHouseAd ? 'TaxiYa' : 'Publicidad local',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        if (actionLabel != null) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              actionLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                color: semantic.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      banner.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _RemoveAdsChip(onPressed: onTapRemoveAds),
            ],
          ),
        ),
      ),
    );
  }
}

class _SponsorThumbPlaceholder extends StatelessWidget {
  const _SponsorThumbPlaceholder({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final letter = name.trim().isNotEmpty
        ? name.trim().characters.first.toUpperCase()
        : 'T';
    return Container(
      color: scheme.primary.withValues(alpha: 0.14),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          fontWeight: FontWeight.w900,
          color: scheme.primary,
          fontSize: 18,
        ),
      ),
    );
  }
}

class _AdMobFallbackContainer extends StatelessWidget {
  const _AdMobFallbackContainer({
    required this.banner,
    required this.compact,
    required this.onTapRemoveAds,
  });

  final BannerAd banner;
  final bool compact;
  final VoidCallback onTapRemoveAds;

  @override
  Widget build(BuildContext context) {
    final semantic = Theme.of(context).extension<TaxiyaSemanticColors>()!;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: compact ? 4 : 6),
      decoration: BoxDecoration(
        color: semantic.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: semantic.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Espacio patrocinado',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: semantic.textSecondary,
                ),
              ),
              _RemoveAdsChip(onPressed: onTapRemoveAds),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: banner.size.width.toDouble(),
            height: banner.size.height.toDouble(),
            child: AdWidget(ad: banner),
          ),
        ],
      ),
    );
  }
}

class _RemoveAdsChip extends StatelessWidget {
  const _RemoveAdsChip({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final semantic = Theme.of(context).extension<TaxiyaSemanticColors>()!;
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: semantic.border),
        ),
        child: Text(
          'Quitar anuncios',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: semantic.textSecondary,
          ),
        ),
      ),
    );
  }
}
