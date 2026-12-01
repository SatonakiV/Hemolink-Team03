String _dosDigitos(int valor) => valor.toString().padLeft(2, '0');

String _cuatroDigitos(int valor) => valor.toString().padLeft(4, '0');

/// Esta fecha civil se muestra con sus componentes, sin convertir su zona.
String formatearFecha(DateTime fecha) =>
    '${_dosDigitos(fecha.day)}-${_dosDigitos(fecha.month)}-'
    '${_cuatroDigitos(fecha.year)}';

final _patronFechaVisible = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$');
final _patronFechaIso = RegExp(r'^\d{4}-\d{2}-\d{2}$');

DateTime? leerFechaVisible(String texto) {
  final partes = _patronFechaVisible.firstMatch(texto.trim());
  if (partes == null) return null;
  return leerFechaIso('${partes[3]}-${partes[2]}-${partes[1]}');
}

DateTime? leerFechaIso(String? texto) {
  if (texto == null || texto.length != 10 || !_patronFechaIso.hasMatch(texto)) {
    return null;
  }
  final anio = int.parse(texto.substring(0, 4));
  final mes = int.parse(texto.substring(5, 7));
  final dia = int.parse(texto.substring(8, 10));
  final fecha = DateTime(anio, mes, dia);
  if (anio == 0 ||
      fecha.year != anio ||
      fecha.month != mes ||
      fecha.day != dia) {
    return null;
  }
  return fecha;
}

String formatearSemanaIso(DateTime fecha) {
  final dia = DateTime.utc(fecha.year, fecha.month, fecha.day);
  // El jueves determina el año ISO. La semana 01 contiene el 4 de enero.
  final jueves = dia.add(Duration(days: DateTime.thursday - dia.weekday));
  final inicioAnio = DateTime.utc(jueves.year);
  final semana = jueves.difference(inicioAnio).inDays ~/ 7 + 1;
  return '${_cuatroDigitos(jueves.year)}-W${_dosDigitos(semana)}';
}
