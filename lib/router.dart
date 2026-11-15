// router.dart
//
// Configuración única de GoRouter para toda la app.
//
// FIX DE NAVEGACIÓN (2026-08): el flujo crear-tienda -> pago-plan ->
// mi-tienda usaba context.go() en cada salto. go() reemplaza TODO el
// stack de navegación (no apila, como push()) -- el resultado era que
// al llegar al final del flujo no quedaba ningún historial dentro de
// la app, y el botón/gesto "atrás" del sistema terminaba cerrando la
// app en vez de navegar hacia atrás. Los cambios de esta vuelta:
//   1. OnboardingTiendaScreen ahora debe hacer
//      context.push('/pago-plan', extra: ...) en vez de
//      context.go(...) -- así queda /crear-tienda debajo en el stack
//      (ese cambio va en onboarding_tienda_screen.dart, un archivo
//      aparte -- ver mensaje de chat).
//   2. El botón "atrás" del AppBar de _PagoPlanScreen ahora usa
//      context.pop() si hay algo para hacer pop, y solo cae a
//      context.go('/home') como último recurso si no lo hay.
//   3. Al completar el pago (onSolicitudCreada), en vez de aterrizar
//      en una ruta suelta ('/vendedor/mi-tienda', sin shell ni
//      PopScope), ahora se manda a '/home' -- el shell principal, que
//      ya carga la tienda del usuario sola (MainShellScreen._cargarMiTienda)
//      y sí maneja correctamente el botón atrás (ver PopScope en
//      main_shell_screen.dart: te lleva a la pestaña Inicio, y recién
//      ahí pregunta si quieres salir).
//
// Rutas registradas:
//   '/'                     WelcomeScreen (pantalla de entrada; el botón
//                            "Continuar con Google" autentica directo
//                            desde ahí -- ya no existe LoginScreen)
//   '/home'                 MainShellScreen (destino post-login -- shell
//                            con menú inferior: Inicio/Mapa/Perfil)
//   '/mapa'                 MapaTiendasScreen (también accesible como
//                            pestaña del shell; ruta aparte para el
//                            ítem del Drawer y deep links)
//   '/tienda/:idTienda'     StoreScreen (?producto= para resaltar uno)
//   '/carrito/:idTienda'    CartScreen
//   '/crear-tienda'         OnboardingTiendaScreen ("Hacerte vendedor")
//   '/gestionar-tienda'     GestionarTiendaScreen (recibe extra: Map tienda)
//   '/gestionar-planes'     GestionarPlanesScreen (recibe extra: Map tienda;
//                            usado por "Hacerte premium" desde Home)
//   '/mi-tienda'            PanelVendedorScreen (recibe extra: Map tienda)
//   '/afiliados/registro'   AfiliadoRegistroScreen (primera vez)
//   '/afiliados/perfil'     AfiliadoPerfilScreen (ya es afiliado --
//                            saldo, historial, editar datos, retiro)

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'core/supabase_client.dart';
import 'screens/welcome_screen.dart';
import 'screens/main_shell_screen.dart';
import 'screens/mapa_tiendas_screen.dart';
import 'screens/store_screen_flow.dart';
import 'screens/cart_screen.dart';
import 'screens/onboarding_tienda_screen.dart';
import 'screens/onboarding_negocio_screen.dart';
import 'screens/gestionar_tienda_screen.dart';
import 'screens/panel_vendedor_screen.dart';
import 'screens/gestionar_planes_screen.dart';
import 'screens/gestionar_ventas_screen.dart';
import 'screens/valorar_pedido_screen.dart';
import 'screens/afiliado_registro_screen.dart';
import 'screens/afiliado_dashboard_screen.dart';
import 'screens/afiliado_perfil_screen.dart';
import 'screens/comprador_dashboard_screen.dart';
import 'screens/mi_perfil_screen.dart';
import 'screens/vendedor_dashboard_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/mis_pedidos_screen.dart';
import 'screens/negocio_screen.dart';
import 'screens/standalone_anuncio_screen.dart';
import 'screens/anuncios_social_screen.dart';
import 'screens/gestionar_anuncio_screen.dart';
import 'screens/assistant_screen.dart';
import 'screens/onboarding_slides_screen.dart';
import 'widgets/modal_pago_plan.dart';
import 'services/tiendas_service.dart';
import 'services/onboarding_service.dart';
import 'services/anuncios_service.dart';
import 'services/anuncio_likes_service.dart';

