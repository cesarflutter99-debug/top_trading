// mi_perfil_screen.dart
//
// REDISEÑO (2026-11, estilo "glass"):
// - Fondo con degradado azul suave y manchas difuminadas (_FondoPerfil).
// - Título grande "Mi Perfil" + botón circular de tema (sol/luna).
// - Pestañas tipo píldora (Cuenta / Anuncios) en vez del TabBar clásico.
// - Tarjetas translúcidas de esquinas redondas (_decoracionGlass) y
//   botones primario/secundario unificados (_btnPrimario/_btnSecundario).
// - Barras de uso con el mismo lenguaje visual (_barraUso).
//
// NEGOCIO (2026-11): registrar un negocio es GRATIS (sin selector de
// evento). Si el admin lo rechaza, la tarjeta muestra el motivo y dos
// acciones: "Editar y reenviar" (abre el registro con los datos
// precargados) y "Descartar" (borra el registro, vuelve el CTA).
//
// Toda la lógica de datos (tienda, afiliado, ranuras, compras) es la
// de siempre: este archivo solo cambió de apariencia + flujo de negocio.

import 'dart:io';
import '../core/foto_archivo.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/app_colors.dart';
import '../core/auth_guard.dart';
import '../widgets/tour_anchor.dart';
import '../core/supabase_client.dart';
import '../services/anuncios_service.dart';
import '../services/negocio_state_service.dart';
import '../services/storage_service.dart';
import '../services/theme_provider.dart';
import '../services/tiendas_service.dart';
import '../services/tienda_state_service.dart';
import '../services/afiliado_state_service.dart';
import '../widgets/servicios_negocio_sheet.dart';
import '../widgets/gestionar_anuncios_standalone_sheet.dart';
import 'onboarding_negocio_screen.dart';
import 'standalone_anuncio_screen.dart';

class MiPerfilScreen extends StatefulWidget {
  const MiPerfilScreen({super.key});

  @override
  State<MiPerfilScreen> createState() => _MiPerfilScreenState();
}

