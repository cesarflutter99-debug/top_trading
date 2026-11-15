// foto_archivo_web.dart -- SOLO web.
//
// En el navegador no existen rutas de archivo ni dart:io.File. Para no
// tener que cambiar el tipo `File` en todas las pantallas, aquí se
// define un "File" que en realidad guarda el XFile del picker.
// (Solo se usa su path -- una URL blob: -- y sus bytes.)
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

class _FotoWeb implements File {
  _FotoWeb(this.xfile);
  final XFile xfile;

  @override
  String get path => xfile.path;

  @override
  Future<Uint8List> readAsBytes() => xfile.readAsBytes();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
      'Operación de archivo no disponible en web: ${invocation.memberName}');
}

File archivoDesdeXFile(XFile x) => _FotoWeb(x);

Widget imagenArchivo(
  File archivo, {
  BoxFit? fit,
  double? width,
  double? height,
}) {
  if (archivo is _FotoWeb) {
    // En web XFile.path es una URL blob: que Image.network sí puede mostrar.
    return Image.network(archivo.xfile.path,
        fit: fit, width: width, height: height);
  }
  return const SizedBox.shrink();
}

Future<Uint8List> leerBytes(File archivo) {
  if (archivo is _FotoWeb) return archivo.xfile.readAsBytes();
  throw UnsupportedError('Archivo no soportado en web');
}
