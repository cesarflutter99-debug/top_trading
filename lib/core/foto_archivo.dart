// foto_archivo.dart
//
// Puente para las fotos que se eligen con image_picker, para que el
// MISMO código funcione en Android/iOS y en la versión web.
//
//   archivoDesdeXFile(x)  -> File a partir de un XFile del picker.
//   imagenArchivo(f, ...) -> vista previa de esa foto (reemplaza a
//                            Image.file, que no existe en web).
//   leerBytes(f)          -> bytes de la foto (los usa la subida web).
//
// En Android/iOS se usa foto_archivo_io.dart, que hace EXACTAMENTE lo
// que hacía el código anterior (File(x.path), Image.file, readAsBytes).
// Solo en web se usa foto_archivo_web.dart.
export 'foto_archivo_io.dart'
    if (dart.library.js_interop) 'foto_archivo_web.dart'
    if (dart.library.html) 'foto_archivo_web.dart';
