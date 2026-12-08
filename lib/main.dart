import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'core/app_colors.dart';
import 'core/supabase_client.dart';
import 'router.dart';
import 'services/theme_provider.dart';
import 'services/connectivity_service.dart';
import 'services/onboarding_service.dart';
import 'services/terminos_service.dart';
import 'services/pending_actions_queue.dart';
import 'services/push_messaging_service.dart';
import 'services/deep_link_service.dart';
import 'widgets/offline_banner.dart';
import 'widgets/banner_descarga_web.dart';
import 'widgets/mantenimiento_gate.dart';

// AppColors y kCardRadius ahora viven en core/app_colors.dart -- se
// mantiene ahí para que home_screen.dart y esta config compartan la
// misma fuente de verdad, en vez de duplicarla acá.

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // FCM: el handler de background DEBE registrarse antes de
  // initializeApp para que las notificaciones con app cerrada lleguen.
    if (!kIsWeb) {
    try {
      FirebaseMessaging.onBackgroundMessage(pushManejadorDeFondo);
      await Firebase.initializeApp();

      // Foreground presentation
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (e) {
      debugPrint('Firebase init falló: $e');
    }
  }

  try { await initSupabase(); } catch (e) { debugPrint('initSupabase: $e'); }
  if (!kIsWeb) {
    try {
      await PushMessagingService.instance.inicializar();
    } catch (e) {
      debugPrint('Push init falló: $e');
    }
  }
  // Offline: carga la cola de acciones pendientes guardadas de una
  // sesión anterior y arranca el monitoreo de conexión -- si ya hay
  // red, procesa la cola de inmediato; si no, queda escuchando.
  try { await PendingActionsQueue.instance.cargar(); } catch (e) { debugPrint('PAC cargar: $e'); }
  try { ConnectivityService.instance.iniciar(); } catch (e) { debugPrint('Connectivity iniciar: $e'); }
  // Deep links (io.supabase.toptrading://tienda|anuncio|afiliado/...):
  // escuchar desde el arranque para navegar cuando tocan un link
  // compartido. Comparte el singleton de AppLinks con supabase_flutter
  // (login), así que no interfiere con el callback de auth.
  // En web no hace falta: el navegador ya entra por la URL y GoRouter la resuelve.
  if (!kIsWeb) {
    try { DeepLinkService.instance.iniciar(); } catch (e) { debugPrint('DeepLink iniciar: $e'); }
  }
  // Restaura el tema (claro/oscuro) guardado antes de pintar la app,
  // para que el modo oscuro se preserve entre sesiones sin parpadeo.
  final themeProvider = ThemeProvider();
  await themeProvider.cargar();
  // Onboarding: precarga `onboarding_visto` para que el redirect de
  // GoRouter decida de forma síncrona (sin parpadeos) al arrancar.
  await OnboardingService.instance.cargar();
  try { await TerminosService.instance.cargar(); } catch (e) { debugPrint('TerminosService cargar: $e'); }
  runApp(
    ChangeNotifierProvider.value(
      value: themeProvider,
      child: const TopTradingApp(),
    ),
  );
}

class TopTradingApp extends StatelessWidget {
  const TopTradingApp({super.key});

  @override
  Widget build(BuildContext context) {
    // FIX (No GoRouter found in context): antes esto era un
    // MaterialApp normal con `home: const WelcomeScreen()`. Eso
    // significa que en TODA la app nunca existió un GoRouter -- por
    // eso cualquier context.go()/context.push() (logout, ir a la
    // tienda, seguir explorando, redirigir tras el login) fallaba con
    // "No GoRouter found in context". Ahora se usa MaterialApp.router
    // conectado a la configuración de router.dart.
    final themeProvider = context.watch<ThemeProvider>();
    return MaterialApp.router(
      title: 'Al Lado',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      themeMode: themeProvider.themeMode,
      routerConfig: router,
      builder: (context, child) {
        final contenido = MantenimientoGate(child: child ?? const SizedBox());
        // WEB: barra superior para descargar la app Android.
        if (!kIsWeb) return contenido;
        return Column(
          children: [
            const BannerDescargaWeb(),
            Expanded(child: _MarcoWeb(child: contenido)),
          ],
        );
      },
    );
  }
}

/// WEB (computadora): centra TODA la app (todas las pantallas y rutas,
/// no solo las pestañas) en una columna de ancho máximo, con el fondo
/// de los costados distinto, para que nada se estire de borde a borde
/// en un monitor ancho. En celular o en una ventana angosta no hace
/// nada: la app se ve exactamente igual que antes.
///
/// También le dice a MediaQuery que el ancho es el de la columna (no el
/// de la ventana), así las pantallas que dimensionan cosas por el ancho
/// de pantalla quedan coherentes.
class _MarcoWeb extends StatelessWidget {
  final Widget child;
  const _MarcoWeb({required this.child});