class _AuthChangeNotifier extends ChangeNotifier {
  _AuthChangeNotifier() {
    supabase.auth.onAuthStateChange.listen((_) => notifyListeners());
  }
}

enum _DestinoVendedor { ventas, miTienda, planes }

/// Carga la tienda del usuario logueado (obtenerMiTienda()) y luego
/// muestra la pantalla real -- usado por las rutas /vendedor/* que
/// llegan desde una notificación y solo tienen el id del usuario en
/// sesión, no el Map completo de la tienda.
class _CargarMiTiendaYMostrar extends StatelessWidget {
  final _DestinoVendedor destino;
  // FIX: cuando la notificación es de stock bajo/agotado, viene con
  // este id -- se lo pasamos a PanelVendedorScreen para que abra el
  // modal de edición de ESE producto automáticamente.
  final String? idProductoParaEditar;
  const _CargarMiTiendaYMostrar({
    required this.destino,
    this.idProductoParaEditar,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: TiendasService().obtenerMiTienda(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final tienda = snapshot.data;
        if (tienda == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Mi Tienda')),
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No encontramos una tienda asociada a tu cuenta.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        switch (destino) {
          case _DestinoVendedor.ventas:
            return GestionarVentasScreen(tienda: tienda);
          case _DestinoVendedor.miTienda:
            return PanelVendedorScreen(
              tienda: tienda,
              idProductoParaEditar: idProductoParaEditar,
            );
          case _DestinoVendedor.planes:
            return GestionarPlanesScreen(tienda: tienda);
        }
      },
    );
  }
}

final GoRouter router = GoRouter(
  initialLocation: '/',
  refreshListenable: _AuthChangeNotifier(),
  redirect: (context, state) {
    // Fase 1 (Onboarding): en la PRIMERA apertura (fresh install) el
    // carrusel de bienvenida aparece ANTES de cualquier otra pantalla.
    // La bandera `onboarding_visto` se precarga en main() para que esta
    // lectura sea síncrona y sin parpadeos.
    final enBienvenida = state.matchedLocation == '/bienvenida';
    if (!OnboardingService.instance.visto && !enBienvenida) {
      return '/bienvenida';
    }

    final haySesion = supabase.auth.currentSession != null;
    final enWelcome = state.matchedLocation == '/';

    if (haySesion && enWelcome) return '/home';
    final esRutaPublica = state.matchedLocation == '/home' ||
        state.matchedLocation == '/bienvenida' ||
        state.matchedLocation == '/asistente' ||
        state.matchedLocation == '/mapa' ||
        state.matchedLocation.startsWith('/tienda/') ||
        state.matchedLocation.startsWith('/negocio/') ||
        state.matchedLocation.startsWith('/anuncio/');
    if (!haySesion && !enWelcome && !esRutaPublica) return '/';
    return null;
  },
  routes: [
    GoRoute(
      path: '/gestionar-planes',
      builder: (context, state) {
        final tienda = state.extra as Map<String, dynamic>? ?? {};
        return GestionarPlanesScreen(tienda: tienda);
      },
    ),
    GoRoute(
      path: '/',
      builder: (context, state) => const WelcomeScreen(),
    ),
    GoRoute(
      // Fase 1: slides de bienvenida de la primera apertura. El
      // redirect manda acá si `onboarding_visto` aún es false; al
      // saltar/terminar la pantalla hace context.go('/') y continúa el
      // flujo normal (login -> /home).
      path: '/bienvenida',
      builder: (context, state) => const OnboardingSlidesScreen(),
    ),
    GoRoute(
      path: '/home',
      builder: (context, state) => const MainShellScreen(),
    ),
    GoRoute(
      // Asistente Guiado (FAQ interactivo, 100% offline) -- se abre
      // desde "Preguntas frecuentes" del Home. Pública: un invitado
      // también puede consultarlo.
      path: '/asistente',
      builder: (context, state) => const AssistantScreen(),
    ),
    GoRoute(
      path: '/mapa',
      builder: (context, state) => const MapaTiendasScreen(),
    ),
    GoRoute(
      path: '/tienda/:idTienda',
      builder: (context, state) => StoreScreen(
        idTienda: state.pathParameters['idTienda']!,
        productoDestacadoId: state.uri.queryParameters['producto'],
      ),
    ),
    GoRoute(
      // Mini-página del negocio (barbería, taller...) -- destino de los
      // anuncios tipo 'negocio'. Pública: se puede abrir sin sesión.
      path: '/negocio/:idNegocio',
      builder: (context, state) => NegocioScreen(
        idNegocio: state.pathParameters['idNegocio']!,
      ),
    ),
    GoRoute(
      // Anuncio independiente (standalone) -- acceso directo por
      // URL/deep link con context.push('/anuncio-independiente').
      path: '/anuncio-independiente',
      builder: (context, state) => const StandaloneAnuncioScreen(),
    ),
    GoRoute(
      // Deep link para abrir un anuncio específico desde compartir.
      // _AnuncioDeepLinkScreen carga el anuncio real (el detalle no
      // funciona con solo el id).
      path: '/anuncio/:idAnuncio',
      builder: (context, state) => _AnuncioDeepLinkScreen(
        idAnuncio: state.pathParameters['idAnuncio']!,
      ),
    ),
    GoRoute(
      // Pantalla "Gestionar anuncio" del DUEÑO (editar, pausar, renovar,
      // eliminar, ver comentarios y me gusta). Va aparte de
      // /anuncio/:idAnuncio (deep link PÚBLICO de compartir): como NO
      // está en la lista de rutas públicas del redirect, exige sesión.
      path: '/mis-anuncios/:idAnuncio',
      builder: (context, state) => GestionarAnuncioScreen(
        idAnuncio: state.pathParameters['idAnuncio']!,
      ),
    ),
    GoRoute(
      // Deep link para usar un código de afiliado al crear tienda.
      // El código se arrastra hasta el pago del plan (ModalPagoPlan).
      path: '/afiliado/:codigo',
      builder: (context, state) => OnboardingTiendaScreen(
        codigoAfiliadoInicial: state.pathParameters['codigo']!,
      ),
    ),
    GoRoute(
      path: '/carrito/:idTienda',
      builder: (context, state) => CartScreen(
        idTienda: state.pathParameters['idTienda']!,
      ),
    ),
    GoRoute(
      path: '/crear-tienda',
      builder: (context, state) => const OnboardingTiendaScreen(),
    ),
    GoRoute(
      // Formulario por steps para registrar un NEGOCIO de servicios
      // (destino del CTA "promociona tu negocio"). Requiere sesión:
      // la RLS de negocios obliga a id_dueno = auth.uid().
      path: '/registrar-negocio',
      builder: (context, state) => const OnboardingNegocioScreen(),
    ),
    GoRoute(
      path: '/pago-plan',
      builder: (context, state) => _PagoPlanScreen(
        extra: state.extra as Map<String, dynamic>? ?? const {},
      ),
    ),
    GoRoute(
      path: '/gestionar-tienda',
      builder: (context, state) {
        final tienda = state.extra as Map<String, dynamic>? ?? {};
        return GestionarTiendaScreen(tienda: tienda);
      },
    ),
    GoRoute(
      path: '/mi-tienda',
      builder: (context, state) {
        final tienda = state.extra as Map<String, dynamic>? ?? {};
        return PanelVendedorScreen(tienda: tienda);
      },
    ),
    GoRoute(
      path: '/vendedor/pedidos',
      builder: (context, state) => const _CargarMiTiendaYMostrar(
        destino: _DestinoVendedor.ventas,
      ),
    ),
    GoRoute(
      path: '/vendedor/mi-tienda',
      builder: (context, state) => _CargarMiTiendaYMostrar(
        destino: _DestinoVendedor.miTienda,
        idProductoParaEditar: state.uri.queryParameters['producto'],
      ),
    ),
    GoRoute(
      path: '/vendedor/planes',
      builder: (context, state) => const _CargarMiTiendaYMostrar(
        destino: _DestinoVendedor.planes,
      ),
    ),
    GoRoute(
      path: '/valorar/:idPedido',
      builder: (context, state) => ValorarPedidoScreen(
        idPedido: state.pathParameters['idPedido']!,
        idTienda: state.uri.queryParameters['tienda'],
      ),
    ),
    GoRoute(
      path: '/afiliados/registro',
      builder: (context, state) => const AfiliadoRegistroScreen(),
    ),
    GoRoute(
      path: '/afiliados/perfil',
      builder: (context, state) => const AfiliadoPerfilScreen(),
    ),
    GoRoute(
      path: '/mi-perfil',
      builder: (context, state) => const MiPerfilScreen(),
    ),
    GoRoute(
      // FIX: esta ruta faltaba por completo -- antes NotificationsScreen
      // se abría con Navigator.push() directo (sin pasar por go_router),
      // por eso nunca se había notado que no estaba registrada. Al
      // unificar la campanita para que use context.push('/notificaciones')
      // como el resto de la app, apareció el "Página no encontrada".
      path: '/notificaciones',
      builder: (context, state) => const NotificationsScreen(),
    ),
    GoRoute(
      path: '/vendedor/dashboard',
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>?;
        final idTienda = extra?['id'] as String?;
        return VendedorDashboardScreen(idTienda: idTienda);
      },
    ),
    GoRoute(
      path: '/comprador/dashboard',
      builder: (context, state) => const CompradorDashboardScreen(),
    ),
    GoRoute(
      // Tarea 1: pantalla "Mis Pedidos por Tienda" del comprador --
      // agrupa por tienda, cuenta regresiva de 72h y cancelación
      // manual (ver mis_pedidos_screen.dart).
      path: '/mis-pedidos',
      builder: (context, state) => const MisPedidosScreen(),
    ),
    GoRoute(
      path: '/afiliado/dashboard',
      builder: (context, state) => const AfiliadoDashboardScreen(),
    ),
  ],
  errorBuilder: (context, state) => Scaffold(
    appBar: AppBar(title: const Text('Página no encontrada')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'No se encontró la ruta "${state.uri}".\n\n'
          'Si acabas de agregar una pantalla nueva, revisa que esté '
          'registrada en router.dart.',
          textAlign: TextAlign.center,
        ),
      ),
    ),
  ),
);

