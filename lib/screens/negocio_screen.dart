// negocio_screen.dart
//
// Mini-página del negocio (barbería, taller, joyería...): portada,
// logo, descripción, dirección, horario, lista de precios opcional y
// botones de acción. Sin productos ni carrito -- el objetivo es que el
// anuncio tenga a dónde llevar al usuario.
// Ruta pública: /negocio/:idNegocio (se puede abrir sin sesión).
//
// REDISEÑO (2026-11), según el mockup "Barber shop":
//   - Portada con corte diagonal, botones flotantes (volver / compartir)
//     y logo circular con borde verde.
//   - Botón principal "Contactar por WhatsApp" (si el negocio lo tiene).
//   - Píldora verde partida: "Cómo llegar | Compartir".
//       * Cómo llegar usa la latitud/longitud del negocio (Apple Maps en
//         iOS, Google Maps en el resto).
//       * Compartir usa share_plus con el enlace kEnlaceNegocio.
//   - Horario en cuadrícula con el día de hoy resaltado.
//   - Precios (solo texto).
//   - Vista del DUEÑO: además "Editar servicios y precios" y "Eliminar
//     mi negocio" (borrado real, con confirmación).
//   - Modo oscuro soportado.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/app_colors.dart';
import '../core/app_links_config.dart';
import '../core/supabase_client.dart';
import '../services/negocios_service.dart';
import '../services/negocio_state_service.dart';
import '../widgets/servicios_negocio_sheet.dart';

// Mismo verde que el borde de los anuncios de negocio (tarjeta_anuncio).
const Color _kVerdeNegocio = Color(0xFF0D9488);

const List<String> _kDiasClave = [
  'lun',
  'mar',
  'mie',
  'jue',
  'vie',
  'sab',
  'dom'
];
const List<String> _kDiasCorto = [
  'Lun',
  'Mar',
  'Mié',
  'Jue',
  'Vie',
  'Sáb',
  'Dom'
];

/// Alto de la zona de portada (imagen + corte diagonal).
const double _kAltoPortada = 270;

class NegocioScreen extends StatefulWidget {
  final String idNegocio;
  const NegocioScreen({super.key, required this.idNegocio});

  @override
  State<NegocioScreen> createState() => _NegocioScreenState();
}

class _NegocioScreenState extends State<NegocioScreen> {
  final _service = NegociosService();
  late Future<Map<String, dynamic>?> _future;

  @override
  void initState() {
    super.initState();
    _future = _service.obtenerNegocio(widget.idNegocio);
  }

  // ---------- colores adaptativos ----------

  bool get _oscuro => Theme.of(context).brightness == Brightness.dark;
  Color get _texto => _oscuro ? const Color(0xFFF5F5F4) : AppColors.ink;
  Color get _textoSec =>
      _oscuro ? const Color(0xFFA8A29E) : AppColors.inkSecundarioLight;

  // ---------- parsing defensivo de los jsonb ----------

