import 'package:flutter_test/flutter_test.dart';
import 'package:hemolink/features/inventario/data/solicitud_inventario.dart';

Map<String, dynamic> _pedido({
  int solicitadas = 5,
  int despachadas = 0,
  int reservadas = 2,
  bool incluirSaldos = true,
  List<Map<String, dynamic>> avisos = const [],
}) => {
  'id': 'PED-001',
  'numero': 1,
  'grupoAbo': 'O',
  'factorRh': 'negativo',
  'prioridad': 'urgente',
  'cantidadSolicitada': solicitadas,
  'cantidadDespachada': despachadas,
  'cantidadReservada': reservadas,
  if (incluirSaldos) ...{
    'pendienteAsignar': solicitadas - despachadas - reservadas,
    'pendienteEntregar': solicitadas - despachadas,
  },
  'estado': 'parcial',
  'avisos': avisos,
};

void main() {
  group('SolicitudInventario', () {
    test('diferencia pendiente de asignar y entregar', () {
      final pedido = SolicitudInventario.fromJson(_pedido());

      expect(pedido.cantidadSolicitada, 5);
      expect(pedido.cantidadReservada, 2);
      expect(pedido.pendienteAsignar, 3);
      expect(pedido.pendienteEntregar, 5);
      expect(pedido.grupo, 'O-');
    });

    test('recupera el aviso persistido', () {
      final pedido = SolicitudInventario.fromJson(
        _pedido(
          avisos: [
            {
              'pedidoId': 'PED-001',
              'cantidadFaltante': 3,
              'decision': 'aceptar',
              'fechaRegistro': '2026-11-28T12:00:00',
            },
          ],
        ),
      );

      expect(pedido.ultimoAviso, isNotNull);
      expect(pedido.cantidadFaltante, 3);
      expect(pedido.ultimoAviso!.decision, 'aceptar');
      expect(pedido.ultimoAviso!.fechaRegistro, isNotNull);
    });

    test('calcula saldos cuando no vienen en la respuesta', () {
      final pedido = SolicitudInventario.fromJson(
        _pedido(
          solicitadas: 7,
          despachadas: 2,
          reservadas: 1,
          incluirSaldos: false,
        ),
      );

      expect(pedido.pendienteAsignar, 4);
      expect(pedido.pendienteEntregar, 5);
    });

    test('lee avisos anteriores con faltante y sin decisión', () {
      final pedido = SolicitudInventario.fromJson(
        _pedido(avisos: [{'id': 'aviso-anterior', 'faltante': 3}]),
      );

      expect(pedido.cantidadFaltante, 3);
      expect(pedido.ultimoAviso!.decision, isNull);
    });

    test('acepta solicitudes sin avisos registrados', () {
      final pedido = SolicitudInventario.fromJson(_pedido(avisos: []));

      expect(pedido.avisos, isEmpty);
      expect(pedido.ultimoAviso, isNull);
      expect(pedido.cantidadFaltante, 0);
    });
  });
}