/// Pantalla de pago del plan del onboarding. La tienda todavía NO existe:
/// recibe los datos del formulario (extra['datosTienda']) y ModalPagoPlan
/// la crea al verificar el pago. Si llega extra['idTienda'] (flujo
/// antiguo) carga esa tienda ya existente.
class _PagoPlanScreen extends StatefulWidget {
  final Map<String, dynamic> extra;
  const _PagoPlanScreen({required this.extra});

  @override
  State<_PagoPlanScreen> createState() => _PagoPlanScreenState();
}

class _PagoPlanScreenState extends State<_PagoPlanScreen> {
  late Future<Map<String, dynamic>?> _tienda;
  late Future<Map<String, dynamic>?> _plan;

  @override
  void initState() {
    super.initState();
    final tiendasService = TiendasService();
    final idTienda = widget.extra['idTienda'] as String?;
    final datosTienda = widget.extra['datosTienda'] as Map<String, dynamic>?;
    final codigoPlan = widget.extra['plan'] as String? ?? 'basic';
    if (datosTienda != null) {
      // Tienda aún no creada: sin id_tienda, ModalPagoPlan sabe que debe
      // crearla al tocar "Verificar Pago".
      _tienda = Future<Map<String, dynamic>?>.value(
          {...datosTienda, 'plan': codigoPlan});
    } else {
      _tienda = idTienda == null
          ? Future<Map<String, dynamic>?>.value(null)
          : tiendasService.obtenerTiendaPorId(idTienda);
    }
    _plan = tiendasService.obtenerPlanesActivos().then((planes) {
      for (final p in planes) {
        if ((p['codigo'] as String? ?? '') == codigoPlan) return p;
      }
      return planes.isNotEmpty ? planes.first : null;
    });
  }