  Map<String, dynamic>? _parseHorario(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.isNotEmpty) {
      try {
        final decod = jsonDecode(raw);
        if (decod is Map) return Map<String, dynamic>.from(decod);
      } catch (_) {}
    }
    return null;
  }

  List<Map<String, dynamic>> _parsePrecios(Object? raw) {
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  /// Devuelve "09:00 - 17:00" o null si ese día está cerrado.
  String? _franjaDia(Map<String, dynamic> horario, String clave) {
    final dia = horario[clave];
    if (dia is Map) {
      final m = Map<String, dynamic>.from(dia);
      if (m['descanso'] == true || m['cerrado'] == true) return null;
      final abre = m['abre']?.toString();
      final cierra = m['cierra']?.toString();
      if (abre != null &&
          abre.isNotEmpty &&
          cierra != null &&
          cierra.isNotEmpty) {
        return '$abre - $cierra';
      }
    }
    return null;
  }

  // ---------- acciones ----------

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _abrirWhatsapp(String telefono, String nombreNegocio) async {
    final limpio = telefono.replaceAll(RegExp(r'[^\d]'), '');
    final mensaje = Uri.encodeComponent(
        'Hola! Vi "$nombreNegocio" en Al Lado y quiero más información.');
    final url = Uri.parse('https://wa.me/$limpio?text=$mensaje');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      _snack('No se pudo abrir WhatsApp');
    }
  }

  /// Abre la app de mapas con la ruta hacia el negocio.
  Future<void> _comoLlegar(double lat, double lon) async {
    final uri = (!kIsWeb && Platform.isIOS)
        ? Uri.parse('https://maps.apple.com/?daddr=$lat,$lon&dirflg=d')
        : Uri.parse(
            'https://www.google.com/maps/dir/?api=1&destination=$lat,$lon');
    try {
      final abierto =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!abierto) _snack('No se pudo abrir el mapa');
    } catch (_) {
      _snack('No se pudo abrir el mapa');
    }
  }

  void _compartir(String nombre) {
    final link = kEnlaceNegocio(widget.idNegocio);
    if (nombre.trim().isEmpty) {
      Share.share('Mira este negocio en Al Lado: $link');
      return;
    }
    Share.share('Mira "$nombre" en Al Lado: $link');
  }

  /// Confirmación + borrado del negocio propio. Persistente: la fila se
  /// elimina en Supabase y en cascada sus anuncios/permisos/compras.
  /// NegociosService.eliminarNegocio verifica que realmente se borró algo
  /// (la RLS puede bloquear el DELETE sin lanzar error) y limpia las
  /// fotos y el caché.
  Future<void> _confirmarEliminar(Map<String, dynamic> datos) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('¿Eliminar "${datos['nombre']}"?',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800)),
        content: Text(
          'Se borrará tu negocio y TODO lo asociado: anuncios, paquetes '
          'comprados y su historial. Esta acción no se puede deshacer.',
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
            child: const Text('Eliminar definitivamente'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await _service.eliminarNegocio(widget.idNegocio);
      // El CTA "Promociona tu negocio" y el resto de la app se enteran al
      // instante (fuente única de verdad).
      await NegocioStateService.instance.refrescar();
      if (!mounted) return;
      Navigator.of(context).pop();
      _snack('Tu negocio fue eliminado.');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        duration: const Duration(seconds: 6),
      ));
    }
  }

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    final fondo = _oscuro
        ? Theme.of(context).scaffoldBackgroundColor
        : const Color(0xFFFAFAF9);

    return FutureBuilder<Map<String, dynamic>?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: fondo,
            appBar: AppBar(title: const Text('Negocio')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final datos = snapshot.data;
        if (datos == null || datos['estado'] != 'activo') {
          return Scaffold(
            backgroundColor: fondo,
            appBar: AppBar(title: const Text('Negocio')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.storefront,
                        size: 56, color: Colors.grey.shade400),
                    const SizedBox(height: 14),
                    Text(
                      'Este negocio no está disponible',
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return Scaffold(
          backgroundColor: fondo,
          body: _buildContenido(context, datos),
        );
      },
    );
  }

  Widget _buildContenido(BuildContext context, Map<String, dynamic> datos) {
    final nombre = datos['nombre']?.toString() ?? '';
    final categoria = datos['categoria']?.toString();
    final descripcion = datos['descripcion']?.toString();
    final whatsapp = datos['whatsapp']?.toString();
    final direccion = datos['direccion']?.toString();
    final lat = (datos['latitud'] as num?)?.toDouble();
    final lon = (datos['longitud'] as num?)?.toDouble();
    final horario = _parseHorario(datos['horario']);
    final precios = _parsePrecios(datos['lista_precios']);
    final uid = supabase.auth.currentUser?.id;
    final esDueno = uid != null && uid == datos['id_dueno'];

    return ListView(
      // Padding explícito: la portada llega hasta el borde superior.
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        _buildPortada(context, datos, nombre),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nombre,
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: _texto)),
              if (categoria != null && categoria.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: _kVerdeNegocio.withOpacity(_oscuro ? 0.22 : 0.13),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    categoria,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _kVerdeNegocio,
                    ),
                  ),
                ),
              ],
              if (descripcion != null && descripcion.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(descripcion,
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5, height: 1.45, color: _textoSec)),
              ],
              if (direccion != null && direccion.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.place_rounded,
                        size: 18, color: _kVerdeNegocio),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(direccion,
                          style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5, color: _textoSec)),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),

              // ---------- Gestión del dueño (solo visible para ti) ----------
              if (esDueno) ...[
                _botonContorno(
                  color: _kVerdeNegocio,
                  icono: Icons.content_cut_rounded,
                  texto: 'Editar servicios y precios',
                  onPressed: () async {
                    await mostrarServiciosNegocioSheet(context, datos);
                    if (mounted) {
                      setState(() => _future =
                          _service.obtenerNegocio(widget.idNegocio));
                    }
                  },
                ),
                const SizedBox(height: 10),
                _botonContorno(
                  color: Theme.of(context).colorScheme.error,
                  icono: Icons.delete_outline_rounded,
                  texto: 'Eliminar mi negocio',
                  onPressed: () => _confirmarEliminar(datos),
                ),
                const SizedBox(height: 10),
              ],

              // ---------- WhatsApp (acción principal) ----------
              if (whatsapp != null && whatsapp.trim().isNotEmpty) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _abrirWhatsapp(whatsapp, nombre),
                    icon: const Icon(Icons.chat_rounded, size: 20),
                    label: Text('Contactar por WhatsApp',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w800, fontSize: 15)),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // ---------- Cómo llegar | Compartir ----------
              _buildPildoraAcciones(
                nombre: nombre,
                lat: lat,
                lon: lon,
              ),

              // ---------- Horario ----------
              if (horario != null) ...[
                const SizedBox(height: 20),
                _tarjetaSeccion(
                  icono: Icons.schedule_rounded,
                  titulo: 'Horario',
                  hijo: _buildHorarioGrid(horario),
                ),
              ],

              // ---------- Lista de precios (opcional) ----------
              if (precios.isNotEmpty) ...[
                const SizedBox(height: 16),
                _tarjetaSeccion(
                  icono: Icons.receipt_long_rounded,
                  titulo: 'Precios',
                  hijo: _buildPrecios(precios),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ---------- portada ----------

  Widget _buildPortada(
      BuildContext context, Map<String, dynamic> datos, String nombre) {
    final logo = datos['logo_url'] as String?;
    final portada = datos['portada_url'] as String?;
    final top = MediaQuery.of(context).padding.top;

    return SizedBox(
      height: _kAltoPortada,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Imagen con corte diagonal.
          Positioned.fill(
            child: ClipPath(
              clipper: _CorteDiagonalClipper(),
              child: Container(
                color: _kVerdeNegocio.withOpacity(0.15),
                child: (portada != null && portada.isNotEmpty)
                    ? Image.network(
                        portada,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      )
                    : null,
              ),
            ),
          ),
          // Botones flotantes.
          Positioned(
            top: top + 8,
            left: 16,
            child: _botonFlotante(
              icono: Icons.arrow_back_rounded,
              tooltip: 'Volver',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Positioned(
            top: top + 8,
            right: 16,
            child: _botonFlotante(
              icono: Icons.ios_share_rounded,
              tooltip: 'Compartir',
              onPressed: () => _compartir(nombre),
            ),
          ),
          // Logo circular con borde verde, sobre el corte diagonal.
          Positioned(
            left: 20,
            bottom: 22,
            child: Container(
              width: 104,
              height: 104,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                shape: BoxShape.circle,
                border: Border.all(color: _kVerdeNegocio, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.18),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipOval(
                child: (logo != null && logo.isNotEmpty)
                    ? Image.network(
                        logo,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _logoPlaceholder(),
                      )
                    : _logoPlaceholder(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _botonFlotante({
    required IconData icono,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: _oscuro
            ? Colors.black.withOpacity(0.55)
            : Colors.white.withOpacity(0.92),
        shape: const CircleBorder(),
        elevation: 3,
        shadowColor: Colors.black.withOpacity(0.25),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icono,
                size: 21, color: _oscuro ? Colors.white : AppColors.ink),
          ),
        ),
      ),
    );
  }

  Widget _logoPlaceholder() => Container(
        color: _kVerdeNegocio.withOpacity(0.10),
        child: const Icon(Icons.content_cut_rounded,
            size: 34, color: _kVerdeNegocio),
      );

  // ---------- botones ----------

  Widget _botonContorno({
    required Color color,
    required IconData icono,
    required String texto,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withOpacity(0.6), width: 1.3),
          padding: const EdgeInsets.symmetric(vertical: 13),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        onPressed: onPressed,
        icon: Icon(icono, size: 19),
        label: Text(texto,
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700, fontSize: 14)),
      ),
    );
  }

  /// Píldora verde partida en dos: "Cómo llegar | Compartir". Si el
  /// negocio no tiene coordenadas, queda solo "Compartir".
  Widget _buildPildoraAcciones({
    required String nombre,
    required double? lat,
    required double? lon,
  }) {
    final tieneUbicacion = lat != null && lon != null;

    Widget accion(IconData icono, String texto, VoidCallback onTap) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icono, size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Text(texto,
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: Colors.white)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF14B8A6), _kVerdeNegocio],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: _kVerdeNegocio.withOpacity(0.32),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: IntrinsicHeight(
          child: Row(
            children: [
              if (tieneUbicacion) ...[
                accion(Icons.near_me_rounded, 'Cómo llegar',
                    () => _comoLlegar(lat, lon)),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  color: Colors.white.withOpacity(0.55),
                ),
              ],
              accion(Icons.ios_share_rounded, 'Compartir',
                  () => _compartir(nombre)),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- horario y precios ----------

  Widget _buildHorarioGrid(Map<String, dynamic> horario) {
    final hoy = DateTime.now().weekday - 1; // 0 = lunes ... 6 = domingo

    Widget celda(int i) {
      final franja = _franjaDia(horario, _kDiasClave[i]);
      final esHoy = hoy == i;
      return Expanded(
        child: Container(
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: esHoy
                ? _kVerdeNegocio.withOpacity(_oscuro ? 0.28 : 0.16)
                : (_oscuro
                    ? Colors.white.withOpacity(0.05)
                    : Colors.black.withOpacity(0.03)),
            borderRadius: BorderRadius.circular(14),
            border: esHoy
                ? Border.all(color: _kVerdeNegocio.withOpacity(0.5))
                : null,
          ),
          child: Column(
            children: [
              Text(_kDiasCorto[i],
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: esHoy ? _kVerdeNegocio : _texto,
                  )),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  franja ?? 'Cerrado',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: esHoy ? FontWeight.w700 : FontWeight.w500,
                    color: franja == null
                        ? Colors.redAccent
                        : (esHoy ? _kVerdeNegocio : _textoSec),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Primera fila: Lun-Jue (4); segunda: Vie-Dom (3), como en el mockup.
    return Column(
      children: [
        Row(children: [for (var i = 0; i < 4; i++) celda(i)]),
        Row(children: [for (var i = 4; i < 7; i++) celda(i)]),
      ],
    );
  }

  Widget _buildPrecios(List<Map<String, dynamic>> precios) {
    return Column(
      children: [
        for (var i = 0; i < precios.length; i++) ...[
          if (i > 0)
            Divider(
                height: 1,
                color: (_oscuro ? Colors.white : Colors.black)
                    .withOpacity(0.08)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    (precios[i]['item'] ?? precios[i]['nombre'] ?? '')
                        .toString(),
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 14, color: _texto),
                  ),
                ),
                Text(
                  (precios[i]['precio'] ?? precios[i]['precio_texto'] ?? '')
                      .toString(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _kVerdeNegocio,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _tarjetaSeccion({
    required IconData icono,
    required String titulo,
    required Widget hijo,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _oscuro ? Theme.of(context).colorScheme.surface : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
            color: _kVerdeNegocio.withOpacity(_oscuro ? 0.25 : 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(_oscuro ? 0.25 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icono, size: 20, color: _kVerdeNegocio),
              const SizedBox(width: 8),
              Text(titulo,
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _texto)),
            ],
          ),
          const SizedBox(height: 8),
          hijo,
        ],
      ),
    );
  }
}

/// Recorta la portada con el borde inferior en diagonal: más alto a la
/// izquierda (donde va el logo) y más bajo a la derecha.
class _CorteDiagonalClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    return Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - 12)
      ..lineTo(0, size.height * 0.68)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
