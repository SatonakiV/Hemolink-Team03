import 'package:flutter/material.dart';

import 'fechas.dart';

class CalendarioHemoLink extends GregorianCalendarDelegate {
  const CalendarioHemoLink();

  @override
  String dateHelpText(MaterialLocalizations localizations) => 'DD-MM-AAAA';

  @override
  String formatCompactDate(
    DateTime date,
    MaterialLocalizations localizations,
  ) => formatearFecha(date);

  @override
  DateTime? parseCompactDate(
    String? inputString,
    MaterialLocalizations localizations,
  ) => inputString == null ? null : leerFechaVisible(inputString);
}
