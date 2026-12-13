import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../features/documents/driver_document_alerts_banner.dart';
import '../services/image_upload_helper.dart';

/// Wizard progresivo de 3 pasos para cargar el legajo digital del chofer:
/// 1. Tus datos y modalidad (DNI, localidad, empresa o independiente)
/// 2. Tu vehículo (marca/modelo, color, tipo, patente, móvil y foto del auto)
/// 3. Documentación habilitante (selfie, carnet, habilitación y vencimientos)
class DriverOnboardingScreen extends ConsumerStatefulWidget {
  const DriverOnboardingScreen({
    super.key,
    required this.profile,
    this.existingDetails,
    this.onCompleted,
  });

  final Profile profile;
  final DriverDetails? existingDetails;
  final VoidCallback? onCompleted;

  @override
  ConsumerState<DriverOnboardingScreen> createState() =>
      _DriverOnboardingScreenState();
}

class _DriverOnboardingScreenState
    extends ConsumerState<DriverOnboardingScreen> {
  final _step1FormKey = GlobalKey<FormState>();
  final _step2FormKey = GlobalKey<FormState>();

  int _step = 0;
  bool _submitting = false;
  String? _errorText;

  // Paso 1: Tus datos y modalidad
  String? _localityId;
  String? _selectedCompanyId; // null = Taxista independiente
  final _dniCtrl = TextEditingController();

  // Paso 2: Tu vehículo y foto frontal/lateral
  String _selectedBrand = ArgentinaVehicles.modelsByBrand.keys.first;
  String _selectedModel = ArgentinaVehicles.modelsByBrand.values.first.first;
  String _selectedColor = ArgentinaVehicles.commonColors.first;
  String _selectedType = ArgentinaVehicles.vehicleTypes.first;
  final _customBrandCtrl = TextEditingController();
  final _customModelCtrl = TextEditingController();
  final _customColorCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _mobileUnitCtrl = TextEditingController();
  Uint8List? _carPhotoBytes;

  // Paso 3: Documentación habilitante y fechas de vencimiento
  Uint8List? _selfieBytes;
  Uint8List? _licenseFrontBytes;
  Uint8List? _licenseBackBytes;
  Uint8List? _permitBytes;
  DateTime? _permitExpiryDate;
  DateTime? _licenseExpiryDate;
  DateTime? _insuranceExpiryDate;
  DateTime? _rtvExpiryDate;

  @override
  void initState() {
    super.initState();
    final d = widget.existingDetails;
    _localityId = widget.profile.localityId;
    _selectedCompanyId = d?.companyId;

    if (d != null) {
      _dniCtrl.text = d.dni ?? '';
      _plateCtrl.text = d.plateNumber ?? '';
      _permitExpiryDate = d.permitExpiryDate;
      _licenseExpiryDate = d.licenseExpiryDate;
      _insuranceExpiryDate = d.insuranceExpiryDate;
      _rtvExpiryDate = d.rtvExpiryDate;
      if (d.carBrand != null &&
          ArgentinaVehicles.modelsByBrand.containsKey(d.carBrand)) {
        _selectedBrand = d.carBrand!;
        final models = ArgentinaVehicles.modelsByBrand[_selectedBrand]!;
        if (d.carModel != null && models.contains(d.carModel)) {
          _selectedModel = d.carModel!;
        } else {
          _selectedModel = ArgentinaVehicles.customOption;
          _customModelCtrl.text = d.carModel ?? '';
        }
      } else if (d.carBrand != null && d.carBrand!.isNotEmpty) {
        _selectedBrand = ArgentinaVehicles.customOption;
        _customBrandCtrl.text = d.carBrand!;
        _selectedModel = ArgentinaVehicles.customOption;
        _customModelCtrl.text = d.carModel ?? '';
      }

      if (d.carColor != null &&
          ArgentinaVehicles.commonColors.contains(d.carColor)) {
        _selectedColor = d.carColor!;
      } else if (d.carColor != null && d.carColor!.isNotEmpty) {
        _selectedColor = 'Otro';
        _customColorCtrl.text = d.carColor!;
      }

      if (d.carType != null &&
          ArgentinaVehicles.vehicleTypes.contains(d.carType)) {
        _selectedType = d.carType!;
      } else if (d.carType?.toLowerCase() == 'sedan') {
        _selectedType = ArgentinaVehicles.vehicleTypes.first;
      }
    }

    _mobileUnitCtrl.text =
        widget.existingDetails?.municipalMobileNum ??
        ref.read(hiveCacheProvider).driverMobileUnit ??
        '';
  }

  @override
  void dispose() {
    _dniCtrl.dispose();
    _customBrandCtrl.dispose();
    _customModelCtrl.dispose();
    _customColorCtrl.dispose();
    _plateCtrl.dispose();
    _mobileUnitCtrl.dispose();
    super.dispose();
  }

  bool _isBelen(List<Locality> localities) {
    for (final l in localities) {
      if (l.id == _localityId) {
        return l.name.toLowerCase().contains('bel');
      }
    }
    return false;
  }

  Future<void> _pickDocExpiry({
    required String helpText,
    required DateTime? current,
    required ValueChanged<DateTime> onSelected,
  }) async {
    final now = DateTime.now();
    final initial = current ?? now.add(const Duration(days: 180));
    final first = DateTime(now.year - 2, 1, 1);
    final last = DateTime(now.year + 10, 12, 31);
    final safeInitial = initial.isBefore(first)
        ? first
        : (initial.isAfter(last) ? last : initial);
    final picked = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: first,
      lastDate: last,
      helpText: helpText,
    );
    if (picked != null && mounted) {
      setState(() {
        _errorText = null;
        onSelected(picked);
      });
    }
  }

  Future<void> _pickDocImage(String docKey) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_camera_rounded),
                  title: const Text('Sacar foto con la cámara'),
                  onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_rounded),
                  title: const Text('Elegir desde la galería'),
                  onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (source == null) return;

    final bytes = await DriverImageHelper.pickAndCompress(source);
    if (bytes == null || !mounted) return;

    setState(() {
      _errorText = null;
      switch (docKey) {
        case 'selfie':
          _selfieBytes = bytes;
        case 'license_front':
          _licenseFrontBytes = bytes;
        case 'license_back':
          _licenseBackBytes = bytes;
        case 'municipal_permit':
          _permitBytes = bytes;
        case 'car_photo':
          _carPhotoBytes = bytes;
      }
    });
  }

  bool _hasCarPhoto() {
    final d = widget.existingDetails;
    return _carPhotoBytes != null || (d?.carPhotoUrl?.isNotEmpty ?? false);
  }

  bool _hasAllStep3Docs() {
    final d = widget.existingDetails;
    final hasSelfie =
        _selfieBytes != null || (d?.selfieUrl?.isNotEmpty ?? false);
    final hasFront =
        _licenseFrontBytes != null || (d?.licenseFrontUrl?.isNotEmpty ?? false);
    final hasBack =
        _licenseBackBytes != null || (d?.licenseBackUrl?.isNotEmpty ?? false);
    final hasPermit =
        _permitBytes != null || (d?.municipalPermitUrl?.isNotEmpty ?? false);
    return hasSelfie && hasFront && hasBack && hasPermit;
  }

  Future<void> _submitAll(List<Locality> localities) async {
    if (!_hasCarPhoto()) {
      setState(() {
        _step = 1;
        _errorText = 'Subí la foto frontal o lateral del auto.';
      });
      return;
    }
    if (!_hasAllStep3Docs()) {
      setState(() {
        _errorText =
            'Subí las 4 fotos documentales obligatorias para enviar tu legajo.';
      });
      return;
    }
    if (_permitExpiryDate == null) {
      setState(() {
        _errorText = 'Elegí la fecha de vencimiento de tu habilitación.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final repo = ref.read(taxiyaRepositoryProvider);
    final cache = ref.read(hiveCacheProvider);
    final uid = widget.profile.id;
    final existing = widget.existingDetails;

    try {
      final selfiePath = _selfieBytes != null
          ? await repo.uploadPrivateImage(
              userId: uid,
              docKey: 'selfie',
              jpegBytes: _selfieBytes!,
            )
          : existing!.selfieUrl!;

      final licenseFrontPath = _licenseFrontBytes != null
          ? await repo.uploadPrivateImage(
              userId: uid,
              docKey: 'license_front',
              jpegBytes: _licenseFrontBytes!,
            )
          : existing!.licenseFrontUrl!;

      final licenseBackPath = _licenseBackBytes != null
          ? await repo.uploadPrivateImage(
              userId: uid,
              docKey: 'license_back',
              jpegBytes: _licenseBackBytes!,
            )
          : existing!.licenseBackUrl!;

      final permitPath = _permitBytes != null
          ? await repo.uploadPrivateImage(
              userId: uid,
              docKey: 'municipal_permit',
              jpegBytes: _permitBytes!,
            )
          : existing!.municipalPermitUrl!;

      final carPhotoUrl = _carPhotoBytes != null
          ? await repo.uploadPublicImage(
              userId: uid,
              folder: 'cars',
              jpegBytes: _carPhotoBytes!,
            )
          : existing!.carPhotoUrl!;

      final resolvedBrand = _selectedBrand == ArgentinaVehicles.customOption
          ? _customBrandCtrl.text.trim()
          : _selectedBrand;
      final resolvedModel = _selectedModel == ArgentinaVehicles.customOption
          ? _customModelCtrl.text.trim()
          : _selectedModel;
      final resolvedColor = _selectedColor == 'Otro'
          ? _customColorCtrl.text.trim()
          : _selectedColor;

      final isBelen = _isBelen(localities);
      final companyId = isBelen ? _selectedCompanyId : null;

      await cache.setDriverMobileUnit(_mobileUnitCtrl.text);

      await repo.updateProfileFields(uid, <String, dynamic>{
        'locality_id': ?_localityId,
        if (existing == null)
          'account_status': TaxiyaAccountStatus.pending.name,
      });

      final expiryIso = _permitExpiryDate!.toIso8601String().split('T').first;
      String? fmtOpt(DateTime? d) => d?.toIso8601String().split('T').first;

      final cleanDni = _dniCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
      final cleanMobileNum = _mobileUnitCtrl.text.trim();

      await repo.upsertDriverDetails(<String, dynamic>{
        'user_id': uid,
        'company_id': companyId,
        'dni': cleanDni,
        'municipal_mobile_num': cleanMobileNum.isEmpty ? null : cleanMobileNum,
        'car_brand': resolvedBrand,
        'car_model': resolvedModel,
        'car_color': resolvedColor,
        'car_type': _selectedType,
        'car_photo_url': carPhotoUrl,
        'plate_number': _plateCtrl.text.trim().toUpperCase(),
        'selfie_url': selfiePath,
        'license_front_url': licenseFrontPath,
        'license_back_url': licenseBackPath,
        'municipal_permit_url': permitPath,
        'permit_expiry_date': expiryIso,
        if (_licenseExpiryDate != null)
          'license_expiry_date': fmtOpt(_licenseExpiryDate),
        if (_insuranceExpiryDate != null)
          'insurance_expiry_date': fmtOpt(_insuranceExpiryDate),
        if (_rtvExpiryDate != null) 'rtv_expiry_date': fmtOpt(_rtvExpiryDate),
      });

      if (mounted) {
        widget.onCompleted?.call();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText =
              'No pudimos subir tu legajo. Revisá la conexión e intentá de nuevo.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  void _nextStep(List<Locality> localities) {
    setState(() => _errorText = null);
    if (_step == 0) {
      if (!_step1FormKey.currentState!.validate()) return;
      if (_localityId == null && localities.isNotEmpty) {
        _localityId = localities.first.id;
      }
      setState(() => _step = 1);
      return;
    }

    if (_step == 1) {
      if (!_step2FormKey.currentState!.validate()) return;
      if (!_hasCarPhoto()) {
        setState(() {
          _errorText = 'Subí la foto frontal o lateral del auto para seguir.';
        });
        return;
      }
      setState(() => _step = 2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final localities =
        ref.watch(localitiesProvider).value ?? const <Locality>[];
    final companies =
        ref.watch(taxiCompaniesProvider).value ?? const <TaxiCompany>[];
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final isBelen = _isBelen(localities);
    final belenCompanies = companies
        .where((TaxiCompany c) => c.localityId == _localityId)
        .toList();

    final stepSubtitle = switch (_step) {
      0 => 'Paso 1 de 3 · Tus datos y modalidad',
      1 => 'Paso 2 de 3 · Tu vehículo',
      _ => 'Paso 3 de 3 · Documentación habilitante',
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Legajo de conductor'),
        actions: [
          if (widget.onCompleted == null)
            TextButton(
              onPressed: _submitting
                  ? null
                  : () async {
                      await ref
                          .read(corePlatformServiceProvider)
                          .signOutCleanly(cache: ref.read(hiveCacheProvider));
                      ref.read(coreGateStateProvider.notifier).reset();
                    },
              child: const Text('Salir'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              color: scheme.surface,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: List<Widget>.generate(3, (int i) {
                      final active = i == _step;
                      final done = i < _step;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: i < 2 ? 8 : 0),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 240),
                            height: 8,
                            decoration: BoxDecoration(
                              color: done
                                  ? colors.success
                                  : active
                                  ? scheme.primary
                                  : colors.border,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          stepSubtitle,
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${((_step + 1) * 100 / 3).round()}%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: KeyedSubtree(
                        key: ValueKey<int>(_step),
                        child: switch (_step) {
                          0 => _buildStep1PersonalAndModality(
                            localities,
                            belenCompanies,
                            isBelen,
                          ),
                          1 => _buildStep2Vehicle(),
                          _ => _buildStep3Documents(),
                        },
                      ),
                    ),
                    if (_errorText != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.error.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              color: colors.error,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _errorText!,
                                style: TextStyle(
                                  color: colors.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ).animate().fadeIn(duration: 200.ms),
                    ],
                  ],
                ),
              ),
            ),
            Material(
              color: scheme.surface,
              elevation: 6,
              shadowColor: Colors.black.withValues(alpha: 0.14),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Row(
                  children: [
                    if (_step > 0) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _submitting
                              ? null
                              : () => setState(() {
                                  _errorText = null;
                                  _step -= 1;
                                }),
                          child: const Text('Anterior'),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      flex: 2,
                      child: _step < 2
                          ? FilledButton(
                              onPressed: _submitting
                                  ? null
                                  : () => _nextStep(localities),
                              child: const Text('Siguiente'),
                            )
                          : TaxiyaTaxiActionButton(
                              label: widget.existingDetails != null
                                  ? 'Guardar cambios'
                                  : 'Enviar legajo',
                              loadingLabel: 'Subiendo legajo...',
                              loading: _submitting,
                              icon: Icons.verified_user_outlined,
                              onPressed: () => _submitAll(localities),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1PersonalAndModality(
    List<Locality> localities,
    List<TaxiCompany> belenCompanies,
    bool isBelen,
  ) {
    final colors = context.taxiyaColors;
    return Form(
      key: _step1FormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Identidad y ciudad',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _dniCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: const InputDecoration(
                      labelText: 'DNI del titular',
                      hintText: 'Ej: 30123456',
                      helperText: 'Ingresalo sin puntos ni espacios.',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                    validator: (String? v) {
                      final digits = (v ?? '').replaceAll(
                        RegExp(r'[^0-9]'),
                        '',
                      );
                      if (digits.length < 7 || digits.length > 9) {
                        return 'Ingresá un DNI válido (7 a 9 dígitos sin puntos).';
                      }
                      return null;
                    },
                  ),
                  if (localities.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    TaxiyaSelectorField<String>(
                      label: 'Localidad',
                      sheetTitle: 'Elegí tu localidad',
                      prefixIcon: Icons.location_city_rounded,
                      value: _localityId ?? localities.first.id,
                      options: localities
                          .map(
                            (Locality l) => TaxiyaSelectorOption<String>(
                              value: l.id,
                              label: l.name,
                              subtitle: l.province,
                            ),
                          )
                          .toList(),
                      onChanged: (String? val) {
                        setState(() {
                          _localityId = val;
                          if (!_isBelen(localities)) {
                            _selectedCompanyId = null;
                          }
                        });
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Modalidad de trabajo',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (!isBelen)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.person_pin_rounded, color: colors.success),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'En Andalgalá trabajás bajo modalidad Independiente, conectado directo con los pasajeros de tu localidad.',
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            RadioGroup<String?>(
              groupValue: _selectedCompanyId,
              onChanged: (String? val) {
                setState(() => _selectedCompanyId = val);
              },
              child: Column(
                children: [
                  ...belenCompanies.map(
                    (TaxiCompany company) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: RadioListTile<String?>(
                          value: company.id,
                          title: Text(
                            company.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: const Text('Empresa privada registrada'),
                          secondary: CircleAvatar(
                            backgroundColor: _parseHexColor(company.badgeColor),
                            radius: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Card(
                    child: RadioListTile<String?>(
                      value: null,
                      title: Text(
                        'Taxista independiente',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('Trabajás con habilitación propia sin base'),
                      secondary: Icon(Icons.local_taxi_rounded),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStep2Vehicle() {
    final brands = <String>[
      ...ArgentinaVehicles.modelsByBrand.keys,
      ArgentinaVehicles.customOption,
    ];
    final models = _selectedBrand == ArgentinaVehicles.customOption
        ? <String>[ArgentinaVehicles.customOption]
        : <String>[
            ...?ArgentinaVehicles.modelsByBrand[_selectedBrand],
            ArgentinaVehicles.customOption,
          ];

    return Form(
      key: _step2FormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Datos del auto',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TaxiyaSelectorField<String>(
                    label: 'Marca del vehículo',
                    sheetTitle: 'Elegí la marca del vehículo',
                    prefixIcon: Icons.directions_car_rounded,
                    value: _selectedBrand,
                    options: brands
                        .map(
                          (String b) =>
                              TaxiyaSelectorOption<String>(value: b, label: b),
                        )
                        .toList(),
                    onChanged: (String? val) {
                      if (val == null) return;
                      setState(() {
                        _selectedBrand = val;
                        if (val == ArgentinaVehicles.customOption) {
                          _selectedModel = ArgentinaVehicles.customOption;
                        } else {
                          _selectedModel =
                              ArgentinaVehicles.modelsByBrand[val]!.first;
                        }
                      });
                    },
                  ),
                  if (_selectedBrand == ArgentinaVehicles.customOption) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _customBrandCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Ingresá la marca manualmente',
                        hintText: 'Ej: Nissan',
                      ),
                      validator: (String? v) =>
                          (v == null || v.trim().isEmpty)
                          ? 'Indicá la marca.'
                          : null,
                    ),
                  ],
                  const SizedBox(height: 12),
                  TaxiyaSelectorField<String>(
                    label: 'Modelo',
                    sheetTitle: 'Elegí el modelo',
                    prefixIcon: Icons.local_taxi_rounded,
                    value: models.contains(_selectedModel)
                        ? _selectedModel
                        : models.first,
                    options: models
                        .map(
                          (String m) =>
                              TaxiyaSelectorOption<String>(value: m, label: m),
                        )
                        .toList(),
                    onChanged: (String? val) {
                      if (val != null) setState(() => _selectedModel = val);
                    },
                  ),
                  if (_selectedModel == ArgentinaVehicles.customOption ||
                      _selectedBrand == ArgentinaVehicles.customOption) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _customModelCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Ingresá el modelo manualmente',
                        hintText: 'Ej: Versa',
                      ),
                      validator: (String? v) =>
                          (v == null || v.trim().isEmpty)
                          ? 'Indicá el modelo.'
                          : null,
                    ),
                  ],
                  const SizedBox(height: 12),
                  TaxiyaSelectorField<String>(
                    label: 'Color',
                    sheetTitle: 'Elegí el color del auto',
                    prefixIcon: Icons.palette_outlined,
                    value: _selectedColor,
                    options: ArgentinaVehicles.commonColors
                        .map(
                          (String c) =>
                              TaxiyaSelectorOption<String>(value: c, label: c),
                        )
                        .toList(),
                    onChanged: (String? val) {
                      if (val != null) setState(() => _selectedColor = val);
                    },
                  ),
                  if (_selectedColor == 'Otro') ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _customColorCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Especificá el color',
                      ),
                      validator: (String? v) =>
                          (v == null || v.trim().isEmpty)
                          ? 'Indicá el color.'
                          : null,
                    ),
                  ],
                  const SizedBox(height: 12),
                  TaxiyaSelectorField<String>(
                    label: 'Tipo de vehículo',
                    sheetTitle: 'Elegí el tipo de vehículo',
                    prefixIcon: Icons.commute_rounded,
                    value: _selectedType,
                    options: ArgentinaVehicles.vehicleTypes
                        .map(
                          (String t) =>
                              TaxiyaSelectorOption<String>(value: t, label: t),
                        )
                        .toList(),
                    onChanged: (String? val) {
                      if (val != null) setState(() => _selectedType = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _plateCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Patente',
                      hintText: 'Ej: AF 482 KL',
                      prefixIcon: Icon(Icons.pin_outlined),
                    ),
                    validator: (String? v) {
                      if (v == null || v.trim().length < 6) {
                        return 'Ingresá una patente válida.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _mobileUnitCtrl,
                    keyboardType: TextInputType.text,
                    decoration: const InputDecoration(
                      labelText: 'Número de móvil (opcional)',
                      hintText: 'Ej: Móvil 14',
                      prefixIcon: Icon(Icons.confirmation_number_outlined),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _DocCaptureCard(
            title: 'Foto frontal o lateral del auto',
            subtitle: 'Se muestra en la ficha para que el pasajero te reconozca',
            bytes: _carPhotoBytes,
            alreadyUploaded:
                widget.existingDetails?.carPhotoUrl?.isNotEmpty ?? false,
            onTap: () => _pickDocImage('car_photo'),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Documents() {
    final d = widget.existingDetails;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (d != null) ...[
          DriverDocumentExpiryBanner(details: d),
          const SizedBox(height: 12),
        ],
        _DocCaptureCard(
          title: 'Selfie del conductor',
          subtitle: 'Foto de frente con buena luz (archivo privado)',
          bytes: _selfieBytes,
          alreadyUploaded: d?.selfieUrl?.isNotEmpty ?? false,
          onTap: () => _pickDocImage('selfie'),
        ),
        const SizedBox(height: 10),
        _DocCaptureCard(
          title: 'Carnet de conducir — Frente',
          subtitle: 'Foto legible de tus datos personales',
          bytes: _licenseFrontBytes,
          alreadyUploaded: d?.licenseFrontUrl?.isNotEmpty ?? false,
          onTap: () => _pickDocImage('license_front'),
        ),
        const SizedBox(height: 10),
        _DocCaptureCard(
          title: 'Carnet de conducir — Dorso',
          subtitle: 'Foto de categorías y vencimiento',
          bytes: _licenseBackBytes,
          alreadyUploaded: d?.licenseBackUrl?.isNotEmpty ?? false,
          onTap: () => _pickDocImage('license_back'),
        ),
        const SizedBox(height: 10),
        _DocCaptureCard(
          title: 'Habilitación municipal vigente',
          subtitle: 'Comprobante otorgado por el municipio',
          bytes: _permitBytes,
          alreadyUploaded: d?.municipalPermitUrl?.isNotEmpty ?? false,
          onTap: () => _pickDocImage('municipal_permit'),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Fechas de vencimiento',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Te avisamos antes de que venzan para que sigas habilitado.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.taxiyaColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _pickDocExpiry(
                    helpText: 'Vencimiento de habilitación municipal',
                    current: _permitExpiryDate,
                    onSelected: (DateTime d) => _permitExpiryDate = d,
                  ),
                  icon: const Icon(Icons.event_available_rounded),
                  label: Text(
                    _permitExpiryDate == null
                        ? 'Vencimiento de habilitación municipal (obligatorio)'
                        : 'Habilitación: ${TaxiyaDateUtils.formatDateAr(_permitExpiryDate)}',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _pickDocExpiry(
                    helpText: 'Vencimiento del carnet de conducir',
                    current: _licenseExpiryDate,
                    onSelected: (DateTime d) => _licenseExpiryDate = d,
                  ),
                  icon: const Icon(Icons.badge_outlined),
                  label: Text(
                    _licenseExpiryDate == null
                        ? 'Vencimiento de carnet de conducir (opcional)'
                        : 'Carnet: ${TaxiyaDateUtils.formatDateAr(_licenseExpiryDate)}',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _pickDocExpiry(
                    helpText: 'Vencimiento del seguro del vehículo',
                    current: _insuranceExpiryDate,
                    onSelected: (DateTime d) => _insuranceExpiryDate = d,
                  ),
                  icon: const Icon(Icons.shield_outlined),
                  label: Text(
                    _insuranceExpiryDate == null
                        ? 'Vencimiento del seguro del vehículo (opcional)'
                        : 'Seguro: ${TaxiyaDateUtils.formatDateAr(_insuranceExpiryDate)}',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _pickDocExpiry(
                    helpText: 'Vencimiento de revisión técnica (RTV)',
                    current: _rtvExpiryDate,
                    onSelected: (DateTime d) => _rtvExpiryDate = d,
                  ),
                  icon: const Icon(Icons.car_repair_outlined),
                  label: Text(
                    _rtvExpiryDate == null
                        ? 'Vencimiento de revisión técnica RTV (opcional)'
                        : 'RTV: ${TaxiyaDateUtils.formatDateAr(_rtvExpiryDate)}',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Color _parseHexColor(String hex) {
    final clean = hex.replaceFirst('#', '');
    final value = int.tryParse(clean, radix: 16);
    if (value == null) return const Color(0xFF0284C7);
    return Color(clean.length <= 6 ? (0xFF000000 | value) : value);
  }
}

class _DocCaptureCard extends StatelessWidget {
  const _DocCaptureCard({
    required this.title,
    required this.subtitle,
    required this.bytes,
    required this.alreadyUploaded,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Uint8List? bytes;
  final bool alreadyUploaded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final ready = bytes != null || alreadyUploaded;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: ready
                      ? colors.success.withValues(alpha: 0.14)
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                clipBehavior: Clip.antiAlias,
                child: bytes != null
                    ? Image.memory(bytes!, fit: BoxFit.cover)
                    : Icon(
                        ready
                            ? Icons.check_circle_rounded
                            : Icons.add_a_photo_rounded,
                        color: ready ? colors.success : colors.textSecondary,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      bytes != null
                          ? 'Foto comprimida lista'
                          : alreadyUploaded
                          ? 'Cargada (tocá para cambiar)'
                          : 'Tocá para sacar o subir foto',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: ready
                            ? colors.success
                            : Theme.of(context).colorScheme.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
