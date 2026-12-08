// catalogo_filtros.dart
//
// Piezas VISUALES compartidas por «Mi tienda» (panel_vendedor_screen.dart)
// y la vista de tienda del comprador (store_screen_flow.dart):
//   - BuscadorCatalogo          -> caja de búsqueda compacta
//   - BarraCategoriasCatalogo   -> «Todos» + categorías reales de la tienda
//   - BotonVerMasProductos      -> botón «Ver más productos»
//   - categoriasDeProductos()   -> categorías que SÍ tienen productos
//   - filtrarCatalogo()         -> filtro local (categoría + nombre)
//
// No hace consultas, no toca Supabase ni modelos: trabaja solo sobre la
// lista de productos que cada pantalla YA tiene cargada en memoria.

import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/tiendas_service.dart' show kCategoriasTienda;

// ---------------------------------------------------------------------
// Lógica de presentación (pura)
// ---------------------------------------------------------------------

const String _conTilde = 'áàäâãéèëêíìïîóòöôõúùüûñ';
const String _sinTilde = 'aaaaaeeeeiiiiooooouuuun';

/// Minúsculas, sin tildes y sin espacios sobrantes. Sirve para comparar
/// categorías y para buscar sin que importen mayúsculas ni acentos.
String normalizarTexto(String s) {
  final b = StringBuffer();
  for (final r in s.trim().toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = _conTilde.indexOf(c);
    b.write(i >= 0 ? _sinTilde[i] : c);
  }
  return b.toString();
}

class CategoriaCatalogo {
  /// Clave normalizada (se usa para comparar y filtrar).
  final String clave;

  /// Texto tal como lo escribió el vendedor (se muestra en el chip).
  final String etiqueta;
  const CategoriaCatalogo(this.clave, this.etiqueta);
}

/// Categorías que realmente usan los productos recibidos. Ignora los
/// productos sin categoría y NO usa la lista global: una categoría solo
/// aparece si hay al menos un producto en ella.
List<CategoriaCatalogo> categoriasDeProductos(
    List<Map<String, dynamic>> productos) {
  final porClave = <String, String>{};
  for (final p in productos) {
    final raw = (p['categoria'] as String?)?.trim() ?? '';
    if (raw.isEmpty) continue;
    porClave.putIfAbsent(normalizarTexto(raw), () => raw);
  }
  // Orden estable: primero como en la lista oficial de categorías, y las
  // que no estén en ella (datos antiguos) al final, por orden alfabético.
  final orden = <String, int>{
    for (int i = 0; i < kCategoriasTienda.length; i++)
      normalizarTexto(kCategoriasTienda[i]): i,
  };
  final lista = porClave.entries
      .map((e) => CategoriaCatalogo(e.key, e.value))
      .toList()
    ..sort((a, b) {
      final ia = orden[a.clave] ?? 1000;
      final ib = orden[b.clave] ?? 1000;
      if (ia != ib) return ia.compareTo(ib);
      return a.clave.compareTo(b.clave);
    });
  return lista;
}

/// Filtra la lista en memoria por categoría (clave normalizada, null =
/// «Todos») y por texto en el nombre del producto.
List<Map<String, dynamic>> filtrarCatalogo(
  List<Map<String, dynamic>> productos, {
  String? categoriaClave,
  String busqueda = '',
}) {
  final q = normalizarTexto(busqueda);
  return productos.where((p) {
    if (categoriaClave != null) {
      final c = normalizarTexto((p['categoria'] as String?) ?? '');
      if (c != categoriaClave) return false;
    }
    if (q.isNotEmpty) {
      final nombre = normalizarTexto((p['nombre'] ?? '').toString());
      if (!nombre.contains(q)) return false;
    }
    return true;
  }).toList();
}

// ---------------------------------------------------------------------
// Layout responsive (celular y web)
// ---------------------------------------------------------------------

/// Ancho máximo del contenido en pantallas anchas (web / tablet), para
/// que nada se estire a todo el monitor.
const double kAnchoMaxContenido = 1000;

/// Cuadrícula del catálogo: 2 columnas en celular, 3 y 4 en pantallas
/// anchas. Separación generosa para que se vea el efecto flotante.
SliverGridDelegate delegadoGridCatalogo(double anchoDisponible,
    {required double ratioMovil}) {
  final cols = anchoDisponible < 640 ? 2 : (anchoDisponible < 900 ? 3 : 4);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: cols,
    mainAxisSpacing: 14,
    crossAxisSpacing: 14,
    childAspectRatio: cols == 2 ? ratioMovil : ratioMovil + 0.06,
  );
}

// ---------------------------------------------------------------------
// Widgets
// ---------------------------------------------------------------------

