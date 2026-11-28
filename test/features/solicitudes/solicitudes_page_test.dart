import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hemolink/core/access/auth_session.dart';
import 'package:hemolink/core/access/token_store.dart';
import 'package:hemolink/features/solicitudes/data/solicitudes_repository.dart';
import 'package:hemolink/features/solicitudes/presentation/solicitudes_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _TokenPrueba implements TokenStore {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String valor) async => token = valor;

  @override
  Future<void> delete() async => token = null;
}

class _ApiPrueba {
  _ApiPrueba({
    this.rol = 'inventory',
    this.stock = 0,
    this.reservadas = 0,
    this.conflicto = false,
  });

  static const pedidoId = 'PED-001';

  final String rol;
  int stock;
  int reservadas;
  bool conflicto;

  final avisos = <Map<String, dynamic>>[];

  Map<String, dynamic> get pedido => {
    'id': pedidoId,
    'numero': 1,
    'grupoAbo': 'O',
    'factorRh': 'negativo',
    'prioridad': 'urgente',
    'cantidadSolicitada': 5,
    'cantidadDespachada': 0,
    'cantidadReservada': reservadas,
    'pendienteAsignar': 5 - reservadas,
    'pendienteEntregar': 5,
    'estado': reservadas > 0 ? 'parcial' : 'pendiente',
    'avisos': avisos,
  };

  List<Map<String, dynamic>> get unidades => [
    for (var i = 0; i < stock; i++)
      {
        'id': 'UNI-${i + 1}',
        'codigo': 'U-${i + 1}',
        'sedeId': 'sede-central',
        'grupoAbo': 'O',
        'factorRh': 'negativo',
        'fechaVencimiento': '2026-12-01',
      },
  ];

  http.Response _respuesta(Map<String, dynamic> datos, [int codigo = 200]) =>
      http.Response(
        jsonEncode(datos),
        codigo,
        headers: {'content-type': 'application/json'},
      );

  Future<http.Response> responder(http.Request request) async {
    final ruta = request.url.path;

    if (ruta == '/api/login') {
      return _respuesta({
        'token': 'token-prueba',
        'user': {
          'id': 'usuario-prueba',
          'email': 'usuario@hemolink.test',
          'role': rol,
          'isVerified': true,
          'siteId': rol == 'inventory' ? 'sede-central' : null,
          'hospitalId': rol == 'hospital' ? 'hospital-demo' : null,
        },
      });
    }

    if (request.method == 'GET') {
      if (ruta == '/api/requests') {
        return _respuesta({
          'items': [pedido],
        });
      }

      if (ruta == '/api/requests/$pedidoId') {
        return _respuesta({'item': pedido});
      }

      if (ruta == '/api/inventory') {
        return _respuesta({'items': unidades, 'total': stock});
      }
    }

    if (request.method == 'POST' &&
        ruta == '/api/requests/$pedidoId/partial-fulfillment') {
      if (conflicto) {
        conflicto = false;
        return _respuesta({'message': 'El stock cambió.'}, 409);
      }

      final datos = jsonDecode(request.body) as Map<String, dynamic>;
      final decision = datos['decision'] as String;
      final ids = List<String>.from(datos['unidadesPropuestas'] as List);

      if (decision == 'aceptar') {
        reservadas += ids.length;
        stock -= ids.length;
      }

      final aviso = <String, dynamic>{
        'pedidoId': pedidoId,
        'cantidadFaltante': 5 - reservadas,
        'decision': decision,
        'fechaRegistro': '2026-11-28T12:00:00',
      };

      avisos.add(aviso);

      return _respuesta({
        'pedidoId': pedidoId,
        'decision': decision,
        'reservaIds': ids,
        'aviso': aviso,
        'saldos': {'pendienteAsignar': 5 - reservadas, 'pendienteEntregar': 5},
      });
    }

    return _respuesta({'message': 'Ruta no simulada.'}, 404);
  }
}

class _Entorno {
  _Entorno(this.sesion, this.repositorio);

  final AuthSession sesion;
  final SolicitudesRepository repositorio;

  void cerrar() {
    repositorio.dispose();
    sesion.dispose();
  }
}

Future<_Entorno> _crearEntorno(_ApiPrueba api) async {
  final cliente = MockClient(api.responder);

  final sesion = AuthSession(
    baseUrl: 'http://127.0.0.1:8080',
    client: cliente,
    tokenStore: _TokenPrueba(),
  );

  await sesion.login('usuario@hemolink.test', 'clave-prueba');

  return _Entorno(sesion, SolicitudesRepository(sesion, client: cliente));
}

Widget _ficha(_Entorno entorno) => MaterialApp(
  home: SolicitudDetallePage(
    sesion: entorno.sesion,
    repositorio: entorno.repositorio,
    pedidoId: _ApiPrueba.pedidoId,
  ),
);

