// banner_descarga_web.dart
//
// SOLO WEB. Barra fina arriba con "Descargar la app para Android".
// Siempre visible (sin botón de cerrar), para que la opción de
// descargar la app esté a mano en toda la web.
// En Android/iOS nunca se muestra: main.dart solo lo agrega si kIsWeb.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_colors.dart';
import '../core/app_links_config.dart';

class BannerDescargaWeb extends StatelessWidget {
  const BannerDescargaWeb({super.key});

  @override
  Widget build(BuildContext context) {
    // El APK es solo para Android: en iPhone/iPad no tiene sentido.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }
    return Material(
      color: AppColors.primary,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              const Icon(Icons.android_rounded, size: 18, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Descarga la app para Android',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  backgroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => launchUrl(
                  Uri.parse(kEnlaceDescarga()),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text(
                  'Descargar',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
