import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hemolink/core/access/auth_session.dart';
import 'package:hemolink/features/solicitudes/presentation/solicitudes_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../core/access/auth_session_test.dart'
    show MemoryTokenStore, jsonResponse, nursingUser;

class _ApiAtencion {
  static const pedidoId = 'PED-001';
  static const unidadesFefo = ['unidad-2', 'unidad-1'];

  _ApiAtencion({this.rol = 'inventory', List<String>? stock})
    : stock = [...?stock];

  final String rol;
  final List<String> stock;
  final reservas = <String>[];
  final avisos = <Map<String, dynamic>>[];
  final decisiones = <Map<String, dynamic>>[];
  Completer<http.Response>? consultaStock;
  Completer<void>? confirmacion;
  bool conflicto = false;

  int get pendienteAsignar => 5 - reservas.length;

  Map<String, dynamic> get _pedido => {
    'id': pedidoId,
    'numero': 1,
    'hospitalId': 'hospital-demo',
    'responsableId': 'hospital-demo',
    'grupoAbo': 'O',
    'factorRh': 'negativo',
    'prioridad': 'urgente',
    'fechaRegistro': '2026-11-21T09:00:00Z',
    'cantidadSolicitada': 5,
    'cantidadDespachada': 0,
    'cantidadReservada': reservas.length,
    'pendienteAsignar': pendienteAsignar,
    'pendienteEntregar': 5,
    'estado': reservas.isEmpty ? 'pendiente' : 'parcial',
    'avisos': avisos,
  };

  Future<http.Response> responder(http.Request request) async {
    final ruta = request.url.path;
    if (ruta == '/api/login') {
      return jsonResponse({
        'token': 'token-prueba',
        'user': {
          ...nursingUser,
          'role': rol,
          'siteId': rol == 'inventory' ? 'sede-central' : null,
          'hospitalId': rol == 'hospital' ? 'hospital-demo' : null,
        },
      });
    }
    expect(request.headers['Authorization'], 'Bearer token-prueba');
    if (request.method == 'GET') {
      if (ruta == '/api/requests') {
        return jsonResponse({
          'items': [_pedido],
        });
      }
      if (ruta == '/api/requests/$pedidoId') {
        return jsonResponse({'item': _pedido});
      }
      if (ruta == '/api/inventory') {
        expect(rol, 'inventory');
        expect(request.url.queryParameters, {
          'grupoAbo': 'O',
          'factorRh': 'negativo',
        });
        final consultaPendiente = consultaStock;
        if (consultaPendiente != null) return consultaPendiente.future;
        return jsonResponse({
          'total': stock.length,
          'items': [
            for (final (indice, id) in stock.indexed)
              {
                'id': id,
                'codigo': id.toUpperCase(),
                'sedeId': 'sede-central',
                'grupoAbo': 'O',
                'factorRh': 'negativo',
                'fechaVencimiento': '2026-12-0${indice + 1}',
              },
          ],
        });
      }
    }

    expect(request.method, 'POST');
    expect(ruta, '/api/requests/$pedidoId/partial-fulfillment');
    expect(rol, 'inventory');
    final decision = jsonDecode(request.body) as Map<String, dynamic>;
    decisiones.add(decision);
    await confirmacion?.future;
    if (conflicto) {
      conflicto = false;
      return jsonResponse({'message': 'El stock cambió.'}, 409);
    }

    final ids = List<String>.from(decision['unidadesPropuestas'] as List);
    if (decision['decision'] == 'aceptar') {
      reservas.addAll(ids);
      stock.removeWhere(ids.contains);
    }
    final aviso = {
      'id': 'aviso-${avisos.length + 1}',
      'pedidoId': pedidoId,
      'cantidadFaltante': pendienteAsignar,
      'decision': decision['decision'],
    };
    avisos.add(aviso);
    return jsonResponse({'aviso': aviso});
  }
}

Future<void> _abrirFicha(WidgetTester tester, _ApiAtencion api) async {
  final sesion = AuthSession(
    tokenStore: MemoryTokenStore(),
    client: MockClient(api.responder),
  );
  addTearDown(sesion.dispose);
  await sesion.login('prueba@hemolink.test', 'clave-prueba');
  await tester.pumpWidget(MaterialApp(home: SolicitudesPage(sesion: sesion)));
  await tester.pumpAndSettle();
  await _pulsar(tester, 'Solicitud #1 · O-');
}

Future<void> _pulsar(WidgetTester tester, String texto) async {
  final objetivo = find.text(texto);
  await tester.ensureVisible(objetivo);
  await tester.tap(objetivo);
  await tester.pumpAndSettle();
}

Finder _contador(String etiqueta, String valor) => find.descendant(
  of: find
      .ancestor(of: find.text(etiqueta), matching: find.byType(Column))
      .first,
  matching: find.text(valor),
);

