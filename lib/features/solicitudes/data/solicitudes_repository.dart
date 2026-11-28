import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/access/app_user.dart';
import '../../../core/access/auth_session.dart';
import '../../inventario/data/solicitud_inventario.dart';
import '../../inventario/data/stock_inventario.dart';

class SolicitudesRepository {
  SolicitudesRepository(this.sesion, {http.Client? client})
    : _client = client ?? http.Client(),
      _clientePropio = client == null;

  final AuthSession sesion;
  final http.Client _client;
  final bool _clientePropio;

  bool get _esInventario => sesion.currentUser?.role == UserRole.inventory;

  void _verificarInventario() {
    if (!_esInventario) {
      throw const AuthException(
        'Solo inventario puede realizar esta operación.',
      );
    }
  }

  Future<List<SolicitudInventario>> listar() async {
    final respuesta = await sesion.loadModuleData('requests');
    final registros = respuesta['items'];

    if (registros is! List) {
      throw const FormatException('Listado de solicitudes inválido.');
    }

    final solicitudes = <SolicitudInventario>[];

    for (final registro in registros) {
      if (registro is! Map) {
        throw const FormatException(
          'El listado contiene un registro inválido.',
        );
      }

      final item = Map<String, dynamic>.from(registro);

      // Semilla heredada del módulo genérico.
      // No representa una solicitud hospitalaria real.
      if (item['id'] == 'demo-requests' && item['module'] == 'requests') {
        continue;
      }

      // Los registros reales siguen validándose estrictamente.
      solicitudes.add(SolicitudInventario.fromJson(item));
    }

    return solicitudes;
  }

  Future<SolicitudInventario> obtener(String pedidoId) async {
    final respuesta = await sesion.loadModuleData('requests/$pedidoId');

    final item = respuesta['item'];

    if (item is! Map) {
      throw const FormatException('Ficha de solicitud inválida.');
    }

    return SolicitudInventario.fromJson(Map<String, dynamic>.from(item));
  }

  /// El servidor devuelve unidades elegibles ordenadas por FEFO.
  Future<List<UnidadStock>> consultarElegibles(
    SolicitudInventario pedido,
  ) async {
    _verificarInventario();

    final respuesta = await sesion.loadModuleData(
      'inventory',
      queryParameters: {
        'grupoAbo': pedido.grupoAbo,
        'factorRh': pedido.factorRh,
      },
    );

    final registros = respuesta['items'];

    if (registros is! List || respuesta['total'] != registros.length) {
      throw const FormatException('Stock elegible inválido.');
    }

    return registros
        .map(
          (item) =>
              UnidadStock.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
  }

  /// El servidor confirma reservas, saldos y avisos
  /// mediante una operación transaccional.
  Future<void> confirmar({
    required String pedidoId,
    required String decision,
    required List<String> unidadesPropuestas,
  }) async {
    _verificarInventario();

    if (decision != 'aceptar' && decision != 'rechazar') {
      throw const FormatException('Decisión inválida.');
    }

    final ids = unidadesPropuestas.toSet();

    if (ids.contains('') || ids.length != unidadesPropuestas.length) {
      throw const FormatException('La propuesta contiene unidades inválidas.');
    }

    final token = sesion.accessToken;

    if (token == null) {
      throw const AuthException('La sesión no está activa.', status: 401);
    }

    try {
      final respuesta = await _client
          .post(
            Uri.parse(
              '${sesion.baseUrl}/api/requests/'
              '$pedidoId/partial-fulfillment',
            ),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'decision': decision,
              'unidadesPropuestas': unidadesPropuestas,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final datos =
          jsonDecode(utf8.decode(respuesta.bodyBytes)) as Map<String, dynamic>;

      if (respuesta.statusCode < 400) return;

      if (respuesta.statusCode == 401) {
        try {
          await sesion.restore();
        } on AuthException {
          // Conserva el error original de la confirmación.
        }
      }

      throw AuthException(
        datos['message'] as String? ?? 'No se pudo confirmar la atención.',
        status: respuesta.statusCode,
      );
    } on TimeoutException {
      throw const AuthException(
        'Tiempo agotado. Recarga la ficha antes de reintentar.',
      );
    } on http.ClientException {
      throw const AuthException(
        'Error de conexión. Recarga la ficha antes de reintentar.',
      );
    } on FormatException {
      throw const AuthException('El servidor devolvió una respuesta inválida.');
    }
  }

  void dispose() {
    if (_clientePropio) _client.close();
  }
}
