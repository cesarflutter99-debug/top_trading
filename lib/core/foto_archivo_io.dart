// foto_archivo_io.dart -- Android / iOS (comportamiento original).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

/// Igual que antes: File(x.path).
File archivoDesdeXFile(XFile x) => File(x.path);

/// Igual que antes: Image.file(...).
Widget imagenArchivo(
  File archivo, {
  BoxFit? fit,
  double? width,
  double? height,
}) =>
    Image.file(archivo, fit: fit, width: width, height: height);

/// Bytes de la foto.
Future<Uint8List> leerBytes(File archivo) => archivo.readAsBytes();