Future<void> _mostrar(WidgetTester tester, String clave) async {
  await tester.scrollUntilVisible(
    find.byKey(Key(clave)),
    160,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

Future<void> _inicio(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).last, const Offset(0, 1000));
  await tester.pumpAndSettle();
}

void main() {
  group('T09.3 - Decisión y aviso', () {
    testWidgets('Stock cero registra aviso sin reservas', (tester) async {
      final api = _ApiPrueba();
      final entorno = await _crearEntorno(api);
      addTearDown(entorno.cerrar);

      await tester.pumpWidget(_ficha(entorno));
      await tester.pumpAndSettle();

      expect(find.text('Pendiente de asignar: 5'), findsOneWidget);
      expect(find.text('Pendiente de entregar: 5'), findsOneWidget);

      await _mostrar(tester, 't093-stock-cero');

      expect(find.byKey(const Key('t093-aceptar')), findsNothing);

      await tester.tap(find.byKey(const Key('t093-stock-cero')));
      await tester.pumpAndSettle();

      expect(api.reservadas, 0);
      expect(api.avisos.length, 1);
      expect(api.avisos.first['decision'], 'rechazar');
      expect(find.text('Faltante registrado: 5'), findsOneWidget);
    });

    testWidgets('Stock parcial acepta y conserva faltante', (tester) async {
      final api = _ApiPrueba(stock: 2);
      final entorno = await _crearEntorno(api);
      addTearDown(entorno.cerrar);

      await tester.pumpWidget(_ficha(entorno));
      await tester.pumpAndSettle();

      expect(find.text('Unidades propuestas: 2'), findsOneWidget);
      expect(find.text('Faltante previsto: 3'), findsOneWidget);

      await _mostrar(tester, 't093-aceptar');

      expect(find.byKey(const Key('t093-rechazar')), findsOneWidget);

      await tester.tap(find.byKey(const Key('t093-aceptar')));
      await tester.pumpAndSettle();

      expect(api.reservadas, 2);
      expect(api.avisos.length, 1);
      expect(find.text('Pendiente de asignar: 3'), findsOneWidget);
      expect(find.text('Pendiente de entregar: 5'), findsOneWidget);
      expect(find.text('Faltante registrado: 3'), findsOneWidget);
    });

    testWidgets('Error 409 conserva contexto y permite recalcular', (
      tester,
    ) async {
      final api = _ApiPrueba(stock: 2, conflicto: true);
      final entorno = await _crearEntorno(api);
      addTearDown(entorno.cerrar);

      await tester.pumpWidget(_ficha(entorno));
      await tester.pumpAndSettle();

      await _mostrar(tester, 't093-aceptar');

      await tester.tap(find.byKey(const Key('t093-aceptar')));
      await tester.pumpAndSettle();

      await _inicio(tester);

      expect(find.textContaining('Pulsa Recalcular propuesta'), findsOneWidget);

      expect(find.text('Pendiente de asignar: 5'), findsOneWidget);
      expect(find.text('Pendiente de entregar: 5'), findsOneWidget);

      expect(api.reservadas, 0);
      expect(api.avisos, isEmpty);

      await _mostrar(tester, 't093-aceptar');
      expect(find.byKey(const Key('t093-propuesta')), findsOneWidget);

      api.stock = 0;

      await tester.tap(find.byKey(const Key('t093-recalcular')));
      await tester.pumpAndSettle();

      await _mostrar(tester, 't093-stock-cero');

      expect(find.text('Unidades propuestas: 0'), findsOneWidget);
      expect(find.byKey(const Key('t093-aceptar')), findsNothing);
    });

    testWidgets('Hospital recupera contadores y aviso al recargar', (
      tester,
    ) async {
      final api = _ApiPrueba(rol: 'hospital', reservadas: 2);

      api.avisos.add({
        'pedidoId': _ApiPrueba.pedidoId,
        'cantidadFaltante': 3,
        'decision': 'aceptar',
        'fechaRegistro': '2026-11-28T12:00:00',
      });

      final entorno = await _crearEntorno(api);
      addTearDown(entorno.cerrar);

      Future<void> verificar() async {
        await tester.pumpAndSettle();

        expect(find.text('Pendiente de asignar: 3'), findsOneWidget);
        expect(find.text('Pendiente de entregar: 5'), findsOneWidget);
        expect(find.text('Faltante registrado: 3'), findsOneWidget);
        expect(find.byKey(const Key('t093-propuesta')), findsNothing);
      }

      await tester.pumpWidget(_ficha(entorno));
      await verificar();

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));

      await tester.pumpWidget(_ficha(entorno));
      await verificar();
    });
  });
}
