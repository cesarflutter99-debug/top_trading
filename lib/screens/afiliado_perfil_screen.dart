// afiliado_perfil_screen.dart
//
// REDISEÑO (2026-11) según imagen de referencia -- SIN funcionalidades nuevas:
//   - Header azul con avatar a la izquierda + nombre, código y "Compartir".
//   - Tarjeta verde de saldo con teléfono y tarjeta en la franja inferior
//     (reemplaza la tarjeta separada "Datos de contacto", que se eliminó).
//   - "Tiendas referidas" e "Historial de retiros" ahora son tarjetas con
//     icono + título, y muestran 5 filas con botón "Ver más" que despliega
//     hasta 100 (sin scroll infinito).
//   - El botón inferior "Editar mis datos" abre una hoja con los mismos
//     campos que ya existían (nombre, teléfono, tarjeta) y reutiliza
//     _guardarEdicion().
//
// Se conserva tal cual: solicitar retiro, compartir código, agrupar tiendas,
// eliminar cuenta (con verificación) y el refresco de AfiliadoStateService.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/app_colors.dart';
import '../core/app_links_config.dart';
import '../core/supabase_client.dart';
import '../services/tiendas_service.dart';
import '../services/afiliado_state_service.dart';

// ── Constantes de diseño (tomadas de la imagen de referencia) ──────────
const double _kRadioTarjeta = 28;
const int _kLimiteInicial = 5;
const int _kLimiteMaximo = 100;

const Color _azulA = Color(0xFF2F8BFF);
const Color _azulB = Color(0xFF1456D9);
const Color _verdeA = Color(0xFF12C98A);
const Color _verdeB = Color(0xFF0A9C9C);
const Color _verdeOscuro = Color(0xFF0A6F6F);
const Color _moradoAvatar = Color(0xFF5B2A9E);

class AfiliadoPerfilScreen extends StatefulWidget {
  const AfiliadoPerfilScreen({super.key});

  @override
  State<AfiliadoPerfilScreen> createState() => _AfiliadoPerfilScreenState();
}

class _AfiliadoPerfilScreenState extends State<AfiliadoPerfilScreen> {
  final _tiendasService = TiendasService();

  Map<String, dynamic>? _afiliado;
  bool _cargando = true;
  bool _eliminandoCuenta = false;
  bool _verTodasTiendas = false;
  bool _verTodosRetiros = false;

  final _nombreCtrl = TextEditingController();
  final _telefonoCtrl = TextEditingController();
  final _tarjetaCtrl = TextEditingController();

  late Future<List<Map<String, dynamic>>> _comisiones;
  late Future<List<Map<String, dynamic>>> _retiros;

