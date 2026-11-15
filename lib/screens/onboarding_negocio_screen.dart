// onboarding_negocio_screen.dart
//
// Formulario por pasos para registrar un NEGOCIO de servicios (no vende
// productos en la app): barbería, taller, joyería, consultorio...
// PageView + barra de progreso, con la identidad verde del sistema de
// anuncios.
//
// Pasos:
//   0. Datos básicos (nombre + WhatsApp)
//   1. Qué es (categoría con sugerencias + descripción)
//   2. Fotos (logo + portada opcional -> bucket 'negocios')
//   3. Horario (por día, con franja abre/cierra)
//   4. Ubicación (dirección + GPS)
//   5. Lista de precios opcional
//   6. Revisión: normas de publicación y aviso de las 72 h. Al tocar
//      "Enviar mi negocio a revisión" se crea el negocio en 'pendiente'.
//
// REGISTRAR UN NEGOCIO ES GRATIS. Solo se paga por promocionarlo en el
// feed (paquetes de anuncio, desde Mi perfil). Ya no existe el flujo de
// "evento": solo negocios.
//
// El negocio nace estado='pendiente': el admin lo aprueba (o rechaza) y
// solo entonces aparece en el mapa. Ruta: /registrar-negocio (requiere
// sesión).
//
// EDITAR Y REENVIAR: si [negocioRechazado] viene informado, los campos
// se precargan con sus datos. Al enviar se reemplaza el registro
// rechazado por uno nuevo en 'pendiente' (borrar + recrear: el dueño no
// puede cambiar `estado` por RLS). Las fotos que no se cambian se
// vuelven a subir desde la copia anterior para no depender de archivos
// que la limpieza de ImageKit podría borrar.
//
// FIX anterior conservado: la validación de datos básicos del último
// paso no depende de `_formKeyDatos.currentState!` (puede ser null en
// ciertos rebuilds); usa `_datosBasicosValidos` sobre los controllers.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show consolidateHttpClientResponseBytes, kIsWeb;
import '../core/foto_archivo.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/supabase_client.dart';
import '../services/location_service.dart';
import '../services/negocio_state_service.dart';
import '../services/negocios_service.dart';
import '../services/storage_service.dart';

const Color _kVerde = Color(0xFF0D9488);

/// Sugerencias de categoría -- el usuario puede escribir cualquier otra.
const List<String> _kSugerenciasCategoria = [
  'Barbería', 'Peluquería', 'Taller mecánico', 'Taller de celulares',
  'Joyería', 'Consultorio médico', 'Consultorio odontológico',
  'Veterinaria', 'Restaurante', 'Cafetería', 'Pizzería', 'Gimnasio',
  'Lavandería', 'Repostería', 'Fotografía', 'Otros servicios',
];

class OnboardingNegocioScreen extends StatefulWidget {
  /// Negocio RECHAZADO a corregir y reenviar (fila de `negocios`). Si es
  /// null, es un registro nuevo.
  final Map<String, dynamic>? negocioRechazado;

  const OnboardingNegocioScreen({super.key, this.negocioRechazado});

  @override
  State<OnboardingNegocioScreen> createState() =>
      _OnboardingNegocioScreenState();
}

class _OnboardingNegocioScreenState extends State<OnboardingNegocioScreen> {
  final _locationService = LocationService();
  final _negociosService = NegociosService();
  final _storageService = StorageService();
  final ImagePickerHost _pickerHost = ImagePickerHost();
  final _pageController = PageController();

  bool get _esReenvio => widget.negocioRechazado != null;

  int _paso = 0;
  static const _totalPasos = 7;

  // Paso 0
  final _formKeyDatos = GlobalKey<FormState>();
  final _nombreCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();

  // Paso 1
  final _categoriaCtrl = TextEditingController();
  final _descripcionCtrl = TextEditingController();

  // Paso 2 -- fotos nuevas elegidas + URLs de las fotos previas (solo al
  // editar y reenviar un negocio rechazado).
  File? _logoFile;
  File? _portadaFile;
  String? _logoUrlPrevia;
  String? _portadaUrlPrevia;

  // Paso 3 -- horario: día activo + franja abre/cierra
  final Map<int, bool> _diaActivo = {
    for (var i = 0; i < 7; i++) i: false,
  };
  final Map<int, TimeOfDay> _abre = {
    for (var i = 0; i < 7; i++) i: const TimeOfDay(hour: 9, minute: 0),
  };
  final Map<int, TimeOfDay> _cierra = {
    for (var i = 0; i < 7; i++) i: const TimeOfDay(hour: 17, minute: 0),
  };

