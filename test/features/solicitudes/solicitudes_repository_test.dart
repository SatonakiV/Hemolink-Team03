import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hemolink/core/access/auth_session.dart';
import 'package:hemolink/core/access/token_store.dart';
import 'package:hemolink/features/solicitudes/data/solicitudes_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _TokenPrueba implements TokenStore {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String valor) async {
    token = valor;
  }

  @override
  Future<void> delete() async {
    token = null;
  }
}

void main() {
  const marcador = {
    'id': 'demo-requests',
    'module': 'requests',
    'label': 'Solicitud ficticia de prueba',
    'scopeId': 'hospital-demo',
  };

  const solicitudReal = {
    'id': 'PED-001',
    'numero': 1,
    'grupoAbo': 'O',
    'factorRh': 'negativo',
    'prioridad': 'urgente',
    'cantidadSolicitada': 5,
    'cantidadDespachada': 0,
    'cantidadReservada': 2,
    'pendienteAsignar': 3,
    'pendienteEntregar': 5,
    'estado': 'parcial',
    'avisos': [],
  };

  Future<List<dynamic>> consultar(List<Map<String, dynamic>> registros) async {
    final cliente = MockClient((request) async {
      Map<String, dynamic> respuesta;

      if (request.url.path == '/api/login') {
        respuesta = {
          'token': 'token-prueba',
          'user': {
            'id': 'inventory-demo',
            'email': 'inventario@hemolink.test',
            'role': 'inventory',
            'isVerified': true,
            'siteId': 'sede-central',
          },
        };
      } else if (request.url.path == '/api/requests') {
        respuesta = {'items': registros};
      } else {
        return http.Response('Not found', 404);
      }

      return http.Response(
        jsonEncode(respuesta),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final sesion = AuthSession(
      baseUrl: 'http://127.0.0.1:8081',
      client: cliente,
      tokenStore: _TokenPrueba(),
    );

    final repositorio = SolicitudesRepository(sesion, client: cliente);

    try {
      await sesion.login('inventario@hemolink.test', 'clave-prueba');

      return await repositorio.listar();
    } finally {
      repositorio.dispose();
      sesion.dispose();
    }
  }

  test('ignora la semilla cuando no existen pedidos reales', () async {
    final solicitudes = await consultar([marcador]);

    expect(solicitudes, isEmpty);
  });

  test('conserva los pedidos reales junto a la semilla', () async {
    final solicitudes = await consultar([marcador, solicitudReal]);

    expect(solicitudes.length, 1);
    expect(solicitudes.first.id, 'PED-001');
    expect(solicitudes.first.pendienteAsignar, 3);
  });
}