  static const double anchoMax = 1100;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth <= anchoMax) return child;
        final tema = Theme.of(context);
        final oscuro = tema.brightness == Brightness.dark;
        final mq = MediaQuery.of(context);
        return ColoredBox(
          color: oscuro ? const Color(0xFF000000) : const Color(0xFFE8E9ED),
          child: Center(
            child: Container(
              width: anchoMax,
              decoration: BoxDecoration(
                color: tema.scaffoldBackgroundColor,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(oscuro ? 0.5 : 0.12),
                    blurRadius: 24,
                  ),
                ],
              ),
              child: ClipRect(
                child: MediaQuery(
                  data: mq.copyWith(size: Size(anchoMax, mq.size.height)),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final esOscuro = brightness == Brightness.dark;

  final fondo = esOscuro ? AppColors.backgroundDark : AppColors.backgroundLight;
  final superficie = esOscuro ? AppColors.surfaceDark : AppColors.surfaceLight;
  final superficieElevada =
      esOscuro ? Color(0xFF2C2C2E) : AppColors.surfaceLight;
  final textoPrincipal = esOscuro ? AppColors.inkDark : AppColors.inkLight;
  final textoSecundario =
      esOscuro ? AppColors.inkSecundarioDark : AppColors.inkSecundarioLight;
  final bordeSutil = esOscuro
      ? AppColors.borderDark.withOpacity(0.6)
      : AppColors.borderLight.withOpacity(0.8);
  final inputFill =
      esOscuro ? const Color(0xFF2C2C2E) : const Color(0xFFF8F8FA);
  final cardBg = esOscuro ? AppColors.cardTransparentDark : AppColors.cardTransparentLight;

  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    primary: AppColors.primary,
    surface: superficie,
    brightness: brightness,
  );

  final textTheme = GoogleFonts.plusJakartaSansTextTheme().apply(
    bodyColor: textoPrincipal,
    displayColor: textoPrincipal,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: fondo,
    textTheme: textTheme,

    appBarTheme: AppBarTheme(
      backgroundColor: fondo,
      foregroundColor: textoPrincipal,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: GoogleFonts.plusJakartaSans(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: textoPrincipal,
      ),
      systemOverlayStyle:
          esOscuro ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),

    cardTheme: CardThemeData(
      elevation: esOscuro ? 0 : 2,
      shadowColor: Colors.black.withOpacity(0.06),
      color: cardBg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: BorderSide(color: bordeSutil),
      ),
      margin: EdgeInsets.zero,
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: GoogleFonts.plusJakartaSans(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.primary),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: GoogleFonts.plusJakartaSans(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        textStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
      ),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: inputFill,
      contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      hintStyle: GoogleFonts.plusJakartaSans(color: textoSecundario),
    ),

    chipTheme: ChipThemeData(
      backgroundColor: inputFill,
      selectedColor:
          esOscuro ? AppColors.primary.withOpacity(0.2) : AppColors.primary.withOpacity(0.1),
      labelStyle: GoogleFonts.plusJakartaSans(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: textoPrincipal,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9999),
        side: BorderSide.none,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    ),

    iconTheme: IconThemeData(color: textoPrincipal, size: 22),

    dialogTheme: DialogThemeData(
      backgroundColor: superficieElevada,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadiusLarge),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: superficieElevada,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),

    dividerTheme: DividerThemeData(
      color: bordeSutil,
      thickness: 0.5,
      space: 1,
    ),

    snackBarTheme: SnackBarThemeData(
      backgroundColor:
          esOscuro ? const Color(0xFF2C2C2E) : textoPrincipal,
      contentTextStyle: GoogleFonts.plusJakartaSans(color: Colors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

// ---------------------------------------------------------------------
// WIDGET REUTILIZABLE: banner destacado en amarillo mostaza
// ---------------------------------------------------------------------
class AppBanner extends StatelessWidget {
  final IconData icon;
  final String titulo;
  final String mensaje;
  final Widget? accion;

  const AppBanner({
    super.key,
    required this.icon,
    required this.titulo,
    required this.mensaje,
    this.accion,
  });

  @override
  Widget build(BuildContext context) {
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: esOscuro
            ? AppColors.warm.withOpacity(0.12)
            : AppColors.warmLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.warm.withOpacity(0.25),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.warm, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: esOscuro
                        ? AppColors.warm.withOpacity(0.9)
                        : const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  mensaje,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    height: 1.4,
                    color: esOscuro
                        ? AppColors.inkSecundarioDark
                        : const Color(0xFF78350F),
                  ),
                ),
                if (accion != null) ...[
                  const SizedBox(height: 10),
                  accion!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

