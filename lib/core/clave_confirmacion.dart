import 'dart:convert';
import 'dart:math';

String generarClaveConfirmacion([Random? aleatorio]) {
  final random = aleatorio ?? Random.secure();
  final bytes = List<int>.generate(18, (_) => random.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}