  // Paso 4
  final _direccionCtrl = TextEditingController();
  double? _lat;
  double? _lon;
  bool _capturandoGps = false;

  // Paso 5
  final List<(TextEditingController, TextEditingController)> _precios = [];

  bool _guardando = false;

  static const _kClavesDias = [
    'lun', 'mar', 'mie', 'jue', 'vie', 'sab', 'dom'
  ];
  static const _kLabelsDias = [
    'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'
  ];

  @override
  void initState() {
    super.initState();
    final previo = widget.negocioRechazado;
    if (previo != null) _precargar(previo);
  }

  // ---------- precarga (editar y reenviar) ----------

  String? _textoNoVacio(Object? v) {
    final t = v?.toString().trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  void _precargar(Map<String, dynamic> n) {
    _nombreCtrl.text = n['nombre']?.toString() ?? '';
    _whatsappCtrl.text = n['whatsapp']?.toString() ?? '';
    _categoriaCtrl.text = n['categoria']?.toString() ?? '';
    _descripcionCtrl.text = n['descripcion']?.toString() ?? '';
    _direccionCtrl.text = n['direccion']?.toString() ?? '';
    _lat = (n['latitud'] as num?)?.toDouble();
    _lon = (n['longitud'] as num?)?.toDouble();
    _logoUrlPrevia = _textoNoVacio(n['logo_url']);
    _portadaUrlPrevia = _textoNoVacio(n['portada_url']);
    _precargarHorario(n['horario']);
    _precargarPrecios(n['lista_precios']);
  }

  TimeOfDay? _parseHora(Object? v) {
    final partes = v?.toString().split(':');
    if (partes == null || partes.length < 2) return null;
    final h = int.tryParse(partes[0]);
    final m = int.tryParse(partes[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  void _precargarHorario(Object? raw) {
    Map<String, dynamic>? mapa;
    if (raw is Map) {
      mapa = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.isNotEmpty) {
      try {
        final d = jsonDecode(raw);
        if (d is Map) mapa = Map<String, dynamic>.from(d);
      } catch (_) {}
    }
    if (mapa == null) return;
    for (var i = 0; i < 7; i++) {
      final dia = mapa[_kClavesDias[i]];
      if (dia is! Map) continue;
      final abre = _parseHora(dia['abre']);
      final cierra = _parseHora(dia['cierra']);
      if (dia['descanso'] == true ||
          dia['cerrado'] == true ||
          abre == null ||
          cierra == null) {
        continue;
      }
      _diaActivo[i] = true;
      _abre[i] = abre;
      _cierra[i] = cierra;
    }
  }

  void _precargarPrecios(Object? raw) {
    if (raw is! List) return;
    for (final item in raw) {
      if (item is! Map) continue;
      _precios.add((
        TextEditingController(
            text: (item['item'] ?? item['nombre'] ?? '').toString()),
        TextEditingController(
            text: (item['precio'] ?? item['precio_texto'] ?? '').toString()),
      ));
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _nombreCtrl.dispose();
    _whatsappCtrl.dispose();
    _categoriaCtrl.dispose();
    _descripcionCtrl.dispose();
    _direccionCtrl.dispose();
    for (final par in _precios) {
      par.$1.dispose();
      par.$2.dispose();
    }
    super.dispose();
  }

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String? get _horarioJson {
    if (!_diaActivo.values.any((v) => v)) return null;
    final map = <String, dynamic>{};
    for (var i = 0; i < 7; i++) {
      map[_kClavesDias[i]] = (_diaActivo[i]!)
          ? {'abre': _fmt(_abre[i]!), 'cierra': _fmt(_cierra[i]!)}
          : {'descanso': true};
    }
    return jsonEncode(map);
  }

  List<Map<String, String>>? get _preciosJson {
    final limpios = _precios
        .where((p) => p.$1.text.trim().isNotEmpty)
        .map((p) => {
              'item': p.$1.text.trim(),
              'precio': p.$2.text.trim(),
            })
        .toList();
    return limpios.isEmpty ? null : limpios;
  }

  bool get _puedeAvanzarPasoUbicacion =>
      _lat != null && _lon != null && _direccionCtrl.text.trim().isNotEmpty;

  /// FIX (bug "el botón del paquete no hace nada"): antes se llamaba
  /// a `_formKeyDatos.currentState!.validate()` desde el paso 6 --
  /// pero ese Form pertenece al paso 0, y depender de que su
  /// `currentState` esté vivo es frágil (puede llegar null en ciertos
  /// rebuilds y el `!` lanza una excepción silenciosa que nadie
  /// atrapa). Esta validación es equivalente a la del Form del paso 0
  /// pero se apoya solo en los controllers, que siempre existen sin
  /// importar en qué página del PageView estemos.
  bool get _datosBasicosValidos {
    final nombreOk = _nombreCtrl.text.trim().isNotEmpty;
    final telLimpio = _whatsappCtrl.text.replaceAll(RegExp(r'[^\d]'), '');
    return nombreOk && telLimpio.length >= 8;
  }

  void _irAPaso(int paso) {
    setState(() => _paso = paso);
    _pageController.animateToPage(
      paso,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _mostrarError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _siguiente() {
    if (_guardando) return;
    if (_paso == 0) {
      final ok = _formKeyDatos.currentState?.validate() ?? _datosBasicosValidos;
      if (!ok) return;
    }
    if (_paso == 4 && !_puedeAvanzarPasoUbicacion) {
      _mostrarError(_lat == null
          ? 'Captura la ubicación de tu negocio primero'
          : 'Escribe la dirección');
      return;
    }
    if (_paso == _totalPasos - 1) {
      _enviarARevision();
      return;
    }
    _irAPaso(_paso + 1);
  }

  void _anterior() {
    if (_paso > 0) {
      _irAPaso(_paso - 1);
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _elegirFoto({required bool esPortada}) async {
    final fuente = await elegirFuenteFoto(context);
    if (fuente == null) return;
    final file = await _pickerHost.elegirFoto(desdeCamara: fuente == ImageSource.camera);
    if (file == null) return;
    setState(() {
      if (esPortada) {
        _portadaFile = file;
      } else {
        _logoFile = file;
      }
    });
  }

  Future<void> _capturarUbicacion() async {
    setState(() => _capturandoGps = true);
    try {
      final pos = await _locationService.obtenerUbicacionActual();
      setState(() {
        _lat = pos.latitude;
        _lon = pos.longitude;
      });
    } catch (e) {
      if (mounted) _mostrarError('No se pudo obtener tu ubicación: $e');
    } finally {
      if (mounted) setState(() => _capturandoGps = false);
    }
  }

  // ---------------- envío a revisión ----------------

  /// Baja una foto previa a un archivo temporal para volver a subirla.
  Future<File?> _descargarImagen(String url) async {
    // WEB: no hay HttpClient ni archivos temporales -> devuelve null y
    // _resolverImagen reutiliza la URL previa (igual que si fallara la descarga).
    if (kIsWeb) return null;
    final cliente = HttpClient();
    try {
      final req = await cliente
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return null;
      final bytes = await consolidateHttpClientResponseBytes(resp);
      final archivo = File(
          '${Directory.systemTemp.path}/negocio_${DateTime.now().microsecondsSinceEpoch}.jpg');
      await archivo.writeAsBytes(bytes);
      return archivo;
    } catch (_) {
      return null;
    } finally {
      cliente.close(force: true);
    }
  }

  /// Devuelve la URL a guardar para una foto: la nueva (se sube), la
  /// previa (se vuelve a subir desde una copia) o null. Si no se pudo
  /// copiar la previa, se reutiliza su URL y se marca [_reusoUrlPrevia].
  bool _reusoUrlPrevia = false;

  Future<String?> _resolverImagen({
    required File? nueva,
    required String? urlPrevia,
    required Future<String?> Function(File archivo) subir,
  }) async {
    if (nueva != null) return subir(nueva);
    if (urlPrevia == null) return null;
    final copia = await _descargarImagen(urlPrevia);
    if (copia == null) {
      _reusoUrlPrevia = true;
      return urlPrevia;
    }
    try {
      return await subir(copia);
    } catch (_) {
      _reusoUrlPrevia = true;
      return urlPrevia;
    } finally {
      try {
        await copia.delete();
      } catch (_) {}
    }
  }

  /// Sube las fotos, reemplaza el negocio rechazado (si lo hay) e inserta
  /// la fila nueva en 'pendiente'. Devuelve el id_negocio creado.
  Future<String> _crearNegocio() async {
    // ANTI-DUPLICADOS: re-consultamos el estado real justo antes de
    // insertar (una pestaña vieja o un deep link podría llegar acá). Solo
    // se admite un negocio previo si está RECHAZADO: ese se reemplaza.
    await NegocioStateService.instance.refrescar();
    final actual = NegocioStateService.instance.miNegocio;
    if (actual != null && actual['estado'] != 'rechazado') {
      throw Exception('Ya tienes un negocio registrado -- espera su '
          'revisión o contáctanos por WhatsApp.');
    }

    final uid = supabase.auth.currentUser!.id;

    _reusoUrlPrevia = false;
    final logoUrl = await _resolverImagen(
      nueva: _logoFile,
      urlPrevia: _logoUrlPrevia,
      subir: (f) => _storageService.subirLogoNegocio(archivo: f, uid: uid),
    );
    final portadaUrl = await _resolverImagen(
      nueva: _portadaFile,
      urlPrevia: _portadaUrlPrevia,
      subir: (f) => _storageService.subirPortadaNegocio(archivo: f, uid: uid),
    );

    // Reemplazo del rechazado: se borra la fila SIN tocar sus archivos
    // (si hubo que reutilizar URLs, siguen siendo válidas).
    final idPrevio = actual?['id_negocio'] as String?;
    if (idPrevio != null) {
      await _negociosService.eliminarNegocio(idPrevio, borrarArchivos: false);
    }

    final idNegocio = await _negociosService.crearNegocio(
      nombre: _nombreCtrl.text.trim(),
      whatsapp: _whatsappCtrl.text.trim(),
      lat: _lat!,
      lon: _lon!,
      categoria: _categoriaCtrl.text.trim(),
      descripcion: _descripcionCtrl.text.trim(),
      logoUrl: logoUrl,
      portadaUrl: portadaUrl,
      direccion: _direccionCtrl.text.trim(),
      horario: _horarioJson,
      listaPrecios: _preciosJson,
    );

    // Limpieza (best effort) de las fotos del registro anterior, solo si
    // las volvimos a subir y no dependemos de sus URLs.
    if (idPrevio != null && !_reusoUrlPrevia) {
      try {
        await _storageService.borrarArchivosDeNegocio(idPrevio);
      } catch (_) {}
    }

    // Refresco global ANTES de salir: Mi Perfil y el banner del feed se
    // enteran al instante.
    await NegocioStateService.instance.refrescar();
    return idNegocio;
  }

  Future<void> _enviarARevision() async {
    if (_guardando) return;
    if (!_datosBasicosValidos) {
      _irAPaso(0);
      _mostrarError('Completa los datos del negocio primero');
      return;
    }
    if (!_puedeAvanzarPasoUbicacion) {
      _irAPaso(4);
      _mostrarError('Completa la ubicación primero');
      return;
    }

    setState(() => _guardando = true);
    try {
      await _crearNegocio();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tu negocio quedó en revisión ✅')));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        _mostrarError('No se pudo enviar el negocio: '
            '${e.toString().replaceFirst('Exception: ', '')}');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fondo = theme.scaffoldBackgroundColor;
    final bordeSutil = theme.dividerColor;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: fondo,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _guardando ? null : _anterior,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        _esReenvio ? 'Editar y reenviar' : 'Registrar negocio',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                          color: theme.textTheme.bodyLarge?.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 40),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: List.generate(_totalPasos, (i) {
                    final activo = i <= _paso;
                    return Expanded(
                      child: Container(
                        margin:
                            EdgeInsets.only(right: i < _totalPasos - 1 ? 6 : 0),
                        height: 4,
                        decoration: BoxDecoration(
                          color: activo ? _kVerde : bordeSutil,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Paso ${_paso + 1} de $_totalPasos · ${_tituloPaso(_paso)}',
                    style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: theme.textTheme.bodySmall?.color ??
                            theme.colorScheme.onSurface.withOpacity(0.6)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _pasoDatos(theme),
                    _pasoQueEs(theme),
                    _pasoFotos(theme),
                    _pasoHorario(theme),
                    _pasoUbicacion(theme),
                    _pasoPrecios(theme),
                    _pasoRevision(theme),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: SizedBox(
                  height: 52,
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _kVerde,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _guardando ? null : _siguiente,
                    child: _guardando
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : Text(
                            _paso < _totalPasos - 1
                                ? 'Siguiente'
                                : 'Enviar mi negocio a revisión',
                            style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600, fontSize: 16),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _tituloPaso(int i) {
    switch (i) {
      case 0:
        return 'Datos básicos';
      case 1:
        return 'Qué es tu negocio';
      case 2:
        return 'Fotos';
      case 3:
        return 'Horario';
      case 4:
        return 'Ubicación';
      case 5:
        return 'Precios';
      default:
        return 'Revisión';
    }
  }

  Widget _tituloPasoTexto(ThemeData theme, String titulo, String subtitulo) {
    final textoSecundario = theme.textTheme.bodySmall?.color ??
        theme.colorScheme.onSurface.withOpacity(0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo,
            style: GoogleFonts.inter(
                fontWeight: FontWeight.w800,
                fontSize: 20,
                color: theme.textTheme.bodyLarge?.color)),
        const SizedBox(height: 4),
        Text(subtitulo,
            style: GoogleFonts.inter(color: textoSecundario, height: 1.4)),
      ],
    );
  }

  InputDecoration _decoracionCampo({
    required ThemeData theme,
    required String hint,
    required IconData icon,
  }) {
    final esOscuro = theme.brightness == Brightness.dark;
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.inter(
          color: theme.textTheme.bodySmall?.color ??
              theme.colorScheme.onSurface.withOpacity(0.5)),
      prefixIcon: Icon(icon, size: 20, color: theme.iconTheme.color),
      filled: true,
      fillColor: esOscuro ? theme.colorScheme.surface : const Color(0xFFF3F4F6),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
    );
  }

  Widget _campoTexto({
    required ThemeData theme,
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType? keyboardType,
    String? helper,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    final textoSecundario = theme.textTheme.bodySmall?.color ??
        theme.colorScheme.onSurface.withOpacity(0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label,
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: theme.textTheme.bodyLarge?.color)),
            const SizedBox(width: 4),
            if (validator != null)
              Text('*',
                  style: GoogleFonts.inter(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          maxLines: maxLines,
          validator: validator,
          onChanged: (_) => setState(() {}),
          style: GoogleFonts.inter(color: theme.textTheme.bodyLarge?.color),
          decoration: _decoracionCampo(theme: theme, hint: hint, icon: icon),
        ),
        if (helper != null) ...[
          const SizedBox(height: 4),
          Text(helper,
              style: GoogleFonts.inter(fontSize: 12, color: textoSecundario)),
        ],
      ],
    );
  }

  // ---------------- PASO 0: datos ----------------

  Widget _pasoDatos(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _formKeyDatos,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _tituloPasoTexto(
              theme,
              'Cuéntanos de tu negocio',
              'Lo esencial para que los clientes te contacten.',
            ),
            const SizedBox(height: 20),
            _campoTexto(
              theme: theme,
              controller: _nombreCtrl,
              label: 'Nombre del negocio',
              hint: 'Ej: Barbería El Estilo',
              icon: Icons.storefront_outlined,
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Requerido' : null,
            ),
            const SizedBox(height: 16),
            _campoTexto(
              theme: theme,
              controller: _whatsappCtrl,
              label: 'WhatsApp del negocio',
              hint: 'Ej: 5351234567',
              icon: Icons.chat_outlined,
              keyboardType: TextInputType.phone,
              helper:
                  'Sin espacios ni guiones -- los interesados te escribirán aquí',
              validator: (v) {
                final limpio = (v ?? '').replaceAll(RegExp(r'[^\d]'), '');
                if (limpio.length < 8) return 'Número no válido';
                return null;
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- PASO 1: qué es ----------------

  Widget _pasoQueEs(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tituloPasoTexto(
            theme,
            '¿A qué te dedicas?',
            'Escribe qué es tu negocio o elige una sugerencia.',
          ),
          const SizedBox(height: 20),
          Autocomplete<String>(
            optionsBuilder: (value) {
              final q = value.text.trim().toLowerCase();
              if (q.isEmpty) return _kSugerenciasCategoria.take(6);
              return _kSugerenciasCategoria.where((c) =>
                  c.toLowerCase().contains(q));
            },
            fieldViewBuilder: (context, ctrl, focus, onSubmit) {
              // El controller externo manda: sincronizamos ida y vuelta.
              if (ctrl.text != _categoriaCtrl.text &&
                  _categoriaCtrl.text.isNotEmpty) {
                ctrl.text = _categoriaCtrl.text;
              }
              ctrl.addListener(() {
                if (_categoriaCtrl.text != ctrl.text) {
                  _categoriaCtrl.text = ctrl.text;
                }
              });
              return TextField(
                controller: ctrl,
                focusNode: focus,
                onSubmitted: (_) => onSubmit(),
                style: GoogleFonts.inter(
                    color: theme.textTheme.bodyLarge?.color),
                decoration: _decoracionCampo(
                  theme: theme,
                  hint: 'Ej: Barbería, taller, joyería...',
                  icon: Icons.category_outlined,
                ),
              );
            },
            optionsViewBuilder: (context, onSelected, options) => Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 3,
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320),
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: options
                        .map((o) => ListTile(
                              dense: true,
                              title: Text(o,
                                  style: GoogleFonts.inter(fontSize: 13.5)),
                              onTap: () {
                                _categoriaCtrl.text = o;
                                onSelected(o);
                              },
                            ))
                        .toList(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _campoTexto(
            theme: theme,
            controller: _descripcionCtrl,
            label: 'Descripción',
            hint: 'Cuenta qué ofreces, tu estilo, lo que te hace distinto...',
            icon: Icons.notes_rounded,
            maxLines: 4,
          ),
        ],
      ),
    );
  }

  // ---------------- PASO 2: fotos ----------------

  Widget _pasoFotos(ThemeData theme) {
    final textoSecundario = theme.textTheme.bodySmall?.color ??
        theme.colorScheme.onSurface.withOpacity(0.6);

    Widget preview(File? file, String? url, IconData icono, Color color) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 110,
          height: 110,
          color: color.withOpacity(0.08),
          child: file != null
              ? imagenArchivo(file, fit: BoxFit.cover)
              : (url != null
                  ? Image.network(
                      url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          Icon(icono, size: 34, color: color),
                    )
                  : Icon(icono, size: 34, color: color)),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tituloPasoTexto(theme, 'Una buena foto vende solo',
              'Logo obligatorio para el perfil; portada opcional.'),
          const SizedBox(height: 20),
          Text('LOGO *',
              style: GoogleFonts.inter(
                  fontSize: 11.5, fontWeight: FontWeight.w700,
                  color: textoSecundario)),
          const SizedBox(height: 8),
          Row(
            children: [
              preview(_logoFile, _logoUrlPrevia, Icons.content_cut_rounded, _kVerde),
              const SizedBox(width: 16),
              OutlinedButton.icon(
                onPressed: () => _elegirFoto(esPortada: false),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text((_logoFile == null && _logoUrlPrevia == null)
                    ? 'Elegir logo'
                    : 'Cambiar'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text('PORTADA (opcional)',
              style: GoogleFonts.inter(
                  fontSize: 11.5, fontWeight: FontWeight.w700,
                  color: textoSecundario)),
          const SizedBox(height: 8),
          Row(
            children: [
              preview(_portadaFile, _portadaUrlPrevia, Icons.wallpaper_rounded, _kVerde),
              const SizedBox(width: 16),
              OutlinedButton.icon(
                onPressed: () => _elegirFoto(esPortada: true),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text((_portadaFile == null && _portadaUrlPrevia == null)
                    ? 'Elegir'
                    : 'Cambiar'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------- PASO 3: horario ----------------

  Future<TimeOfDay?> _elegirHora(BuildContext context, TimeOfDay inicial) =>
      showTimePicker(
        context: context,
        initialTime: inicial,
        builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(colorScheme: Theme.of(context)
              .colorScheme.copyWith(primary: _kVerde)),
          child: child!,
        ),
      );

  Widget _pasoHorario(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tituloPasoTexto(theme, 'Tu horario de atención',
              'Activa los días que abres y ajusta las horas.'),
          const SizedBox(height: 12),
          ...List.generate(7, (i) {
            final activo = _diaActivo[i]!;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: activo
                        ? _kVerde.withOpacity(0.5)
                        : theme.dividerColor),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    dense: true,
                    activeColor: _kVerde,
                    title: Text(_kLabelsDias[i],
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600, fontSize: 14)),
                    value: activo,
                    onChanged: (v) => setState(() => _diaActivo[i] = v),
                  ),
                  if (activo)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Row(
                        children: [
                          _botonHora(theme, 'Abre', _abre[i]!, (t) {
                            setState(() => _abre[i] = t);
                          }),
                          const SizedBox(width: 12),
                          _botonHora(theme, 'Cierra', _cierra[i]!, (t) {
                            setState(() => _cierra[i] = t);
                          }),
                        ],
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _botonHora(ThemeData theme, String label, TimeOfDay valor,
      ValueChanged<TimeOfDay> onPick) {
    final textoSecundario = theme.textTheme.bodySmall?.color ??
        theme.colorScheme.onSurface.withOpacity(0.6);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final t = await _elegirHora(context, valor);
          if (t != null) onPick(t);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: _kVerde.withOpacity(0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _kVerde.withOpacity(0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: GoogleFonts.inter(
                      fontSize: 10.5, color: textoSecundario)),
              Row(
                children: [
                  Text(_fmt(valor),
                      style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700, fontSize: 14)),
                  const Spacer(),
                  const Icon(Icons.edit_rounded, size: 13, color: _kVerde),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- PASO 4: ubicación ----------------

  Widget _pasoUbicacion(ThemeData theme) {
    final textoSecundario = theme.textTheme.bodySmall?.color ??
        theme.colorScheme.onSurface.withOpacity(0.6);
    final campoBg = theme.colorScheme.surfaceContainerHighest
        .withOpacity(theme.brightness == Brightness.dark ? 0.4 : 1);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tituloPasoTexto(theme, '¿Dónde estás?',
              'Dirección legible y punto exacto en el GPS.'),
          const SizedBox(height: 20),
          _campoTexto(
            theme: theme,
            controller: _direccionCtrl,
            label: 'Dirección',
            hint: 'Ej: Calle 23 #456 entre L y M, Vedado',
            icon: Icons.place_outlined,
          ),
          const SizedBox(height: 20),
          Text('Ubicación GPS *',
              style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: theme.textTheme.bodyLarge?.color)),
          const SizedBox(height: 4),
          Text('Marca el punto exacto de tu local.',
              style: GoogleFonts.inter(color: textoSecundario)),
          const SizedBox(height: 12),
          Container(
            height: 150,
            decoration: BoxDecoration(
              color: campoBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.dividerColor),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  _lat != null
                      ? Icons.location_on_rounded
                      : Icons.map_outlined,
                  size: 44,
                  color: _lat != null ? _kVerde : textoSecundario.withOpacity(0.5),
                ),
                Positioned(
                  right: 14,
                  bottom: 14,
                  child: Material(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    elevation: 1,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _capturandoGps ? null : _capturarUbicacion,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: _capturandoGps
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Icon(Icons.my_location_rounded,
                                color: _kVerde, size: 18),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_lat != null) ...[
            const SizedBox(height: 10),
            Text('${_lat!.toStringAsFixed(5)}, ${_lon!.toStringAsFixed(5)}',
                style: GoogleFonts.inter(fontSize: 12, color: textoSecundario)),
          ],
        ],
      ),
    );
  }

  // ---------------- PASO 5: precios ----------------

  Widget _pasoPrecios(ThemeData theme) {
    final textoSecundario = theme.textTheme.bodySmall?.color ??
        theme.colorScheme.onSurface.withOpacity(0.6);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tituloPasoTexto(theme, 'Lista de precios',
              'Opcional -- ayuda a tus clientes a decidir antes de escribirte.'),
          const SizedBox(height: 20),
          ..._precios.asMap().entries.map((entry) {
            final idx = entry.key;
            final par = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: par.$1,
                      style: GoogleFonts.inter(
                          color: theme.textTheme.bodyLarge?.color),
                      decoration: _decoracionCampo(
                          theme: theme,
                          hint: 'Servicio (ej: Corte)',
                          icon: Icons.spa_outlined),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: par.$2,
                      style: GoogleFonts.inter(
                          color: theme.textTheme.bodyLarge?.color),
                      decoration: _decoracionCampo(
                          theme: theme,
                          hint: '\$ Precio',
                          icon: Icons.attach_money_rounded),
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      setState(() {
                        par.$1.dispose();
                        par.$2.dispose();
                        _precios.removeAt(idx);
                      });
                    },
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: Colors.redAccent),
                  ),
                ],
              ),
            );
          }),
          TextButton.icon(
            onPressed: () => setState(() => _precios.add((
                  TextEditingController(),
                  TextEditingController(),
                ))),
            icon: const Icon(Icons.add_circle_outline_rounded,
                color: _kVerde),
            label: Text('Agregar servicio',
                style: GoogleFonts.inter(
                    color: _kVerde, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _kVerde.withOpacity(0.07),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kVerde.withOpacity(0.25)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline_rounded,
                    color: _kVerde, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Último paso: revisión. Registrar tu negocio es gratis; '
                    'queda en revisión hasta que el admin lo apruebe.',
                    style: GoogleFonts.inter(
                        fontSize: 12.5, color: textoSecundario, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
  // ---------------- PASO 6: revisión ----------------

  Widget _pasoRevision(ThemeData theme) {
    final textoSecundario = theme.textTheme.bodySmall?.color ??
        theme.colorScheme.onSurface.withOpacity(0.6);
    final textoPrincipal = theme.textTheme.bodyLarge?.color;

    Widget tarjeta({
      required IconData icono,
      required String titulo,
      required Widget hijo,
    }) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _kVerde.withOpacity(theme.brightness == Brightness.dark
              ? 0.10
              : 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kVerde.withOpacity(0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _kVerde.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icono, size: 18, color: _kVerde),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(titulo,
                      style: GoogleFonts.inter(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          color: textoPrincipal)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            hijo,
          ],
        ),
      );
    }

    Widget norma(IconData icono, String titulo, String detalle) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icono, size: 18, color: _kVerde),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                        text: '$titulo. ',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            color: textoPrincipal)),
                    TextSpan(
                        text: detalle,
                        style: GoogleFonts.inter(
                            fontSize: 12.5, color: textoSecundario)),
                  ],
                ),
                style: const TextStyle(height: 1.4),
              ),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tituloPasoTexto(
              theme,
              'Revisa y envía',
              'Antes de enviar, esto es lo que debes saber de la revisión.'),
          const SizedBox(height: 18),
          tarjeta(
            icono: Icons.schedule_rounded,
            titulo: 'Revisión en un máximo de 72 horas',
            hijo: Text(
              'Nuestro equipo revisará tu negocio y te avisaremos con una '
              'notificación si fue aprobado o rechazado. Si se rechaza, '
              'verás el motivo y podrás corregirlo y reenviarlo.',
              style: GoogleFonts.inter(
                  fontSize: 12.5, color: textoSecundario, height: 1.45),
            ),
          ),
          tarjeta(
            icono: Icons.verified_user_outlined,
            titulo: 'Normas de publicación',
            hijo: Column(
              children: [
                norma(Icons.lock_outline_rounded, 'Privacidad',
                    'No publiques datos personales de otras personas sin su permiso.'),
                norma(Icons.shield_outlined, 'Seguridad',
                    'Nada que engañe, estafe o ponga en riesgo a los usuarios.'),
                norma(Icons.chat_bubble_outline_rounded, 'Lenguaje respetuoso',
                    'Sin insultos, ofensas ni contenido inapropiado en textos o fotos.'),
                norma(Icons.gavel_rounded, 'Negocios lícitos',
                    'Solo actividades legales. Los negocios ilícitos se rechazan.'),
              ],
            ),
          ),
          tarjeta(
            icono: Icons.card_giftcard_rounded,
            titulo: 'Registrarte es gratis',
            hijo: Text(
              'Al aprobarse, tu negocio aparece en el mapa de Al Lado. Si '
              'quieres llegar a más gente, podrás elegir un paquete de '
              'ranuras desde Mi perfil para salir también en el feed.',
              style: GoogleFonts.inter(
                  fontSize: 12.5, color: textoSecundario, height: 1.45),
            ),
          ),
          Text(
            'Al enviar tu negocio aceptas estas normas.',
            style: GoogleFonts.inter(fontSize: 12, color: textoSecundario),
          ),
        ],
      ),
    );
  }
}

/// Envoltura mínima sobre ImagePicker para no importar el paquete en
/// todo el archivo y mantener este screen enfocado en UI.
class ImagePickerHost {
  final StorageService _storage = StorageService();

  Future<File?> elegirFoto({bool desdeCamara = false}) =>
      _storage.elegirFoto(desdeCamara: desdeCamara);
}