  /// FIX: antes siempre context.go('/crear-tienda') -- resetea el
  /// stack completo sin importar cómo se llegó acá. Ahora: si hay
  /// algo para hacer pop (el caso normal, viniendo con push() desde
  /// OnboardingTiendaScreen), vuelve ahí con pop(). Solo si no hay
  /// nada en el stack cae a home como último recurso.
  void _volverAtras(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text('Pago del plan'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _volverAtras(context),
        ),
      ),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _tienda,
        builder: (context, tiendaSnap) {
          if (!tiendaSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final tienda = tiendaSnap.data;
          if (tienda == null) {
            return const Center(
              child: Text('No se pudo cargar la tienda. Vuelve a intentarlo.'),
            );
          }
          return FutureBuilder<Map<String, dynamic>?>(
            future: _plan,
            builder: (context, planSnap) {
              if (!planSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final plan = planSnap.data;
              if (plan == null) {
                return const Center(
                  child: Text('No se pudo cargar el plan seleccionado.'),
                );
              }
              return ModalPagoPlan(
                tienda: tienda,
                plan: plan,
                tiendasService: TiendasService(),
                esPantallaCompleta: true,
                // Código de afiliado de un deep link /afiliado/:codigo
                // que se arrastró desde el onboarding de la tienda.
                codigoAfiliado: widget.extra['codigoAfiliado'] as String?,
                // FIX: antes context.go('/vendedor/mi-tienda') -- ruta
                // suelta sin shell ni PopScope, "atrás" salía de la
                // app. Ahora manda a '/home': el shell principal ya
                // carga la tienda del usuario solo y resuelve bien el
                // botón atrás.
                onSolicitudCreada: () => context.go('/home'),
              );
            },
          );
        },
      ),
    );
  }
}