void main() {
  testWidgets('Inventario acepta en orden FEFO y actualiza saldos y aviso', (
    tester,
  ) async {
    final api = _ApiAtencion(stock: _ApiAtencion.unidadesFefo);
    await _abrirFicha(tester, api);
    expect(find.text('Unidades propuestas: 2'), findsOneWidget);
    expect(find.text('Faltante previsto: 3'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('UNIDAD-2')).dy,
      lessThan(tester.getTopLeft(find.text('UNIDAD-1')).dy),
    );

    final confirmacion = api.confirmacion = Completer<void>();
    final aceptar = find.widgetWithText(FilledButton, 'Aceptar propuesta');
    await tester.ensureVisible(aceptar);
    await tester.tap(aceptar);
    await tester.pump();

    final actualizarFicha = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Actualizar ficha',
    );
    expect(tester.widget<IconButton>(actualizarFicha).onPressed, isNull);
    expect(tester.widget<FilledButton>(aceptar).onPressed, isNull);

    confirmacion.complete();
    await tester.pumpAndSettle();

    expect(api.decisiones, [
      {'decision': 'aceptar', 'unidadesPropuestas': _ApiAtencion.unidadesFefo},
    ]);
    expect(_contador('Reservadas', '2 unidades'), findsOneWidget);
    expect(_contador('Pendientes por asignar', '3 unidades'), findsOneWidget);
    expect(_contador('Pendientes por entregar', '5 unidades'), findsOneWidget);
    expect(find.text('Faltante: 3 unidades'), findsOneWidget);
    expect(find.text('Decisión: aceptar'), findsOneWidget);
    expect(tester.widget<IconButton>(actualizarFicha).onPressed, isNotNull);
  });

  testWidgets('Inventario puede rechazar stock parcial sin reservar', (
    tester,
  ) async {
    final api = _ApiAtencion(stock: _ApiAtencion.unidadesFefo);
    await _abrirFicha(tester, api);
    await _pulsar(tester, 'Rechazar propuesta');

    expect(api.decisiones, [
      {'decision': 'rechazar', 'unidadesPropuestas': []},
    ]);
    expect(api.reservas, isEmpty);
    expect(find.text('Faltante: 5 unidades'), findsOneWidget);
    expect(find.text('Decisión: rechazar'), findsOneWidget);
  });

  testWidgets('Stock cero se bloquea durante el recálculo y tras un error', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _ApiAtencion();
    await _abrirFicha(tester, api);

    final registrar = find.widgetWithText(
      FilledButton,
      'Registrar aviso sin stock',
    );
    expect(tester.widget<FilledButton>(registrar).onPressed, isNotNull);

    final consulta = Completer<http.Response>();
    api.consultaStock = consulta;
    final recalcular = find.text('Recalcular propuesta');
    await tester.ensureVisible(recalcular);
    await tester.tap(recalcular);
    await tester.pump();
    await tester.pump();

    expect(find.text('Faltante previsto: 5'), findsOneWidget);
    expect(tester.widget<FilledButton>(registrar).onPressed, isNull);
    expect(api.decisiones, isEmpty);

    consulta.complete(jsonResponse({'message': 'Stock no disponible.'}, 500));
    await tester.pumpAndSettle();
    expect(find.text('Stock no disponible.'), findsOneWidget);
    expect(tester.widget<FilledButton>(registrar).onPressed, isNull);
    expect(api.decisiones, isEmpty);

    api.consultaStock = null;
    await _pulsar(tester, 'Recalcular propuesta');
    await _pulsar(tester, 'Registrar aviso sin stock');
    expect(api.decisiones, [
      {'decision': 'rechazar', 'unidadesPropuestas': []},
    ]);
    expect(find.text('Faltante: 5 unidades'), findsOneWidget);
  });

  testWidgets('Un 409 conserva la ficha y obliga a recalcular saldo y stock', (
    tester,
  ) async {
    final api = _ApiAtencion(stock: _ApiAtencion.unidadesFefo)
      ..conflicto = true;
    await _abrirFicha(tester, api);
    await _pulsar(tester, 'Aceptar propuesta');

    final aceptar = find.widgetWithText(FilledButton, 'Aceptar propuesta');
    expect(tester.widget<FilledButton>(aceptar).onPressed, isNull);
    expect(find.text('El stock cambió.'), findsOneWidget);
    expect(find.text('Faltante previsto: 3'), findsOneWidget);
    expect(api.avisos, isEmpty);

    api.stock.clear();
    api.reservas.add('unidad-reservada-en-otra-sesion');
    await _pulsar(tester, 'Recalcular propuesta');

    expect(_contador('Pendientes por asignar', '4 unidades'), findsOneWidget);
    expect(find.text('Faltante previsto: 4'), findsOneWidget);
    expect(aceptar, findsNothing);
    final registrar = find.widgetWithText(
      FilledButton,
      'Registrar aviso sin stock',
    );
    expect(tester.widget<FilledButton>(registrar).onPressed, isNotNull);
  });

  testWidgets('Hospital recupera avisos actuales y anteriores al reabrir', (
    tester,
  ) async {
    final api = _ApiAtencion(rol: 'hospital')
      ..avisos.addAll([
        {
          'id': 'aviso-antiguo',
          'pedidoId': _ApiAtencion.pedidoId,
          'faltante': 5,
        },
        {'id': 'aviso-actual', 'cantidadFaltante': 3, 'decision': 'aceptar'},
      ])
      ..reservas.addAll(_ApiAtencion.unidadesFefo);
    await _abrirFicha(tester, api);

    expect(find.text('Faltante: 5 unidades'), findsOneWidget);
    expect(find.text('Faltante: 3 unidades'), findsOneWidget);
    expect(find.text('Decisión: aceptar'), findsOneWidget);
    expect(find.text('Propuesta FEFO'), findsNothing);
    expect(_contador('Pendientes por asignar', '3 unidades'), findsOneWidget);
    expect(_contador('Pendientes por entregar', '5 unidades'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await _pulsar(tester, 'Solicitud #1 · O-');
    expect(find.text('Faltante: 5 unidades'), findsOneWidget);
    expect(find.text('Faltante: 3 unidades'), findsOneWidget);
    expect(find.text('Propuesta FEFO'), findsNothing);
  });
}
