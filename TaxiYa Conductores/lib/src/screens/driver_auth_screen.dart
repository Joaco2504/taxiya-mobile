import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Pantalla de ingreso y registro para choferes de TaxiYa.
class DriverAuthScreen extends ConsumerStatefulWidget {
  const DriverAuthScreen({super.key});

  @override
  ConsumerState<DriverAuthScreen> createState() => _DriverAuthScreenState();
}

class _DriverAuthScreenState extends ConsumerState<DriverAuthScreen> {
  final _loginFormKey = GlobalKey<FormState>();
  final _registerFormKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _isRegister = false;
  bool _obscurePassword = true;
  bool _loading = false;
  String? _selectedLocalityId;
  String? _feedbackMessage;
  bool _isErrorFeedback = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _toggleMode(bool toRegister) {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isRegister = toRegister;
      _feedbackMessage = null;
      _isErrorFeedback = false;
    });
  }

  Future<void> _submit(List<Locality> localities) async {
    final activeKey = _isRegister ? _registerFormKey : _loginFormKey;
    if (!(activeKey.currentState?.validate() ?? false)) return;
    if (_isRegister && _selectedLocalityId == null && localities.isNotEmpty) {
      setState(() {
        _isErrorFeedback = true;
        _feedbackMessage = 'Elegí en qué localidad vas a trabajar.';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _feedbackMessage = null;
    });

    final client = ref.read(supabaseClientProvider);
    final repo = ref.read(taxiyaRepositoryProvider);
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    try {
      if (_isRegister) {
        final localityId = _selectedLocalityId ?? localities.firstOrNull?.id;
        final res = await TaxiyaTaxiActionButton.runWithMinLaunchAnimation(
          () => client.auth.signUp(
            email: email,
            password: password,
            data: <String, dynamic>{
              'role': 'driver',
              'full_name': _nameCtrl.text.trim(),
              'phone': _phoneCtrl.text.trim(),
              'locality_id': ?localityId,
            },
          ),
        );

        var session = res.session;
        var user = res.user;

        // Si el registro no devolvió sesión inmediata, iniciamos sesión directo
        // sin mandar al usuario de vuelta a la pantalla de ingreso.
        if (session == null && user != null) {
          try {
            final loginRes = await client.auth.signInWithPassword(
              email: email,
              password: password,
            );
            session = loginRes.session ?? session;
            user = loginRes.user ?? user;
          } on AuthException catch (loginErr) {
            if (mounted) {
              setState(() {
                _isErrorFeedback = false;
                _feedbackMessage = _mapPostSignUpNotice(loginErr.message);
              });
            }
            return;
          }
        }

        if (session != null && user != null) {
          await repo.upsertProfile(
            userId: user.id,
            role: TaxiyaRole.driver,
            fullName: _nameCtrl.text.trim(),
            phone: _phoneCtrl.text.trim(),
            email: email,
            localityId: localityId,
            avatarUrl: TaxiyaAvatars.driverCatalog.first.storageUri,
            accountStatus: TaxiyaAccountStatus.pending,
          );
          ref.invalidate(currentProfileProvider);
        }
      } else {
        final res = await TaxiyaTaxiActionButton.runWithMinLaunchAnimation(
          () => client.auth.signInWithPassword(
            email: email,
            password: password,
          ),
        );
        final user = res.user;
        if (user != null) {
          final existing = await repo.fetchProfile(user.id);
          if (existing == null) {
            final localityId =
                _selectedLocalityId ??
                (localities.isNotEmpty ? localities.first.id : null);
            await repo.upsertProfile(
              userId: user.id,
              role: TaxiyaRole.driver,
              fullName:
                  (user.userMetadata?['full_name'] as String?) ?? 'Chofer',
              phone: user.userMetadata?['phone'] as String?,
              email: user.email ?? email,
              localityId:
                  (user.userMetadata?['locality_id'] as String?) ?? localityId,
              avatarUrl: TaxiyaAvatars.driverCatalog.first.storageUri,
              accountStatus: TaxiyaAccountStatus.pending,
            );
          } else if (existing.role != TaxiyaRole.driver) {
            await ref
                .read(corePlatformServiceProvider)
                .signOutCleanly(cache: ref.read(hiveCacheProvider));
            ref.read(coreGateStateProvider.notifier).reset();
            if (mounted) {
              setState(() {
                _isErrorFeedback = true;
                _feedbackMessage =
                    'Esta cuenta no corresponde al perfil de conductor.';
              });
            }
          }
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _isErrorFeedback = true;
          _feedbackMessage = _mapAuthError(e.message);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isErrorFeedback = true;
          _feedbackMessage =
              'No pudimos conectarnos. Revisá tu señal e intentá de nuevo.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String _mapPostSignUpNotice(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('email not confirmed')) {
      return 'Tu cuenta fue creada. Confirmá tu correo desde el mensaje que te enviamos y volvé a tocar Crear cuenta o Ingresar.';
    }
    return 'Cuenta creada. Revisá tu correo si te pide verificación e intentá de nuevo.';
  }

  String _mapAuthError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('invalid login credentials')) {
      return 'Correo o contraseña incorrectos. Revisalos e intentá de nuevo.';
    }
    if (lower.contains('already registered') ||
        lower.contains('user already exists')) {
      return 'Ya existe una cuenta registrada con ese correo.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Todavía falta confirmar tu correo electrónico.';
    }
    return 'No pudimos completar el ingreso. Intentá en unos segundos.';
  }

  @override
  Widget build(BuildContext context) {
    final localitiesAsync = ref.watch(localitiesProvider);
    final localities = localitiesAsync.value ?? const <Locality>[];
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_selectedLocalityId == null && localities.isNotEmpty) {
      _selectedLocalityId = localities.first.id;
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DriverAuthHeader(
                    isRegister: _isRegister,
                    onBackToLogin: () => _toggleMode(false),
                  ).animate().fadeIn(duration: 280.ms).slideY(begin: -0.06),
                  const SizedBox(height: 22),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: Card(
                      key: ValueKey<bool>(_isRegister),
                      elevation: isDark ? 2 : 3.5,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                        child: Form(
                          key: _isRegister ? _registerFormKey : _loginFormKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                _isRegister
                                    ? 'Completá tus datos iniciales'
                                    : 'Ingresá a tu cuenta',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _isRegister
                                    ? 'Después cargás tu vehículo y habilitación en 3 pasos.'
                                    : 'Usá el correo y la contraseña con los que te registraste.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 18),
                              if (_isRegister) ...[
                                TextFormField(
                                  controller: _nameCtrl,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: const InputDecoration(
                                    labelText: 'Nombre y apellido',
                                    hintText: 'Ej: Carlos Mendoza',
                                    prefixIcon: Icon(
                                      Icons.person_outline_rounded,
                                    ),
                                  ),
                                  validator: (String? v) {
                                    if (v == null || v.trim().length < 3) {
                                      return 'Ingresá tu nombre y apellido completo.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: const InputDecoration(
                                    labelText: 'Celular',
                                    hintText: '+54 9 3835 412345',
                                    helperText:
                                        'Ingresá con código de área, sin 0 ni 15.',
                                    prefixIcon: Icon(
                                      Icons.phone_android_rounded,
                                    ),
                                  ),
                                  validator: (String? v) {
                                    if (v == null || v.trim().length < 8) {
                                      return 'Ingresá un número de celular válido.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 14),
                                if (localities.isNotEmpty)
                                  TaxiyaSelectorField<String>(
                                    label: 'Localidad',
                                    sheetTitle: 'Elegí tu localidad',
                                    prefixIcon: Icons.location_city_rounded,
                                    value: _selectedLocalityId,
                                    options: localities
                                        .map(
                                          (Locality l) =>
                                              TaxiyaSelectorOption<String>(
                                                value: l.id,
                                                label: l.name,
                                                subtitle: l.province,
                                              ),
                                        )
                                        .toList(),
                                    onChanged: (String? val) {
                                      setState(
                                        () => _selectedLocalityId = val,
                                      );
                                    },
                                  )
                                else if (localitiesAsync.isLoading)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 8),
                                    child: TaxiyaSkeletonBox(
                                      height: 52,
                                      borderRadius: 12,
                                    ),
                                  ),
                                const SizedBox(height: 14),
                              ],
                              TextFormField(
                                controller: _emailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                autocorrect: false,
                                decoration: const InputDecoration(
                                  labelText: 'Correo electrónico',
                                  hintText: 'chofer@ejemplo.com',
                                  prefixIcon: Icon(Icons.mail_outline_rounded),
                                ),
                                validator: (String? v) {
                                  if (v == null || !v.contains('@')) {
                                    return 'Ingresá un correo electrónico válido.';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _passwordCtrl,
                                obscureText: _obscurePassword,
                                decoration: InputDecoration(
                                  labelText: 'Contraseña',
                                  prefixIcon: const Icon(
                                    Icons.lock_outline_rounded,
                                  ),
                                  suffixIcon: IconButton(
                                    onPressed: () {
                                      setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      );
                                    },
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                                validator: (String? v) {
                                  if (v == null || v.length < 6) {
                                    return 'La contraseña debe tener al menos 6 caracteres.';
                                  }
                                  return null;
                                },
                              ),
                              if (_feedbackMessage != null) ...[
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color:
                                        (_isErrorFeedback
                                                ? colors.error
                                                : colors.success)
                                            .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        _isErrorFeedback
                                            ? Icons.error_outline_rounded
                                            : Icons.info_outline_rounded,
                                        size: 20,
                                        color: _isErrorFeedback
                                            ? colors.error
                                            : colors.success,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          _feedbackMessage!,
                                          style: TextStyle(
                                            color: _isErrorFeedback
                                                ? colors.error
                                                : colors.success,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 22),
                              TaxiyaTaxiActionButton(
                                label: _isRegister ? 'Crear cuenta' : 'Ingresar',
                                loadingLabel: _isRegister
                                    ? 'Creando cuenta...'
                                    : 'Ingresando...',
                                loading: _loading,
                                icon: _isRegister
                                    ? Icons.person_add_alt_1_rounded
                                    : Icons.login_rounded,
                                onPressed: () => _submit(localities),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton(
                      onPressed: _loading
                          ? null
                          : () => _toggleMode(!_isRegister),
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.secondary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      child: Text(
                        _isRegister
                            ? '¿Ya tenés cuenta? Ingresá acá'
                            : '¿No tenés cuenta? Registrate acá',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DriverAuthHeader extends StatelessWidget {
  const _DriverAuthHeader({
    required this.isRegister,
    required this.onBackToLogin,
  });

  final bool isRegister;
  final VoidCallback onBackToLogin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;

    return Column(
      children: [
        if (isRegister)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onBackToLogin,
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('Volver al ingreso'),
            ),
          ),
        Container(
          width: 82,
          height: 82,
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(
            'assets/icon/TaxiYa_Conductores.png',
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              color: scheme.primary,
              alignment: Alignment.center,
              child: Icon(
                Icons.local_taxi_rounded,
                size: 40,
                color: scheme.onPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          isRegister ? 'Creá tu cuenta de conductor' : 'TaxiYa Conductores',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          isRegister
              ? 'Belén y Andalgalá · Alta rápida de conductor'
              : 'Conectate y recibí viajes en Belén y Andalgalá.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
      ],
    );
  }
}