/// Carga un anuncio completo por id para el deep link
/// /anuncio/:idAnuncio (todo nace del "compartir"). El detalle
/// (AnuncioDetalleScreen) necesita el mapa lleno (titulo, texto,
/// whatsapp, total_likes, nombre_anunciante...), así que acá se hace
/// la carga y se arma ese mapa antes de mostrar la pantalla.
class _AnuncioDeepLinkScreen extends StatefulWidget {
  final String idAnuncio;
  const _AnuncioDeepLinkScreen({required this.idAnuncio});

  @override
  State<_AnuncioDeepLinkScreen> createState() => _AnuncioDeepLinkScreenState();
}

class _AnuncioDeepLinkScreenState extends State<_AnuncioDeepLinkScreen> {
  late Future<Map<String, dynamic>?> _future;

  @override
  void initState() {
    super.initState();
    _future = _cargar();
  }

  Future<Map<String, dynamic>?> _cargar() async {
    final row = await AnunciosService().obtenerAnuncioPorId(widget.idAnuncio);
    if (row == null) return null;

    // nombre_anunciante: el detalle lo pinta como "dueño" del anuncio.
    // En el feed lo arma el RPC; acá hay que resolverlo según el destino.
    String? anunciante;
    if (row['id_tienda'] != null) {
      final t = await supabase
          .from('tiendas')
          .select('nombre')
          .eq('id_tienda', row['id_tienda'])
          .maybeSingle();
      anunciante = t?['nombre'] as String?;
    } else if (row['id_negocio'] != null) {
      final n = await supabase
          .from('negocios')
          .select('nombre')
          .eq('id_negocio', row['id_negocio'])
          .maybeSingle();
      anunciante = n?['nombre'] as String?;
    }
    row['nombre_anunciante'] = anunciante ?? 'Anuncio';

    return row;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final anuncio = snap.data;
        if (anuncio == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Anuncio')),
            body: const Center(
              child: Text('No se encontró este anuncio.'),
            ),
          );
        }
        return FutureBuilder<bool>(
          future: AnuncioLikesService().yaLeDiLike(widget.idAnuncio),
          builder: (context, likeSnap) => AnuncioDetalleScreen(
            anuncio: anuncio,
            tieneLike: likeSnap.data ?? false,
          ),
        );
      },
    );
  }
}