class BuscadorCatalogo extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  const BuscadorCatalogo({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    final secundario =
        esOscuro ? const Color(0xFFA8A29E) : Colors.black54;
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: esOscuro ? const Color(0xFF1E1E1E) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
            color: esOscuro
                ? Colors.white.withOpacity(0.10)
                : Colors.black.withOpacity(0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(esOscuro ? 0.25 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: GoogleFonts.inter(fontSize: 14),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: GoogleFonts.inter(fontSize: 14, color: secundario),
          prefixIcon: Icon(Icons.search_rounded, size: 22, color: secundario),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  icon: Icon(Icons.close_rounded, size: 18, color: secundario),
                  tooltip: 'Borrar búsqueda',
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }
}

class BarraCategoriasCatalogo extends StatelessWidget {
  final List<CategoriaCatalogo> categorias;

  /// Clave de la categoría elegida; null = «Todos».
  final String? seleccionada;
  final ValueChanged<String?> onSeleccion;

  const BarraCategoriasCatalogo({
    super.key,
    required this.categorias,
    required this.seleccionada,
    required this.onSeleccion,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final esOscuro = Theme.of(context).brightness == Brightness.dark;

    Widget chip(String texto, bool activo, VoidCallback onTap) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: activo
                ? primary.withOpacity(esOscuro ? 0.28 : 0.14)
                : (esOscuro ? const Color(0xFF1E1E1E) : Colors.white),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: activo
                  ? primary
                  : (esOscuro
                      ? Colors.white.withOpacity(0.12)
                      : Colors.black.withOpacity(0.08)),
              width: activo ? 1.4 : 1,
            ),
          ),
          child: Text(
            texto,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: activo ? FontWeight.w800 : FontWeight.w600,
              color: activo
                  ? primary
                  : (esOscuro ? const Color(0xFFF5F5F4) : Colors.black87),
            ),
          ),
        ),
        ),
      );
    }

    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categorias.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i == 0) {
            return chip('Todos', seleccionada == null, () => onSeleccion(null));
          }
          final c = categorias[i - 1];
          return chip(c.etiqueta, seleccionada == c.clave,
              () => onSeleccion(c.clave));
        },
      ),
    );
  }
}

class BotonVerMasProductos extends StatelessWidget {
  final VoidCallback onPressed;
  const BotonVerMasProductos({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
      width: double.infinity,
      height: 46,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: primary.withOpacity(0.10),
          foregroundColor: primary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(23),
            side: BorderSide(color: primary.withOpacity(0.25)),
          ),
          textStyle:
              GoogleFonts.inter(fontSize: 14.5, fontWeight: FontWeight.w700),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Ver más productos'),
            SizedBox(width: 6),
            Icon(Icons.keyboard_arrow_down_rounded, size: 22),
          ],
        ),
      ),
        ),
      ),
    );
  }
}

/// Tarjeta «vidrio flotante»: fondo translúcido con leve desenfoque,
/// borde claro y sombra suave. Misma familia visual que la tarjeta de
/// «Plan actual».
class TarjetaVidrio extends StatelessWidget {
  final Widget child;
  final double radius;

  /// Resalta el borde con el color principal (producto destacado).
  final bool resaltada;

  const TarjetaVidrio({
    super.key,
    required this.child,
    this.radius = 18,
    this.resaltada = false,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);
    final base = esOscuro ? const Color(0xFF1E1E1E) : Colors.white;
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          BoxShadow(
            color: primary.withOpacity(esOscuro ? 0.22 : 0.14),
            blurRadius: 20,
            spreadRadius: -2,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withOpacity(esOscuro ? 0.30 : 0.05),
            blurRadius: 5,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  base.withOpacity(esOscuro ? 0.82 : 0.88),
                  Color.alphaBlend(primary.withOpacity(esOscuro ? 0.10 : 0.05),
                      base.withOpacity(esOscuro ? 0.72 : 0.70)),
                ],
              ),
              border: Border.all(
                color: resaltada
                    ? primary
                    : (esOscuro
                        ? Colors.white.withOpacity(0.12)
                        : Colors.white.withOpacity(0.85)),
                width: resaltada ? 2 : 1.2,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Fondo suave de manchas de color muy tenues detrás del catálogo. Es lo
/// que hace visible el desenfoque de las tarjetas de vidrio.
class FondoVidrioCatalogo extends StatelessWidget {
  final Widget child;
  const FondoVidrioCatalogo({super.key, required this.child});

  Widget _mancha(Color color, double tam, double opacidad) {
    return IgnorePointer(
      child: Container(
        width: tam,
        height: tam,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [
            color.withOpacity(opacidad),
            color.withOpacity(0),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    final o = esOscuro ? 0.16 : 0.20;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(top: 60, left: -90, child: _mancha(primary, 280, o)),
        Positioned(
            bottom: 40,
            right: -90,
            child: _mancha(const Color(0xFF2DD4BF), 300, o)),
        child,
      ],
    );
  }
}