class _MiPerfilScreenState extends State<MiPerfilScreen>
    with SingleTickerProviderStateMixin {
  final _tiendasService = TiendasService();
  final _storageService = StorageService();
  final _anunciosService = AnunciosService();
  final _picker = ImagePicker();
  late final TabController _tabController;

  User? _perfil;
  Map<String, dynamic>? get _miTienda => TiendaStateService.instance.miTienda;
  Map<String, dynamic>? get _miAfiliado =>
      AfiliadoStateService.instance.miAfiliado;

  Map<String, dynamic>? _planActual;
  String? _codigoPlanCacheado;
  bool _esAdmin = false;
  bool _cargando = true;
  bool _subiendoAvatar = false;

  // Anuncios independientes (standalone) -- datos reales de ranuras.
  Future<({int usados, int max, DateTime? vigenteHasta})>? _ranurasStandaloneFuture;
  Future<List<Map<String, dynamic>>>? _permisosStandaloneFuture;
  Future<List<Map<String, dynamic>>>? _pendientesStandaloneFuture;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (supabase.auth.currentUser == null) {
      _cargando = false;
    } else {
      _cargarTodo();
      TiendaStateService.instance.addListener(_sincronizarPlanDesdeTienda);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    TiendaStateService.instance.removeListener(_sincronizarPlanDesdeTienda);
    super.dispose();
  }

  void _cargarAnuncios() {
    _ranurasStandaloneFuture = _anunciosService.ranurasStandalone();
    _permisosStandaloneFuture = _anunciosService.misPermisosStandalone();
    _pendientesStandaloneFuture = _anunciosService.comprasPendientesStandalone();
  }

  Future<void> _sincronizarPlanDesdeTienda() async {
    final codigoPlan = TiendaStateService.instance.miTienda?['plan'] as String?;
    if (codigoPlan == _codigoPlanCacheado) return;
    _codigoPlanCacheado = codigoPlan;
    if (codigoPlan == null) {
      if (mounted) setState(() => _planActual = null);
      return;
    }
    try {
      final plan = await _tiendasService.obtenerPlanPorCodigo(codigoPlan);
      if (mounted) setState(() => _planActual = plan);
    } catch (_) {}
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    try {
      final perfil = supabase.auth.currentUser;
      await Future.wait([
        TiendaStateService.instance.refrescar(),
        AfiliadoStateService.instance.refrescar(),
        NegocioStateService.instance.refrescar(),
      ]);
      final admin = await _tiendasService.esAdmin();
      await _sincronizarPlanDesdeTienda();
      _cargarAnuncios();

      if (mounted) {
        setState(() {
          _perfil = perfil;
          _esAdmin = admin;
          _cargando = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _cargando = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<void> _recargarAnuncios() async {
    setState(_cargarAnuncios);
  }

  String _nombre() {
    final user = _perfil;
    if (user == null) return 'Usuario';
    return user.userMetadata?['full_name'] as String? ??
        user.userMetadata?['name'] as String? ??
        user.email ??
        'Usuario';
  }

  String _email() => _perfil?.email ?? '';

  String _fotoUrl() {
    final m = _perfil?.userMetadata;
    final custom = m?['avatar_url_custom'] as String?;
    if (custom != null && custom.isNotEmpty) return custom;
    return m?['avatar_url'] as String? ?? '';
  }

  String _trabajo() {
    if (_miTienda != null) {
      final nombreTienda = (_miTienda!['nombre'] as String?) ?? 'tu tienda';
      return 'Vendedor · $nombreTienda';
    }
    if (_miAfiliado != null) return 'Afiliado del programa Al Lado';
    if (_esAdmin) return 'Administrador de la plataforma';
    return 'Comprador en Al Lado';
  }

  Future<void> _cambiarFotoPerfil() async {
    final fuente = await elegirFuenteFoto(context);
    if (fuente == null) return;
    final XFile? archivo = await _picker.pickImage(
      source: fuente,
      maxWidth: 800,
      imageQuality: 85,
    );
    if (archivo == null) return;

    setState(() => _subiendoAvatar = true);
    try {
      final uid = supabase.auth.currentUser!.id;
      final url = await _storageService.subirFotoPerfil(
        archivo: archivoDesdeXFile(archivo),
        uid: uid,
      );
      final res = await supabase.auth.updateUser(
        UserAttributes(data: {'avatar_url_custom': url}),
      );
      if (mounted) setState(() => _perfil = res.user);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo subir la foto: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _subiendoAvatar = false);
    }
  }

  // -----------------------------------------------------------------
  // COLORES ADAPTATIVOS -- únicos usados en todo el árbol de widgets.
  // -----------------------------------------------------------------
  bool get _esOscuro => Theme.of(context).brightness == Brightness.dark;
  Color get _colorTexto => _esOscuro ? const Color(0xFFF5F5F4) : AppColors.ink;
  Color get _colorTextoSecundario =>
      _esOscuro ? const Color(0xFFA8A29E) : Colors.black54;
  Color get _colorFondo => Theme.of(context).scaffoldBackgroundColor;

  Color _colorFraccion(double fracLibre) {
    const verde = Color(0xFF2ECC71);
    const amarillo = Color(0xFFFFC107);
    const rojo = Color(0xFFE53935);
    if (fracLibre <= 0) return rojo;
    if (fracLibre >= 0.5) {
      final t = ((fracLibre - 0.5) / 0.5).clamp(0.0, 1.0);
      return Color.lerp(amarillo, verde, t)!;
    }
    final t = (fracLibre / 0.5).clamp(0.0, 1.0);
    return Color.lerp(rojo, amarillo, t)!;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: TiendaStateService.instance,
      builder: (context, _) => AnimatedBuilder(
        animation: AfiliadoStateService.instance,
        builder: (context, __) => _buildScaffold(context),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();

    if (supabase.auth.currentUser == null) {
      return Scaffold(
        backgroundColor: _colorFondo,
        appBar: AppBar(
          title: const Text('Mi Perfil'),
          backgroundColor: _colorFondo,
          foregroundColor: _colorTexto,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.person_outline_rounded,
                    size: 52, color: _colorTextoSecundario),
                const SizedBox(height: 14),
                Text('Inicia sesión para ver tu perfil',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                        color: _colorTexto)),
                const SizedBox(height: 6),
                Text(
                  'Accedé con Google para ver tu tienda, tus afiliados '
                  'y gestionar tu cuenta.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5, color: _colorTextoSecundario),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () => mostrarModalInicioSesion(context),
                  child: const Text('Iniciar sesión'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: _colorFondo,
      body: Stack(
        children: [
          Positioned.fill(child: _FondoPerfil(oscuro: _esOscuro)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildTitulo(themeProvider),
                if (!_cargando) _buildPillTabs(),
                Expanded(
                  child: _cargando
                      ? const Center(child: CircularProgressIndicator())
                      : Column(
                          children: [
                            _buildHeaderCompacto(),
                            Expanded(
                              child: TabBarView(
                                controller: _tabController,
                                children: [
                                  _buildTabCuenta(),
                                  _buildTabAnuncios(),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // ESTILO GLASS -- helpers compartidos por todas las tarjetas/botones.
  // -----------------------------------------------------------------
  static const double _kRadio = 24;

  BoxDecoration _decoracionGlass({double radio = _kRadio}) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: _esOscuro
            ? [
                Colors.white.withOpacity(0.09),
                Colors.white.withOpacity(0.04),
              ]
            : [
                Colors.white.withOpacity(0.92),
                Colors.white.withOpacity(0.62),
              ],
      ),
      borderRadius: BorderRadius.circular(radio),
      border: Border.all(
        color: Colors.white.withOpacity(_esOscuro ? 0.12 : 0.85),
        width: 1.2,
      ),
      boxShadow: [
        BoxShadow(
          color: _esOscuro
              ? Colors.black.withOpacity(0.28)
              : AppColors.primary.withOpacity(0.10),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
    );
  }

  /// Botón principal: relleno con degradado y sombra suave.
  Widget _btnPrimario({
    required String texto,
    required IconData icono,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    final c = color ?? AppColors.primary;
    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c.withOpacity(0.85), c],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: c.withOpacity(0.30),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icono, size: 18, color: Colors.white),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: Colors.white),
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

  /// Botón secundario: contorno de color sobre fondo translúcido.
  Widget _btnSecundario({
    required String texto,
    required IconData icono,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    final c = color ?? AppColors.primary;
    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: c.withOpacity(_esOscuro ? 0.10 : 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.withOpacity(0.55), width: 1.3),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icono, size: 18, color: c),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: c),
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

  // -----------------------------------------------------------------
  // TÍTULO + PESTAÑAS EN PÍLDORA
  // -----------------------------------------------------------------
  Widget _buildTitulo(ThemeProvider themeProvider) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Mi Perfil',
              style: GoogleFonts.plusJakartaSans(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: _colorTexto),
            ),
          ),
          Tooltip(
            message: themeProvider.isDarkMode ? 'Modo claro' : 'Modo oscuro',
            child: Material(
              color: Colors.transparent,
              child: Ink(
                width: 46,
                height: 46,
                decoration: _decoracionGlass(radio: 23),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => themeProvider.toggleTheme(),
                  child: Icon(
                    themeProvider.isDarkMode
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 22,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPillTabs() {
    const items = [
      (Icons.person_rounded, 'Cuenta'),
      (Icons.campaign_rounded, 'Anuncios'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: _decoracionGlass(radio: 22),
        child: AnimatedBuilder(
          animation: _tabController.animation!,
          builder: (context, _) {
            final sel = _tabController.animation!.value.round();
            return Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _tabController.animateTo(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        decoration: BoxDecoration(
                          color: i == sel
                              ? AppColors.primary
                                  .withOpacity(_esOscuro ? 0.28 : 0.16)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(18),
                          border: i == sel
                              ? Border.all(
                                  color: AppColors.primary.withOpacity(0.35))
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(items[i].$1,
                                size: 18,
                                color: i == sel
                                    ? AppColors.primary
                                    : _colorTextoSecundario),
                            const SizedBox(width: 7),
                            Text(
                              items[i].$2,
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: i == sel
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                fontSize: 14,
                                color: i == sel
                                    ? AppColors.primary
                                    : _colorTextoSecundario,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // HEADER DE PERFIL -- tarjeta glass con avatar grande, nombre y rol.
  // -----------------------------------------------------------------
  Widget _buildHeaderCompacto() {
    final foto = _fotoUrl();
    final nombre = _nombre().trim();
    final inicial = nombre.isNotEmpty ? nombre[0].toUpperCase() : 'U';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: _decoracionGlass(),
        child: Row(
          children: [
            GestureDetector(
              onTap: _subiendoAvatar ? null : _cambiarFotoPerfil,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  TourAnchor(
                    id: TourAnclas.perfilAvatar,
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: AppColors.primary.withOpacity(0.55),
                            width: 2),
                      ),
                      child: CircleAvatar(
                        radius: 30,
                        backgroundColor: AppColors.primary,
                        backgroundImage:
                            foto.isNotEmpty ? NetworkImage(foto) : null,
                        child: foto.isEmpty
                            ? Text(
                                inicial,
                                style: GoogleFonts.plusJakartaSans(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white),
                              )
                            : null,
                      ),
                    ),
                  ),
                  if (_subiendoAvatar)
                    const SizedBox(
                      width: 30,
                      height: 30,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  else
                    Positioned(
                      bottom: -2,
                      right: -2,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: _esOscuro
                                  ? AppColors.surfaceDark
                                  : Colors.white,
                              width: 2),
                        ),
                        child: const Icon(Icons.camera_alt,
                            size: 12, color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _nombre(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: _colorTexto),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _trabajo(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                if (_miTienda != null)
                  _miniChip(Icons.storefront_rounded, AppColors.primary),
                if (_miAfiliado != null)
                  _miniChip(Icons.handshake_outlined, AppColors.warm),
                if (_esAdmin)
                  _miniChip(Icons.admin_panel_settings, Colors.deepPurple),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniChip(IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: color.withOpacity(_esOscuro ? 0.22 : 0.12),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }

  Widget _buildSectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(_esOscuro ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 15, color: AppColors.primary),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(title,
                style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _colorTexto)),
          ),
        ],
      ),
    );
  }

  // ===================================================================
  // TAB 1: CUENTA -- tienda / afiliado / negocio / cuenta vacía
  // ===================================================================
  Widget _buildTabCuenta() {
    return RefreshIndicator(
      onRefresh: _cargarTodo,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          14,
          12,
          14,
          MediaQuery.of(context).padding.bottom + 96,
        ),
        children: [
          if (_miTienda != null) ...[
            _buildSectionTitle('Mi Tienda', Icons.storefront_rounded),
            const SizedBox(height: 8),
            _buildTiendaSection(),
            const SizedBox(height: 16),
          ],
          if (_miAfiliado != null) ...[
            _buildSectionTitle(
                'Mi Programa de Afiliados', Icons.handshake_rounded),
            const SizedBox(height: 8),
            _buildAfiliadoCard(),
            const SizedBox(height: 16),
          ],
          if (_miTienda == null && _miAfiliado == null) ...[
            _buildSectionTitle('Tu Cuenta', Icons.person_rounded),
            const SizedBox(height: 8),
            _buildCuentaVaciaCard(),
            const SizedBox(height: 16),
          ],
          _buildSectionTitle('Mi negocio', Icons.campaign_rounded),
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: NegocioStateService.instance,
            builder: (_, __) => _buildNegocioSeccionContenido(),
          ),
        ],
      ),
    );
  }

  Widget _buildTiendaSection() {
    final t = _miTienda!;
    final esVip = (t['plan'] as String? ?? '').toLowerCase() == 'premium';
    final estado = t['estado'] as String? ?? 'pending';
    final activa = estado == 'active';

    return Container(
      decoration: _decoracionGlass(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(esVip ? 2 : 0),
                decoration: esVip
                    ? BoxDecoration(
                        shape: BoxShape.circle,
                        border: const Border.fromBorderSide(
                            BorderSide(color: Color(0xFFD4AF37), width: 1.5)),
                      )
                    : null,
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.primary.withOpacity(0.1),
                  backgroundImage: (t['logo_url'] as String?) != null &&
                          (t['logo_url'] as String).isNotEmpty
                      ? NetworkImage(t['logo_url'] as String)
                      : null,
                  child: (t['logo_url'] as String?) == null ||
                          (t['logo_url'] as String).isEmpty
                      ? const Icon(Icons.storefront_rounded,
                          size: 20, color: AppColors.primary)
                      : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t['nombre'] ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                            color: _colorTexto)),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 5,
                      runSpacing: 3,
                      children: [
                        _badgePequeno(
                          activa ? 'Activa' : 'En revisión',
                          activa ? AppColors.success : AppColors.warm,
                          activa
                              ? Icons.check_circle_rounded
                              : Icons.hourglass_top_rounded,
                        ),
                        _badgePequeno(
                          esVip ? 'PREMIUM' : 'BASIC',
                          esVip ? const Color(0xFFD4AF37) : AppColors.primary,
                          esVip
                              ? Icons.star_rounded
                              : Icons.storefront_outlined,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildStatItem(
                    'Productos',
                    '${t['productos_count'] ?? 0}',
                    Icons.shopping_bag,
                    AppColors.primary),
              ),
              Expanded(
                child: _buildStatItem('Pedidos', '${t['pedidos_count'] ?? 0}',
                    Icons.shopping_cart, AppColors.primary),
              ),
              Expanded(
                child: _buildStatItem('Ingresos', '\$${t['ingresos'] ?? 0}',
                    Icons.attach_money, AppColors.primary),
              ),
            ],
          ),
          _buildBarraPlan(),
          _buildBarraRanurasTienda(),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _btnSecundario(
                  texto: 'Gestionar',
                  icono: Icons.settings_outlined,
                  onPressed: () {
                    context.push('/gestionar-tienda', extra: _miTienda);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _btnPrimario(
                  texto: 'Analíticas',
                  icono: Icons.bar_chart_rounded,
                  onPressed: () {
                    context.push('/vendedor/dashboard',
                        extra: {'id': _miTienda!['id_tienda']});
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _badgePequeno(String texto, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withOpacity(_esOscuro ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 3),
          Text(texto,
              style: GoogleFonts.plusJakartaSans(
                  fontSize: 9.5, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }

  /// Barra genérica reutilizable (uso%) -- misma que ya usan
  /// tienda/anuncios, ahora en un solo lugar para no repetir.
  Widget _barraUso({
    required IconData icono,
    required String etiqueta,
    required String valorDerecha,
    required String detalle,
    required double pct,
    required Color color,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.withOpacity(_esOscuro ? 0.18 : 0.13),
              color.withOpacity(_esOscuro ? 0.06 : 0.04),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withOpacity(0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icono, size: 13, color: color),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(etiqueta,
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: _colorTexto)),
                ),
                Text(valorDerecha,
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: color)),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Container(
                height: 8,
                color: color.withOpacity(0.16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: pct.clamp(0.03, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: LinearGradient(
                            colors: [color.withOpacity(0.65), color]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(detalle,
                style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5, color: _colorTextoSecundario)),
          ],
        ),
      ),
    );
  }

  Widget _buildBarraPlan() {
    final expiraStr = _miTienda?['plan_expira_en'] as String?;
    if (expiraStr == null) return const SizedBox.shrink();
    final expira = DateTime.tryParse(expiraStr);
    if (expira == null) return const SizedBox.shrink();

    final ahora = DateTime.now();
    final restante = expira.difference(ahora);
    final diasRestantes =
        restante.isNegative ? 0 : (restante.inHours / 24).ceil();
    final vencido = diasRestantes <= 0;

    final duracionTotal = (_planActual?['duracion_dias'] as num?)?.toInt();
    double pctUsado;
    if (duracionTotal != null && duracionTotal > 0) {
      pctUsado = vencido
          ? 1.0
          : ((duracionTotal - diasRestantes) / duracionTotal)
              .clamp(0.0, 1.0)
              .toDouble();
    } else {
      pctUsado = vencido ? 1.0 : 0.15;
    }
    final color = _colorFraccion(vencido ? 0 : 1 - pctUsado);

    return Column(
      children: [
        _barraUso(
          icono: Icons.bolt_rounded,
          etiqueta: 'Vigencia del plan',
          valorDerecha: vencido
              ? 'Vencido'
              : diasRestantes == 1
                  ? '1 día'
                  : '$diasRestantes días',
          detalle: vencido
              ? 'Renueva tu plan para seguir visible en el marketplace'
              : duracionTotal != null
                  ? '${(pctUsado * 100).round()}% usado'
                  : 'Plan activo',
          pct: pctUsado,
          color: color,
        ),
        if (vencido || diasRestantes <= 3)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                context.push('/gestionar-planes', extra: _miTienda);
              },
              style: TextButton.styleFrom(
                foregroundColor: color,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.autorenew_rounded, size: 14),
              label: const Text('Renovar plan', style: TextStyle(fontSize: 11.5)),
            ),
          ),
      ],
    );
  }

  Widget _buildBarraRanurasTienda() {
    final idTienda = _miTienda?['id_tienda'] as String?;
    if (idTienda == null) return const SizedBox.shrink();
    return FutureBuilder<({int usados, int max, int maxPlan, int maxExtra})>(
      future: _anunciosService.ranurasDeTienda(idTienda),
      builder: (context, snap) {
        final r = snap.data;
        if (r == null || r.max <= 0) return const SizedBox.shrink();
        final pct = (r.usados / r.max).clamp(0.0, 1.0);
        final restantes = (r.max - r.usados).clamp(0, r.max);
        final color = _colorFraccion(1 - pct);
        final detalle = r.maxExtra > 0
            ? '${r.usados}/${r.max} · ${r.maxPlan} plan + ${r.maxExtra} extra'
            : '${r.usados}/${r.max} ranuras de tu plan';
        return _barraUso(
          icono: Icons.campaign_rounded,
          etiqueta: 'Ranuras de anuncio',
          valorDerecha: restantes <= 0 ? 'Máximo' : '$restantes libres',
          detalle: detalle,
          pct: pct,
          color: color,
        );
      },
    );
  }

  Widget _buildAfiliadoCard() {
    final a = _miAfiliado!;
    return Container(
      decoration: _decoracionGlass(),
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppColors.warm.withOpacity(_esOscuro ? 0.18 : 0.1),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(Icons.handshake_outlined,
                    color: AppColors.warm, size: 16),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text('Mi programa de afiliados',
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: _colorTexto)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildStatItem('Código', a['codigo'] ?? '-',
                    Icons.confirmation_number, AppColors.warm),
              ),
              Expanded(
                child: _buildStatItem('Saldo', '${a['saldo_cup'] ?? 0} CUP',
                    Icons.wallet, AppColors.warm),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _btnSecundario(
            texto: 'Ver perfil completo',
            icono: Icons.visibility_outlined,
            onPressed: () => context.push('/afiliados/perfil'),
          ),
        ],
      ),
    );
  }

  static const Color _kVerdeNegocio = Color(0xFF0D9488);

  Widget _buildNegocioSeccionContenido() {
    final svc = NegocioStateService.instance;
    if (svc.cargando) {
      return const SizedBox(
        height: 70,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final n = svc.miNegocio;
    if (n == null) return _buildNegocioCtaCard();

    switch (svc.estado) {
      case 'activo':
        return _buildNegocioEstadoCard(
          color: AppColors.success,
          icono: Icons.check_circle_rounded,
          titulo: '\"${n['nombre']}\" está aprobado',
          texto: 'Ya aparece en el mapa para siempre. Para que salga en el '
              'feed y en Anuncios, usa "Potenciar mi negocio".',
          botonTexto: 'Ver mi mini-página',
          accion: () => context.push('/negocio/${n['id_negocio']}'),
          accionesSecundarias: [
            (
              icono: Icons.spa_outlined,
              texto: 'Servicios y precios',
              accion: () => mostrarServiciosNegocioSheet(context, n),
            ),
            (
              icono: Icons.campaign_rounded,
              texto: 'Potenciar mi negocio',
              accion: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const StandaloneAnuncioScreen(
                      destinoInicial: 'negocio'))),
            ),
          ],
        );
      case 'rechazado':
        final motivo = n['motivo_rechazo'] as String?;
        return _buildNegocioEstadoCard(
          color: Theme.of(context).colorScheme.error,
          icono: Icons.cancel_rounded,
          titulo: '\"${n['nombre']}\" fue rechazado',
          texto: motivo == null || motivo.trim().isEmpty
              ? 'Tu negocio no cumplió las normas de publicación. '
                  'Corrígelo y vuelve a enviarlo a revisión.'
              : 'Motivo: $motivo',
          botonTexto: 'Editar y reenviar',
          botonIcono: Icons.edit_rounded,
          accion: () => _editarYReenviarNegocio(n),
          accionesSecundarias: [
            (
              icono: Icons.delete_outline_rounded,
              texto: 'Descartar',
              accion: () => _confirmarDescartarNegocio(n),
            ),
          ],
        );
      case 'suspendido':
        return _buildNegocioEstadoCard(
          color: Theme.of(context).colorScheme.error,
          icono: Icons.pause_circle_rounded,
          titulo: '\"${n['nombre']}\" está suspendido',
          texto: 'No es visible temporalmente. Contáctanos por WhatsApp.',
        );
      default:
        return _buildNegocioEstadoCard(
          color: AppColors.warm,
          icono: Icons.hourglass_top_rounded,
          titulo: '\"${n['nombre']}\" está en revisión',
          texto: 'Revisamos tu negocio en un máximo de 72 horas. Te '
              'llegará una notificación con el resultado.',
        );
    }
  }

  /// Tarjeta de estado del negocio (aprobado / rechazado / revisión...).
  /// Fondo con degradado del color del estado, icono en baldosa, un
  /// botón principal opcional y acciones secundarias opcionales.
  Widget _buildNegocioEstadoCard({
    required Color color,
    required IconData icono,
    required String titulo,
    String? texto,
    String? botonTexto,
    IconData botonIcono = Icons.open_in_new_rounded,
    VoidCallback? accion,
    List<({IconData icono, String texto, VoidCallback accion})>?
        accionesSecundarias,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withOpacity(_esOscuro ? 0.20 : 0.14),
            color.withOpacity(_esOscuro ? 0.07 : 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withOpacity(0.32)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withOpacity(_esOscuro ? 0.28 : 0.18),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icono, color: color, size: 20),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(titulo,
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        color: _colorTexto,
                        fontSize: 14.5)),
              ),
            ],
          ),
          if (texto != null) ...[
            const SizedBox(height: 8),
            Text(texto,
                style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5, color: _colorTextoSecundario, height: 1.45)),
          ],
          if (botonTexto != null && accion != null) ...[
            const SizedBox(height: 12),
            _btnPrimario(
              texto: botonTexto,
              icono: botonIcono,
              color: color,
              onPressed: accion,
            ),
          ],
          if (accionesSecundarias != null && accionesSecundarias.isNotEmpty)
            for (final a in accionesSecundarias) ...[
              const SizedBox(height: 8),
              _btnSecundario(
                texto: a.texto,
                icono: a.icono,
                color: color,
                onPressed: a.accion,
              ),
            ],
        ],
      ),
    );
  }

  /// CTA de registro: el registro es GRATIS; se paga solo por promocionar.
  Widget _buildNegocioCtaCard() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            _kVerdeNegocio.withOpacity(_esOscuro ? 0.22 : 0.16),
            AppColors.primary.withOpacity(_esOscuro ? 0.10 : 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _kVerdeNegocio.withOpacity(0.32)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _kVerdeNegocio.withOpacity(_esOscuro ? 0.30 : 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.trending_up_rounded,
                    color: _kVerdeNegocio, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('¿Quieres que te encuentren?',
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        color: _colorTexto,
                        fontSize: 15.5)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Publica tu negocio GRATIS y aparece en el mapa de Al Lado: '
            'los usuarios te encuentran y te piden servicios directamente '
            'desde ahí.',
            style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5, color: _colorTextoSecundario, height: 1.45),
          ),
          const SizedBox(height: 8),
          Text(
            'Para llegar a más gente, elige un paquete de ranuras y tu '
            'negocio saldrá también en el feed y en los anuncios sociales.',
            style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5, color: _colorTextoSecundario, height: 1.45),
          ),
          const SizedBox(height: 14),
          _btnPrimario(
            texto: 'Empezar',
            icono: Icons.arrow_forward_rounded,
            color: _kVerdeNegocio,
            onPressed: _registrarNegocio,
          ),
        ],
      ),
    );
  }

  Future<void> _registrarNegocio() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const OnboardingNegocioScreen()),
    );
    await NegocioStateService.instance.refrescar();
  }

  Future<void> _editarYReenviarNegocio(Map<String, dynamic> negocio) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OnboardingNegocioScreen(negocioRechazado: negocio),
      ),
    );
    await NegocioStateService.instance.refrescar();
  }

  Future<void> _confirmarDescartarNegocio(Map<String, dynamic> negocio) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('¿Descartar "${negocio['nombre']}"?',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800)),
        content: Text(
          'Se borrará este registro por completo. Podrás registrar tu '
          'negocio de nuevo cuando quieras.',
          style: GoogleFonts.plusJakartaSans(height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await NegocioStateService.instance.descartar();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Negocio descartado.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        duration: const Duration(seconds: 6),
      ));
    }
  }

  Widget _buildCuentaVaciaCard() {
    return Container(
      decoration: _decoracionGlass(),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(Icons.storefront_outlined,
              size: 40, color: _colorTextoSecundario),
          const SizedBox(height: 10),
          Text(
            'Aún no tienes una tienda ni un programa de afiliados',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
                color: _colorTextoSecundario, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          _btnPrimario(
            texto: 'Crear tienda',
            icono: Icons.add_business_outlined,
            onPressed: () => context.push('/crear-tienda'),
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon,
      [Color color = AppColors.primary]) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: color.withOpacity(_esOscuro ? 0.18 : 0.1),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 15, color: color),
        ),
        const SizedBox(height: 4),
        Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700, fontSize: 13.5, color: _colorTexto)),
        Text(label,
            style: GoogleFonts.plusJakartaSans(
                fontSize: 9.5, color: _colorTextoSecundario)),
      ],
    );
  }

  // ===================================================================
  // TAB 2: ANUNCIOS -- ranuras REALES de anuncio independiente
  // ===================================================================
  Widget _buildTabAnuncios() {
    return RefreshIndicator(
      onRefresh: _recargarAnuncios,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          14,
          12,
          14,
          MediaQuery.of(context).padding.bottom + 96,
        ),
        children: [
          Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.primary.withOpacity(_esOscuro ? 0.22 : 0.14),
                    AppColors.primary.withOpacity(_esOscuro ? 0.10 : 0.06),
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                border:
                    Border.all(color: AppColors.primary.withOpacity(0.30)),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const StandaloneAnuncioScreen()),
                  );
                  await _recargarAnuncios();
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.rocket_launch_rounded,
                          color: AppColors.primary, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '¿Vas a vender algo puntual? Publica un anuncio '
                          'independiente sin tienda ni negocio.',
                          style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              color: _colorTextoSecundario,
                              height: 1.4),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          color: AppColors.primary, size: 22),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // ---------- Compras pendientes de verificación ----------
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _pendientesStandaloneFuture,
            builder: (context, snap) {
              final pends = snap.data ?? const [];
              if (pends.isEmpty) return const SizedBox.shrink();
              final codigo = (pends.first['codigo_ref'] as String?) ?? '';
              final extra =
                  pends.length > 1 ? ' (y ${pends.length - 1} más)' : '';
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warm.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.warm.withOpacity(0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.hourglass_top_rounded,
                        size: 18, color: AppColors.warm),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Compra ${codigo.trim().isEmpty ? 'registrada' : codigo}'
                        '$extra en revisión.',
                        style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _colorTexto),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          _buildSectionTitle(
              'Ranuras de anuncio independiente', Icons.campaign_rounded),
          const SizedBox(height: 8),
          FutureBuilder<({int usados, int max, DateTime? vigenteHasta})>(
            future: _ranurasStandaloneFuture,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final r = snap.data;
              final max = r?.max ?? 0;
              final usados = r?.usados ?? 0;

              if (max <= 0) {
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: _decoracionGlass(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.workspace_premium_rounded,
                              size: 17, color: AppColors.warm),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text('No tienes ranuras activas',
                                style: GoogleFonts.plusJakartaSans(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: _colorTexto)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Compra un paquete para poder publicar tu anuncio '
                        'independiente.',
                        style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: _colorTextoSecundario,
                            height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      _btnPrimario(
                        texto: 'Ver planes disponibles',
                        icono: Icons.local_offer_rounded,
                        onPressed: () async {
                          await mostrarPlanesStandaloneSheet(context,
                              onCompraRegistrada: _recargarAnuncios);
                        },
                      ),
                    ],
                  ),
                );
              }

              final pct = (usados / max).clamp(0.0, 1.0);
              final restantes = (max - usados).clamp(0, max);
              final color = _colorFraccion(1 - pct);
              final vigenteHasta = r?.vigenteHasta;

              double? pctVigencia;
              int? diasRestantesVigencia;
              if (vigenteHasta != null) {
                final restante = vigenteHasta.difference(DateTime.now());
                diasRestantesVigencia =
                    restante.isNegative ? 0 : (restante.inHours / 24).ceil();
              }

              return Container(
                decoration: _decoracionGlass(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _barraUso(
                      icono: Icons.campaign_rounded,
                      etiqueta: 'Ranuras en uso',
                      valorDerecha: restantes <= 0
                          ? 'Sin libres'
                          : '$restantes libre${restantes == 1 ? '' : 's'}',
                      detalle: '$usados de $max en uso',
                      pct: pct,
                      color: color,
                    ),
                    if (diasRestantesVigencia != null)
                      _barraUso(
                        icono: Icons.schedule_rounded,
                        etiqueta: 'Vence tu próxima ranura',
                        valorDerecha: diasRestantesVigencia <= 0
                            ? 'Hoy'
                            : diasRestantesVigencia == 1
                                ? '1 día'
                                : '$diasRestantesVigencia días',
                        detalle:
                            '${vigenteHasta!.day}/${vigenteHasta.month}/${vigenteHasta.year}',
                        pct: diasRestantesVigencia <= 0
                            ? 1.0
                            : (1 - (diasRestantesVigencia / 30))
                                .clamp(0.0, 1.0)
                                .toDouble(),
                        color: _colorFraccion(
                            (diasRestantesVigencia / 30).clamp(0.0, 1.0)),
                      ),
                    const SizedBox(height: 10),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _permisosStandaloneFuture,
                      builder: (context, psnap) {
                        final permisos = psnap.data ?? const [];
                        if (permisos.isEmpty) return const SizedBox.shrink();
                        return Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: permisos.map((p) {
                            final paquete =
                                p['paquetes_anuncio'] as Map<String, dynamic>?;
                            final nombre =
                                paquete?['nombre'] as String? ?? 'Paquete';
                            final hasta =
                                DateTime.tryParse(p['hasta'] as String? ?? '');
                            final txt = hasta != null
                                ? '$nombre · ${hasta.day}/${hasta.month}'
                                : nombre;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(txt,
                                  style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: color)),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _btnSecundario(
                            texto: 'Más ranuras',
                            icono: Icons.add_rounded,
                            onPressed: () async {
                              await mostrarPlanesStandaloneSheet(context,
                                  onCompraRegistrada: _recargarAnuncios);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _btnPrimario(
                            texto: 'Crear anuncio',
                            icono: Icons.add_circle_outline_rounded,
                            onPressed: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const StandaloneAnuncioScreen(),
                                ),
                              );
                              await _recargarAnuncios();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _btnSecundario(
                      texto: 'Mis anuncios independientes',
                      icono: Icons.inventory_2_outlined,
                      onPressed: () async {
                        await mostrarGestionarAnunciosStandaloneSheet(context);
                        await _recargarAnuncios();
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Fondo de la pantalla: degradado azul muy suave + dos manchas
/// difuminadas (radiales, sin BackdropFilter => barato de renderizar).
class _FondoPerfil extends StatelessWidget {
  final bool oscuro;
  const _FondoPerfil({required this.oscuro});

  Widget _mancha(Color c, double d, double opacidad) {
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [c.withOpacity(opacidad), c.withOpacity(0)],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).scaffoldBackgroundColor;
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: oscuro
                      ? [base, base]
                      : const [
                          Color(0xFFEAF1FF),
                          Color(0xFFF5F8FF),
                          Color(0xFFFFFFFF),
                        ],
                ),
              ),
            ),
          ),
          Positioned(
              top: -90,
              right: -70,
              child: _mancha(AppColors.primary, 300, oscuro ? 0.22 : 0.30)),
          Positioned(
              top: 300,
              left: -120,
              child: _mancha(AppColors.primary, 280, oscuro ? 0.10 : 0.12)),
        ],
      ),
    );
  }
}
