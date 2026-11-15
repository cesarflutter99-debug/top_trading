// productos_service.dart

import 'package:supabase_flutter/supabase_flutter.dart';

class ProductosService {
  final _supabase = Supabase.instance.client;

  /// Busca productos cercanos al usuario.
  /// Si se proveen [provincia] y/o [municipio], filtra los resultados
  /// para que solo traiga productos de tiendas ubicadas en ese lugar.
  ///
  /// FIX (tiendas que no aparecían en el home): antes se cortaba la lista
  /// a los 20 PRODUCTOS más cercanos (`limite = 20`). Como el home agrupa
  /// por tienda, las tiendas más cercanas con muchos productos se comían
  /// los 20 cupos y una tienda a 15 km quedaba fuera, aunque se subiera
  /// el radio. Ahora NO hay límite de tiendas (se ven todas las que
  /// caigan dentro del radio, cercanas o lejanas). Los topes son
  /// opcionales:
  ///   - [maxProductosPorTienda] (12 por defecto; null = todos): en el
  ///     home cada tienda es una tira horizontal, y el catálogo completo
  ///     está en la página de la tienda. Además evita que unas pocas
  ///     tiendas con muchos productos llenen el máximo de filas que
  ///     devuelve Supabase (1000) y dejen fuera a otras.
  ///   - [maxTiendas] (null = sin límite).
  ///   - [limite] (null = sin límite): tope total al final.
  Future<List<Map<String, dynamic>>> buscarProductosCercanos({
    required double lat,
    required double lon,
    double radioKm = 5,
    double? precioMin,
    double? precioMax,
    int? limite,
    int? maxTiendas,
    int? maxProductosPorTienda = 12,
    String? provincia,
    String? municipio,
  }) async {
    final params = {
      'lat_usuario': lat,
      'lon_usuario': lon,
      'radio_km': radioKm,
      'precio_min': precioMin,
      'precio_max': precioMax,
      'provincia': provincia,
      'municipio': municipio,
    };
    final data = await _supabase.rpc('productos_cercanos', params: params);
    final filas = List<Map<String, dynamic>>.from(data);

    final conteoPorTienda = <String, int>{};
    final resultado = <Map<String, dynamic>>[];
    for (final p in filas) {
      final idTienda = (p['id_tienda'] ?? '').toString();
      final n = conteoPorTienda[idTienda];
      if (n == null) {
        // Tienda nueva en la lista: solo entra si aún hay cupo de tiendas.
        if (maxTiendas != null && conteoPorTienda.length >= maxTiendas) {
          continue;
        }
        conteoPorTienda[idTienda] = 1;
      } else if (maxProductosPorTienda != null &&
          n >= maxProductosPorTienda) {
        continue;
      } else {
        conteoPorTienda[idTienda] = n + 1;
      }
      resultado.add(p);
    }
    return limite != null ? resultado.take(limite).toList() : resultado;
  }

  /// Retorna productos de una tienda específica.
  Future<List<Map<String, dynamic>>> productosDeTienda(String idTienda) async {
    final data = await _supabase
        .from('productos')
        .select('id_producto, nombre, precio_usd, imagen_url, cantidad_disponible, categoria')
        .eq('id_tienda', idTienda)
        .eq('estado', 'activo')
        .order('nombre');
    return List<Map<String, dynamic>>.from(data);
  }
}
