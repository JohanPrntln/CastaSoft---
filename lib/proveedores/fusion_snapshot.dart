/// Fusiona un snapshot de Firestore con los modelos ya parseados.
///
/// Firestore entrega en cada evento la lista COMPLETA de documentos. Si se
/// vuelven a crear todos los modelos, se pierde la foto ya decodificada
/// (`fotoBytes` memoizado por instancia) y `MemoryImage` vuelve a decodificar
/// todas las imágenes: en Flutter Web eso bloquea el único hilo justo
/// después de guardar, retrasa la confirmación del servidor y hace que la
/// escritura parezca "sin conexión".
///
/// Solo se parsean los documentos de [idsCambiados] (añadidos/modificados) o
/// que no estaban en [previos]; el resto conserva su instancia. Se respeta el
/// orden de [idsEnOrden]. Si [parsear] devuelve `null`, el documento se omite.
List<T> fusionarSnapshot<T>({
  required List<String> idsEnOrden,
  required Set<String> idsCambiados,
  required Map<String, T> previos,
  required T? Function(String id) parsear,
}) {
  final resultado = <T>[];
  for (final id in idsEnOrden) {
    final previo = previos[id];
    final modelo = (previo != null && !idsCambiados.contains(id)) ? previo : parsear(id);
    if (modelo != null) resultado.add(modelo);
  }
  return resultado;
}