  bool get _esOscuro => Theme.of(context).brightness == Brightness.dark;
  Color get _colorTexto => _esOscuro ? const Color(0xFFF5F5F4) : AppColors.ink;
  Color get _colorTextoSecundario =>
      _esOscuro ? AppColors.inkSecundarioDark : AppColors.inkSecundarioLight;
  Color get _colorFondo => Theme.of(context).scaffoldBackgroundColor;
  Color get _colorSuperficie => _esOscuro
      ? AppColors.cardTransparentDark
      : AppColors.cardTransparentLight;
  Color get _colorBorde =>
      (_esOscuro ? AppColors.borderDark : AppColors.borderLight)
          .withOpacity(0.6);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _telefonoCtrl.dispose();
    _tarjetaCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    final afiliado = await _tiendasService.obtenerMiAfiliado();
    if (!mounted) return;
    setState(() {
      _afiliado = afiliado;
      _nombreCtrl.text = afiliado?['nombre'] ?? '';
      _telefonoCtrl.text = afiliado?['telefono'] ?? '';
      _tarjetaCtrl.text = afiliado?['numero_tarjeta'] ?? '';
      _cargando = false;
    });
    if (afiliado != null) {
      final id = afiliado['id_afiliado'] as String;
      setState(() {
        _comisiones = _tiendasService.obtenerUsosDeAfiliado(id);
        _retiros = _tiendasService.obtenerRetirosDeAfiliado(id);
      });
    }
  }

  String? get _fotoGoogle =>
      supabase.auth.currentUser?.userMetadata?['avatar_url'] as String?;

  /// Devuelve true si se guardó correctamente (para que la hoja de edición
  /// sepa si debe cerrarse).
  Future<bool> _guardarEdicion() async {
    if (_afiliado == null) return false;
    try {
      await _tiendasService.actualizarAfiliado(
        idAfiliado: _afiliado!['id_afiliado'],
        nombre: _nombreCtrl.text.trim(),
        telefono: _telefonoCtrl.text.trim(),
        numeroTarjeta: _tarjetaCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Datos actualizados ✅')),
        );
        await _cargar();
      }
      // FIX (persistencia): propaga el cambio al estado global para
      // que Home / Mi Perfil, que también muestran datos del
      // afiliado, se enteren sin tener que volver a entrar a la app.
      await AfiliadoStateService.instance.refrescar();
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo actualizar: $e')),
        );
      }
      return false;
    }
  }

  /// Hoja inferior con los mismos campos de edición que antes vivían dentro
  /// de la tarjeta "Datos de contacto".
  Future<void> _abrirEdicion() async {
    if (_afiliado == null) return;
    // Si el usuario cerró la hoja sin guardar, restauramos lo guardado.
    _nombreCtrl.text = _afiliado!['nombre'] ?? '';
    _telefonoCtrl.text = _afiliado!['telefono'] ?? '';
    _tarjetaCtrl.text = _afiliado!['numero_tarjeta'] ?? '';
    bool guardando = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Editar mis datos',
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800, fontSize: 18)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nombreCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _telefonoCtrl,
                    keyboardType: TextInputType.phone,
                    decoration:
                        const InputDecoration(labelText: 'Teléfono (WhatsApp)'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tarjetaCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Número de tarjeta'),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: guardando
                          ? null
                          : () async {
                              setModalState(() => guardando = true);
                              final ok = await _guardarEdicion();
                              if (!ctx.mounted) return;
                              if (ok) {
                                Navigator.pop(ctx);
                              } else {
                                setModalState(() => guardando = false);
                              }
                            },
                      style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                      child: guardando
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Text('Guardar cambios'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _abrirModalRetiro() async {
    if (_afiliado == null) return;
    final saldo = (_afiliado!['saldo_cup'] as num).toDouble();
    final retiradoHoy =
        await _tiendasService.obtenerRetiradoHoy(_afiliado!['id_afiliado']);
    final disponibleHoy = (10000 - retiradoHoy).clamp(0, 10000).toDouble();
    final maximoPermitido = saldo < disponibleHoy ? saldo : disponibleHoy;

    if (!mounted) return;

    if (maximoPermitido < 1000) {
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('No puedes retirar ahora'),
          content: Text(saldo < 1000
              ? 'Necesitas al menos 1000 CUP de saldo para solicitar un retiro.'
              : 'Ya solicitaste el máximo de 10,000 CUP permitido hoy. Intenta mañana.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
      return;
    }

    final montoCtrl = TextEditingController();
    String? error;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Solicitar retiro',
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800, fontSize: 18)),
                const SizedBox(height: 6),
                Text(
                  'Mínimo 1000 CUP · Máximo $maximoPermitido CUP ahora mismo '
                  '(según tu saldo y el tope diario de 10,000 CUP).',
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5, color: AppColors.inkSecundarioLight),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: montoCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Monto a retirar (CUP)',
                    border: const OutlineInputBorder(),
                    errorText: error,
                  ),
                  onChanged: (_) => setModalState(() => error = null),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final monto = double.tryParse(montoCtrl.text.trim());
                      if (monto == null) {
                        setModalState(() => error = 'Ingresa un monto válido');
                        return;
                      }
                      if (monto < 1000) {
                        setModalState(() => error = 'El mínimo es 1000 CUP');
                        return;
                      }
                      if (monto > maximoPermitido) {
                        setModalState(() => error =
                            'No puedes superar $maximoPermitido CUP ahora');
                        return;
                      }
                      Navigator.pop(ctx);
                      await _confirmarRetiro(monto);
                    },
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: const Text('Solicitar retiro'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmarRetiro(double monto) async {
    try {
      await _tiendasService.solicitarRetiro(
        idAfiliado: _afiliado!['id_afiliado'],
        montoCup: monto,
      );

      final telefonoAdmin =
          await _tiendasService.obtenerContactoWhatsappActivo();
      if (telefonoAdmin != null) {
        final mensaje = Uri.encodeComponent(
          'Hola, soy ${_afiliado!['nombre']} y solicito retirar '
          '${monto.toStringAsFixed(0)} CUP de mis comisiones. '
          'Mi código de afiliado es: ${_afiliado!['codigo']}.',
        );
        final url = Uri.parse('https://wa.me/$telefonoAdmin?text=$mensaje');
        await launchUrl(url, mode: LaunchMode.externalApplication);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Solicitud de retiro enviada ✅')),
        );
        await _cargar();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo solicitar el retiro: $e')),
        );
      }
    }
  }

  Future<void> _copiarCodigo() async {
    if (_afiliado == null) return;
    final codigo = (_afiliado!['codigo'] ?? '').toString();
    await Clipboard.setData(ClipboardData(text: codigo));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Código copiado')),
    );
  }

  void _compartirCodigo() {
    if (_afiliado == null) return;
    final codigo = _afiliado!['codigo'] ?? '';
    final link = kEnlaceAfiliado(codigo);
    Share.share(
      '¡Únete a Al Lado! 🛍️\n'
      'Usa mi código de afiliado "$codigo" al registrar tu tienda y obtén '
      '10% de descuento en tu primer plan.\n\n'
      '$link',
    );
  }

  /// Agrupa el historial de comisiones (_comisiones) por tienda para
  /// armar la lista de "Tiendas referidas" -- una fila por tienda,
  /// no una por cada uso/comisión.
  List<Map<String, dynamic>> _agruparPorTienda(
      List<Map<String, dynamic>> usos) {
    final Map<String, Map<String, dynamic>> agrupado = {};
    for (final u in usos) {
      final tienda = u['tiendas'] as Map<String, dynamic>? ?? {};
      final id = (tienda['id_tienda'] ?? u['id_tienda'] ?? tienda['nombre'])
          ?.toString();
      if (id == null) continue;
      final acumuladoPrevio =
          (agrupado[id]?['comision_acumulada'] as num?) ?? 0;
      final estaAprobado = u['estado'] == 'aprobado';
      agrupado[id] = {
        'id_tienda': id,
        'nombre': tienda['nombre'] ?? 'Tienda',
        'logo_url': tienda['logo_url'],
        'comision_acumulada': acumuladoPrevio +
            (estaAprobado ? (u['comision_cup_acreditada'] ?? 0) : 0),
        'estado': u['estado'],
        'creado_en': u['creado_en'],
      };
    }
    return agrupado.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return Scaffold(
        backgroundColor: _colorFondo,
        appBar: AppBar(title: const Text('Mi Perfil de Afiliado')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_afiliado == null) {
      return Scaffold(
        backgroundColor: _colorFondo,
        appBar: AppBar(title: const Text('Mi Perfil de Afiliado')),
        body: const Center(child: Text('Todavía no eres afiliado.')),
      );
    }

    final saldo = (_afiliado!['saldo_cup'] as num).toDouble();

    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: AppBar(
        title: Text(
          'Mi Perfil de Afiliado',
          style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w700, fontSize: 18),
        ),
        centerTitle: false,
        backgroundColor: _colorFondo,
        foregroundColor: _colorTexto,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildHeader(),
            const SizedBox(height: 16),
            _buildSaldoCard(saldo),
            const SizedBox(height: 16),
            _tarjetaSeccion(
              icono: Icons.storefront_rounded,
              colorIcono: const Color(0xFF0FA38A),
              titulo: 'Tiendas referidas',
              hijo: _buildTiendasReferidas(),
            ),
            const SizedBox(height: 16),
            _tarjetaSeccion(
              icono: Icons.history_rounded,
              colorIcono: const Color(0xFF1E6FE8),
              titulo: 'Historial de retiros',
              onTap: _abrirModalRetiro,
              hijo: _buildRetiros(),
            ),
            const SizedBox(height: 18),
            _buildBotonEditar(),
            const SizedBox(height: 20),
            _buildEliminarCuenta(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // ── Header azul ──────────────────────────────────────────────────────
  Widget _buildHeader() {
    final nombre = (_afiliado!['nombre'] ?? '').toString();
    final inicial = nombre.isNotEmpty ? nombre[0].toUpperCase() : '?';
    final foto = _fotoGoogle;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_azulA, _azulB],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(_kRadioTarjeta),
        boxShadow: [
          BoxShadow(
            color: _azulB.withOpacity(0.30),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.35),
            ),
            child: CircleAvatar(
              radius: 38,
              backgroundColor: _moradoAvatar,
              backgroundImage: foto != null ? NetworkImage(foto) : null,
              child: foto == null
                  ? Text(
                      inicial,
                      style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 42),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  nombre,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 22),
                ),
                const SizedBox(height: 8),
                Material(
                  color: Colors.white.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: _copiarCodigo,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'Código: ${_afiliado!['codigo']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                  fontSize: 13),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.copy_rounded,
                              size: 18, color: Colors.white),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _compartirCodigo,
                  icon: const Icon(Icons.share_outlined,
                      size: 18, color: Colors.white),
                  label: Text('Compartir',
                      style: GoogleFonts.plusJakartaSans(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Colors.white, width: 1.4),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Tarjeta verde de saldo ───────────────────────────────────────────
  Widget _buildSaldoCard(double saldo) {
    final tarjeta = (_afiliado!['numero_tarjeta'] ?? '').toString();
    final telefono = (_afiliado!['telefono'] ?? '-').toString();
    // Número completo agrupado de 4 en 4 (ej. 8488 4840 4048 4848).
    final tarjetaAgrupada = tarjeta
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAllMapped(RegExp(r'.{1,4}'), (m) => '${m[0]} ')
        .trim();

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_kRadioTarjeta),
        boxShadow: [
          BoxShadow(
            color: _verdeB.withOpacity(0.30),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_kRadioTarjeta),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [_verdeA, _verdeB],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -24,
                bottom: 48,
                child: Icon(Icons.star_rounded,
                    size: 130, color: Colors.white.withOpacity(0.10)),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.account_balance_wallet_rounded,
                                color: Colors.white, size: 28),
                            const SizedBox(width: 10),
                            Text('Saldo actual',
                                style: GoogleFonts.plusJakartaSans(
                                    color: Colors.white, fontSize: 16)),
                            const Spacer(),
                            const Icon(Icons.contactless_outlined,
                                color: Colors.white, size: 32),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${saldo.toStringAsFixed(0)} CUP',
                          style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 44,
                              height: 1.1),
                        ),
                        if (tarjetaAgrupada.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tarjetaAgrupada,
                              maxLines: 1,
                              style: const TextStyle(
                                  fontFamily: 'monospace',
                                  color: Colors.white,
                                  fontSize: 18,
                                  letterSpacing: 2),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // Franja inferior: teléfono | tarjeta
                  Container(
                    width: double.infinity,
                    color: Colors.black.withOpacity(0.20),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: _datoFranja(
                              Icons.phone_rounded, 'Teléfono: $telefono'),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          color: Colors.white54,
                        ),
                        Expanded(
                          child: _datoFranja(Icons.credit_card_rounded,
                              'Tarjeta: ${tarjeta.isEmpty ? '-' : tarjeta}'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _datoFranja(IconData icono, String texto) {
    return Row(
      children: [
        Icon(icono, color: Colors.white, size: 20),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              texto,
              maxLines: 1,
              style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500),
            ),
          ),
        ),
      ],
    );
  }

  // ── Tarjeta blanca con icono + título ────────────────────────────────
  Widget _tarjetaSeccion({
    required IconData icono,
    required Color colorIcono,
    required String titulo,
    required Widget hijo,
    VoidCallback? onTap,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _colorSuperficie,
        borderRadius: BorderRadius.circular(_kRadioTarjeta),
        border: Border.all(color: _colorBorde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorIcono.withOpacity(0.16),
                  ),
                  child: Icon(icono, color: colorIcono, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    titulo,
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: _colorTexto),
                  ),
                ),
                if (onTap != null)
                  Icon(Icons.chevron_right_rounded,
                      color: _colorTextoSecundario),
              ],
            ),
          ),
          const SizedBox(height: 10),
          hijo,
        ],
      ),
    );
  }

  // ── Tiendas referidas ────────────────────────────────────────────────
  Widget _buildTiendasReferidas() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _comisiones,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _cajaVacia(Icons.info_outline_rounded,
              'No se pudieron cargar tus tiendas referidas.');
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final tiendas = _agruparPorTienda(snapshot.data!);
        if (tiendas.isEmpty) {
          return _cajaVacia(
              Icons.info_outline_rounded,
              'Todavía nadie usó tu código. Comparte tu código para empezar '
              'a sumar tiendas referidas.');
        }
        final total = tiendas.length;
        final tope = _verTodasTiendas ? _kLimiteMaximo : _kLimiteInicial;
        final mostrar = tiendas.take(tope).toList();
        return Column(
          children: [
            ...mostrar.map((t) => _filaTiendaReferida(t)),
            if (total > _kLimiteInicial)
              TextButton(
                onPressed: () =>
                    setState(() => _verTodasTiendas = !_verTodasTiendas),
                child: Text(_verTodasTiendas ? 'Ver menos' : 'Ver más'),
              ),
            if (_verTodasTiendas && total > _kLimiteMaximo)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Mostrando $_kLimiteMaximo de $total',
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5, color: _colorTextoSecundario),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _filaTiendaReferida(Map<String, dynamic> t) {
    final logo = t['logo_url'] as String?;
    final comision = (t['comision_acumulada'] as num?) ?? 0;
    final aprobado = t['estado'] == 'aprobado';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: CircleAvatar(
        radius: 20,
        backgroundColor: AppColors.warm.withOpacity(0.1),
        backgroundImage:
            (logo != null && logo.isNotEmpty) ? NetworkImage(logo) : null,
        child: (logo == null || logo.isEmpty)
            ? const Icon(Icons.storefront_rounded, color: AppColors.warm)
            : null,
      ),
      title: Text(t['nombre'] ?? 'Tienda',
          style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w600, fontSize: 13.5, color: _colorTexto)),
      subtitle: Text(
        aprobado ? 'Comisión aprobada' : 'Pendiente de aprobación',
        style: GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            color: aprobado ? AppColors.success : Colors.orange),
      ),
      trailing: Text(
        '+${comision.toStringAsFixed(0)} CUP',
        style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w700, color: AppColors.warm, fontSize: 13),
      ),
    );
  }

  // ── Historial de retiros ─────────────────────────────────────────────
  Widget _buildRetiros() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _retiros,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _cajaVacia(Icons.info_outline_rounded,
              'No se pudieron cargar tus retiros.');
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final retiros = snapshot.data!;
        if (retiros.isEmpty) {
          return _cajaVacia(
              Icons.description_outlined, 'Aún no has solicitado retiros.');
        }
        final total = retiros.length;
        final tope = _verTodosRetiros ? _kLimiteMaximo : _kLimiteInicial;
        final mostrar = retiros.take(tope).toList();
        return Column(
          children: [
            ...mostrar.map((r) {
              final pagado = r['estado'] == 'pagado';
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(
                  pagado ? Icons.check_circle_rounded : Icons.schedule_rounded,
                  color: pagado ? AppColors.success : Colors.orange,
                ),
                title: Text(
                  '${(r['monto_cup'] as num).toStringAsFixed(0)} CUP',
                  style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w600, color: _colorTexto),
                ),
                trailing: Text(
                  pagado ? 'Pagado' : 'Pendiente',
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: pagado ? AppColors.success : Colors.orange),
                ),
              );
            }),
            if (total > _kLimiteInicial)
              TextButton(
                onPressed: () =>
                    setState(() => _verTodosRetiros = !_verTodosRetiros),
                child: Text(_verTodosRetiros ? 'Ver menos' : 'Ver más'),
              ),
            if (_verTodosRetiros && total > _kLimiteMaximo)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Mostrando $_kLimiteMaximo de $total',
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5, color: _colorTextoSecundario),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Caja gris interior para estados vacíos / de error (como en la imagen).
  Widget _cajaVacia(IconData icono, String texto) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _colorTextoSecundario.withOpacity(0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(icono, size: 22, color: _colorTextoSecundario),
          const SizedBox(width: 12),
          Expanded(
            child: Text(texto,
                style: GoogleFonts.plusJakartaSans(
                    color: _colorTextoSecundario, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  // ── Botón "Editar mis datos" ─────────────────────────────────────────
  Widget _buildBotonEditar() {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0FA38A), Color(0xFF0A7F78)],
        ),
        borderRadius: BorderRadius.circular(40),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0A7F78).withOpacity(0.30),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(40),
          onTap: _abrirEdicion,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.edit_outlined, color: Colors.white, size: 24),
                const SizedBox(width: 10),
                Text('Editar mis datos',
                    style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Eliminar cuenta (sin cambios de lógica) ──────────────────────────
  Widget _buildEliminarCuenta() {
    return Card(
      color: Colors.red.withOpacity(_esOscuro ? 0.10 : 0.05),
      child: ListTile(
        leading: _eliminandoCuenta
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const CircleAvatar(
                backgroundColor: Colors.red,
                child: Icon(Icons.person_remove_outlined,
                    color: Colors.white, size: 18),
              ),
        title: Text(
          'Eliminar cuenta de afiliado',
          style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w600, color: Colors.red),
        ),
        subtitle: const Text(
            'Bloqueado si tienes un retiro pendiente de aprobación'),
        onTap: _eliminandoCuenta ? null : _confirmarEliminarCuenta,
      ),
    );
  }

  Future<void> _confirmarEliminarCuenta() async {
    if (_afiliado == null) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar cuenta de afiliado?'),
        content: const Text(
          'Esta acción desactiva tu perfil de afiliado. Tu código, saldo '
          'e historial se conservan -- si vuelves a registrarte con esta '
          'misma cuenta de Google, recuperas todo tal como lo dejaste.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    setState(() => _eliminandoCuenta = true);
    try {
      final idAfiliado = _afiliado!['id_afiliado'];
      await _tiendasService.darDeBajaAfiliado(idAfiliado);

      // FIX: no confiamos en que la llamada anterior no haya lanzado
      // una excepción -- volvemos a preguntar si el afiliado sigue
      // existiendo. Si sigue ahí, algo en el backend (RLS, un WHERE
      // que no matchea, la regla de "retiro pendiente") está
      // bloqueando la baja sin avisar, y hay que decirlo claro.
      final sigueExistiendo = await _tiendasService.obtenerMiAfiliado();
      if (!mounted) return;

      if (sigueExistiendo != null) {
        setState(() => _eliminandoCuenta = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo eliminar tu cuenta de afiliado. Es posible que '
              'tengas un retiro pendiente de aprobación -- espera a que se '
              'resuelva e inténtalo de nuevo.',
            ),
            duration: Duration(seconds: 5),
          ),
        );
        return;
      }

      // FIX (persistencia): limpia el estado global YA, en el mismo
      // frame -- sin esto, Home/Mi Perfil seguían mostrando el chip
      // "Afiliado" y el acceso al perfil hasta reiniciar la app.
      AfiliadoStateService.instance.limpiar();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cuenta de afiliado eliminada')),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _eliminandoCuenta = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))),
        );
      }
    }
  }
}
