import 'package:flutter/material.dart';

import '../../../core/access/auth_session.dart';
import '../../inventario/data/stock_inventario.dart';
import '../data/solicitud_repository.dart';
import '../data/solicitudes_repository.dart';
import '../domain/solicitud.dart';

class AtencionParcialPanel extends StatefulWidget {
  const AtencionParcialPanel({
    super.key,
    required this.sesion,
    required this.solicitud,
    required this.repositorio,
    required this.alActualizarFicha,
    required this.alCambiarConfirmacion,
  });

  final AuthSession sesion;
  final Solicitud solicitud;
  final SolicitudRepository repositorio;
  final ValueChanged<Solicitud> alActualizarFicha;
  final ValueChanged<bool> alCambiarConfirmacion;

  @override
  State<AtencionParcialPanel> createState() => _AtencionParcialPanelState();
}

class _AtencionParcialPanelState extends State<AtencionParcialPanel> {
  late final _atenciones = SolicitudesRepository(
    widget.sesion,
    client: widget.sesion.client,
  );

  ({int pendiente, List<UnidadStock> unidades})? _propuesta;
  bool _ocupado = false;
  String? _error;

  bool get _puedeDecidir => _propuesta != null && !_ocupado && _error == null;

  @override
  void initState() {
    super.initState();
    _actualizar(releerFicha: false);
  }

  Future<void> _actualizar({
    bool releerFicha = true,
    Future<void> Function()? confirmar,
  }) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _error = null;
    });

    try {
      if (confirmar != null) await confirmar();
      if (!mounted) return;

      final ficha = releerFicha
          ? await widget.repositorio.buscarPorId(widget.solicitud.id)
          : widget.solicitud;
      if (!mounted) return;
      if (ficha == null) {
        throw const AuthException('Solicitud no encontrada.');
      }
      if (releerFicha) widget.alActualizarFicha(ficha);

      final pendiente = ficha.pendienteAsignar;
      final unidades = pendiente > 0
          ? (await _atenciones.consultarElegibles(
              grupoAbo: ficha.grupoAbo,
              factorRh: ficha.factorRh,
            )).take(pendiente).toList()
          : const <UnidadStock>[];
      if (!mounted) return;

      setState(() => _propuesta = (pendiente: pendiente, unidades: unidades));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is AuthException
            ? error.message
            : 'No se pudo actualizar la atención parcial.';
      });
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _confirmar(String decision, List<String> ids) async {
    if (!_puedeDecidir) return;
    widget.alCambiarConfirmacion(true);
    try {
      await _actualizar(
        confirmar: () => _atenciones.confirmar(
          pedidoId: widget.solicitud.id,
          decision: decision,
          unidadesPropuestas: ids,
        ),
      );
    } finally {
      if (mounted) widget.alCambiarConfirmacion(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final propuesta = _propuesta;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Propuesta FEFO',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_ocupado)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(
                  semanticsLabel: 'Actualizando atención parcial',
                ),
              ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (propuesta != null && propuesta.pendiente <= 0)
              const Text(
                'Este pedido no tiene unidades pendientes de asignar.',
              ),
            if (propuesta != null && propuesta.pendiente > 0) ...[
              Text('Unidades propuestas: ${propuesta.unidades.length}'),
              Text(
                'Faltante previsto: ${propuesta.pendiente - propuesta.unidades.length}',
              ),
              for (final unidad in propuesta.unidades)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(unidad.codigo),
                  subtitle: Text(
                    '${unidad.sedeId} · Vence el '
                    '${unidad.vencimiento.day}/${unidad.vencimiento.month}/'
                    '${unidad.vencimiento.year}',
                  ),
                ),
              const SizedBox(height: 8),
              if (propuesta.unidades.isEmpty)
                FilledButton(
                  onPressed: _puedeDecidir
                      ? () => _confirmar('rechazar', const [])
                      : null,
                  child: const Text('Registrar aviso sin stock'),
                )
              else if (propuesta.unidades.length == propuesta.pendiente)
                const Text('Confirma la reserva completa desde Inventario.')
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed:
                          _puedeDecidir &&
                              propuesta.unidades.every(
                                (unidad) => unidad.tieneIdentificador,
                              )
                          ? () => _confirmar(
                              'aceptar',
                              propuesta.unidades
                                  .map((unidad) => unidad.id)
                                  .toList(),
                            )
                          : null,
                      child: const Text('Aceptar propuesta'),
                    ),
                    OutlinedButton(
                      onPressed: _puedeDecidir
                          ? () => _confirmar('rechazar', const [])
                          : null,
                      child: const Text('Rechazar propuesta'),
                    ),
                  ],
                ),
            ],
            TextButton(
              onPressed: _ocupado ? null : _actualizar,
              child: const Text('Recalcular propuesta'),
            ),
          ],
        ),
      ),
    );
  }
}
