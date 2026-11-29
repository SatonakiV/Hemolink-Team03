import 'package:flutter/material.dart';

import '../../../core/access/access_policy.dart';
import '../../../core/access/auth_session.dart';
import '../data/solicitud_repository.dart';
import '../domain/solicitud.dart';

class DespachoPanel extends StatefulWidget {
  const DespachoPanel({
    super.key,
    required this.sesion,
    required this.solicitud,
    required this.repositorio,
    required this.alActualizarFicha,
    required this.alCambiarEnvio,
  });

  final AuthSession sesion;
  final Solicitud solicitud;
  final SolicitudRepository repositorio;
  final ValueChanged<Solicitud> alActualizarFicha;
  final ValueChanged<bool> alCambiarEnvio;

  @override
  State<DespachoPanel> createState() => _DespachoPanelState();
}

class _DespachoPanelState extends State<DespachoPanel> {
  String _tipo = 'programado';
  final Set<String> _seleccionadas = {};
  final _motivo = TextEditingController();
  DateTime? _fecha;
  bool _enviando = false;
  bool _conflicto = false;
  String? _error;
  DespachoSolicitud? _comprobante;

  List<ReservaSolicitud> get _reservasDisponibles {
    final sede = widget.sesion.currentUser?.siteId;
    final hoy = DateTime.now();
    return widget.solicitud.reservas.where((reserva) {
      final vence = reserva.fechaVencimiento;
      return reserva.estado == 'reservada' &&
          reserva.sedeId == sede &&
          (vence == null || DateUtils.dateOnly(vence).isAfter(DateUtils.dateOnly(hoy)));
    }).toList();
  }

  Future<void> _elegirFecha() async {
    final hoy = DateUtils.dateOnly(DateTime.now());
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fecha ?? hoy,
      firstDate: hoy,
      lastDate: DateTime(hoy.year + 5),
      helpText: 'Selecciona la fecha prevista',
    );
    if (elegida != null && mounted) setState(() => _fecha = elegida);
  }

  Future<void> _confirmar() async {
    if (_enviando) return;
    if (_seleccionadas.isEmpty) {
      setState(() => _error = 'Selecciona al menos una reserva.');
      return;
    }
    if (_tipo == 'programado' && _fecha == null) {
      setState(() => _error = 'Indica la fecha prevista del despacho.');
      return;
    }
    if (_tipo == 'urgente' && _motivo.text.trim().isEmpty) {
      setState(() => _error = 'Escribe el motivo del despacho urgente.');
      return;
    }

    setState(() {
      _enviando = true;
      _error = null;
      _conflicto = false;
    });
    widget.alCambiarEnvio(true);
    try {
      final sedeId = widget.sesion.currentUser?.siteId;
      final resultado = await widget.sesion.postModuleData(
        'requests/${Uri.encodeComponent(widget.solicitud.id)}/dispatches',
        {
          'tipo': _tipo,
          'reservaIds': _seleccionadas.toList(),
          'claveConfirmacion': '${DateTime.now().microsecondsSinceEpoch}-${widget.sesion.currentUser?.id}',
          if (sedeId != null) 'sedeId': sedeId,
          if (_tipo == 'programado')
            'fechaPrevista': '${_fecha!.year.toString().padLeft(4, '0')}-${_fecha!.month.toString().padLeft(2, '0')}-${_fecha!.day.toString().padLeft(2, '0')}',
          if (_tipo == 'urgente') 'motivo': _motivo.text.trim(),
        },
      );
      final item = resultado['item'];
      final actualizado = await widget.repositorio.buscarPorId(widget.solicitud.id);
      if (!mounted) return;
      if (actualizado != null) widget.alActualizarFicha(actualizado);
      setState(() {
        _comprobante = DespachoSolicitud.fromJson(
          Map<String, dynamic>.from(item as Map),
        );
        _seleccionadas.clear();
        _motivo.clear();
        _fecha = null;
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _conflicto = e.status == 409;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo registrar el despacho. Recarga las reservas antes de reintentar.');
    } finally {
      if (mounted) {
        setState(() => _enviando = false);
        widget.alCambiarEnvio(false);
      }
    }
  }

  Future<void> _recargar() async {
    setState(() {
      _seleccionadas.clear();
      _conflicto = false;
      _error = null;
    });
    try {
      final actualizada = await widget.repositorio.buscarPorId(widget.solicitud.id);
      if (mounted && actualizada != null) widget.alActualizarFicha(actualizada);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudieron recargar las reservas.');
    }
  }

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AccessPolicy.canManagePartialFulfillment(widget.sesion.currentUser)) {
      return const SizedBox.shrink();
    }
    final reservas = _reservasDisponibles;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Registrar despacho', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _tipo,
              decoration: const InputDecoration(labelText: 'Tipo de despacho'),
              items: const [
                DropdownMenuItem(value: 'programado', child: Text('Programado')),
                DropdownMenuItem(value: 'urgente', child: Text('Urgente')),
              ],
              onChanged: _enviando ? null : (v) => setState(() { _tipo = v!; _error = null; }),
            ),
            if (_tipo == 'programado') ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _enviando ? null : _elegirFecha,
                icon: const Icon(Icons.calendar_month),
                label: Text(_fecha == null ? 'Elegir fecha prevista' : 'Fecha prevista: ${_fecha!.day.toString().padLeft(2, '0')}/${_fecha!.month.toString().padLeft(2, '0')}/${_fecha!.year}'),
              ),
            ] else ...[
              const SizedBox(height: 8),
              TextField(
                controller: _motivo,
                enabled: !_enviando,
                decoration: const InputDecoration(labelText: 'Motivo del despacho urgente', border: OutlineInputBorder()),
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
            const SizedBox(height: 12),
            Text('Reservas de la sede: ${reservas.length}'),
            if (reservas.isEmpty)
              const Text('No hay reservas vigentes disponibles en esta sede.')
            else
              ...reservas.map((reserva) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _seleccionadas.contains(reserva.id),
                title: Text('Unidad ${reserva.codigo}'),
                subtitle: Text('Sede: ${reserva.sedeId}${reserva.fechaVencimiento == null ? '' : ' · Vence: ${reserva.fechaVencimiento!.day}/${reserva.fechaVencimiento!.month}/${reserva.fechaVencimiento!.year}'}'),
                onChanged: _enviando ? null : (seleccionada) => setState(() {
                  if (seleccionada == true) { _seleccionadas.add(reserva.id); } else { _seleccionadas.remove(reserva.id); }
                  _error = null;
                }),
              )),
            Text('Seleccionadas: ${_seleccionadas.length}'),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            ],
            if (_conflicto) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: _enviando ? null : _recargar, icon: const Icon(Icons.refresh), label: const Text('Recargar reservas')),
            ],
            if (_comprobante != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: ListTile(
                  title: Text('Comprobante · ${_comprobante!.tipo == 'urgente' ? 'Urgente' : 'Programado'}'),
                  subtitle: Text('N.º ${_comprobante!.id} · Sede ${_comprobante!.sedeId ?? widget.sesion.currentUser?.siteId ?? '—'} · ${_comprobante!.cantidad} unidades'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _enviando || reservas.isEmpty ? null : _confirmar,
              child: _enviando ? const Text('Registrando despacho…') : const Text('Confirmar salida'),
            ),
          ],
        ),
      ),
    );
  }
}
