import 'package:flutter_test/flutter_test.dart';
import 'package:hemolink/core/fechas.dart';

void main() {
  test('Las fechas visibles usan DD-MM-AAAA y validan el calendario', () {
    expect(formatearFecha(DateTime.utc(99, 1, 2)), '02-01-0099');
    expect(leerFechaVisible(' 29-02-2024 '), DateTime(2024, 2, 29));
    for (final texto in [
      '29-02-2026',
      '31-04-2026',
      '00-01-2026',
      '02/01/2026',
    ]) {
      expect(leerFechaVisible(texto), isNull, reason: texto);
    }
    expect(leerFechaIso('0000-01-01'), isNull);
    expect(leerFechaIso('2026-02-30'), isNull);
  });

  test('La semana ISO usa el año de la semana al cruzar diciembre y enero', () {
    expect(formatearSemanaIso(DateTime.utc(2020, 12, 31)), '2020-W53');
    expect(formatearSemanaIso(DateTime(2021, 1, 1)), '2020-W53');
    expect(formatearSemanaIso(DateTime(2021, 1, 4)), '2021-W01');
    expect(formatearSemanaIso(DateTime(2018, 12, 31)), '2019-W01');
  });
}
