import 'package:flutter/material.dart';

import '../../../core/access/app_user.dart';
import '../../../core/access/auth_session.dart';
import '../../inventario/data/solicitud_inventario.dart';
import '../../inventario/data/stock_inventario.dart';
import '../data/solicitudes_repository.dart';

class SolicitudesPage extends StatefulWidget {
  const SolicitudesPage({super.key, required this.sesion, this.repositorio});

  final AuthSession sesion;
  final SolicitudesRepository? repositorio;

  @override
  State<SolicitudesPage> createState() => _SolicitudesPageState();
}

class _SolicitudesPageState extends State<SolicitudesPage> {
  late final _repo = widget.repositorio ?? SolicitudesRepository(widget.sesion);

  late Future<List<SolicitudInventario>> _pedidos = _repo.listar();

  void _recargar() => setState(() => _pedidos = _repo.listar());

  @override
  void dispose() {
    if (widget.repositorio == null) _repo.dispose();
    super.dispose();
  }

  Future<void> _abrir(SolicitudInventario pedido) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SolicitudDetallePage(
          sesion: widget.sesion,
          repositorio: _repo,
          pedidoId: pedido.id,
        ),
      ),
    );

    if (mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Solicitudes'),
      actions: [
        IconButton(
          tooltip: 'Actualizar solicitudes',
          onPressed: _recargar,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<List<SolicitudInventario>>(
      future: _pedidos,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No se pudieron cargar las solicitudes.'),
                TextButton(
                  onPressed: _recargar,
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          );
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final pedidos = snapshot.requireData;

        if (pedidos.isEmpty) {
          return const Center(child: Text('No hay solicitudes registradas.'));
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: pedidos.length,
          itemBuilder: (_, i) {
            final pedido = pedidos[i];

            return Card(
              child: ListTile(
                title: Text('Solicitud #${pedido.numero}'),
                subtitle: Text(
                  '${pedido.grupo} · ${pedido.prioridad}\n'
                  'Pendiente de asignar: ${pedido.pendienteAsignar}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _abrir(pedido),
              ),
            );
          },
        );
      },
    ),
  );
}

class _DatosFicha {
  const _DatosFicha(this.pedido, this.stock);

  final SolicitudInventario pedido;
  final List<UnidadStock> stock;
}

class SolicitudDetallePage extends StatefulWidget {
  const SolicitudDetallePage({
    super.key,
    required this.sesion,
    required this.repositorio,
    required this.pedidoId,
  });

  final AuthSession sesion;
  final SolicitudesRepository repositorio;
  final String pedidoId;

  @override
  State<SolicitudDetallePage> createState() => _SolicitudDetallePageState();
}

class _SolicitudDetallePageState extends State<SolicitudDetallePage> {
  late Future<_DatosFicha> _consulta = _leer();

  _DatosFicha? _anterior;

  bool _enviando = false;
  bool _recalcular = false;
  String? _error;

  bool get _esInventario =>
      widget.sesion.currentUser?.role == UserRole.inventory;

  // Recupera la ficha actual y su stock elegible.
  Future<_DatosFicha> _leer() async {
    final pedido = await widget.repositorio.obtener(widget.pedidoId);

    final stock = _esInventario && pedido.pendienteAsignar > 0
        ? await widget.repositorio.consultarElegibles(pedido)
        : <UnidadStock>[];

    return _anterior = _DatosFicha(pedido, stock);
  }

  void _actualizar() {
    if (_enviando) return;

    setState(() {
      _error = null;
      _recalcular = false;
      _consulta = _leer();
    });
  }

  // La reserva y el aviso se confirman en el backend.
  Future<void> _confirmar(String decision, List<String> ids) async {
    if (_enviando || _recalcular) return;

    setState(() {
      _enviando = true;
      _error = null;
    });

    try {
      await widget.repositorio.confirmar(
        pedidoId: widget.pedidoId,
        decision: decision,
        unidadesPropuestas: ids,
      );

      if (mounted) {
        setState(() {
          _recalcular = true;
          _consulta = _leer().then((datos) {
            if (mounted) {
              setState(() => _recalcular = false);
            }
            return datos;
          });
        });
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _error = '${e.message} Pulsa Recalcular propuesta.';
          _recalcular = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'No se pudo confirmar. Pulsa Recalcular propuesta.';
          _recalcular = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _enviando = false);
      }
    }
  }

  // Evita repetir Card, Padding y Column en cada sección.
  Widget _tarjeta(String titulo, List<Widget> contenido, {Key? key}) => Card(
    key: key,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...contenido,
        ],
      ),
    ),
  );

  Widget _propuesta(_DatosFicha datos) {
    final pendiente = datos.pedido.pendienteAsignar;

    if (pendiente <= 0) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Este pedido no tiene unidades pendientes de asignar.'),
        ),
      );
    }

    // take() limita automáticamente la selección al stock disponible.
    final propuesta = datos.stock.take(pendiente).toList();
    final faltante = pendiente - propuesta.length;
    final habilitado = !_enviando && !_recalcular;

    return _tarjeta('Propuesta FEFO', [
      Text('Unidades propuestas: ${propuesta.length}'),
      Text('Faltante previsto: $faltante'),
      const SizedBox(height: 8),
      Text(
        propuesta.isEmpty
            ? 'Stock cero. Solo es posible registrar el aviso.'
            : faltante > 0
            ? 'Stock parcial. Puedes aceptar o rechazar la propuesta.'
            : 'Hay stock suficiente para cubrir el saldo pendiente.',
      ),
      for (final unidad in propuesta)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(unidad.codigo),
          subtitle: Text(
            '${unidad.sedeId} · '
            '${unidad.vencimiento.day}/'
            '${unidad.vencimiento.month}/'
            '${unidad.vencimiento.year}',
          ),
        ),
      const SizedBox(height: 12),
      if (faltante == 0)
        const Text('Utiliza la confirmación de reserva completa de HU08.')
      else if (propuesta.isEmpty)
        FilledButton(
          key: const Key('t093-stock-cero'),
          onPressed: habilitado ? () => _confirmar('rechazar', const []) : null,
          child: const Text('Registrar aviso sin stock'),
        )
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              key: const Key('t093-aceptar'),
              onPressed:
                  habilitado &&
                      propuesta.every((unidad) => unidad.tieneIdentificador)
                  ? () => _confirmar(
                      'aceptar',
                      propuesta.map((unidad) => unidad.id).toList(),
                    )
                  : null,
              child: const Text('Aceptar propuesta'),
            ),
            OutlinedButton(
              key: const Key('t093-rechazar'),
              onPressed: habilitado
                  ? () => _confirmar('rechazar', const [])
                  : null,
              child: const Text('Rechazar propuesta'),
            ),
          ],
        ),
    ], key: const Key('t093-propuesta'));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ficha de solicitud'),
      actions: [
        IconButton(
          key: const Key('t093-recalcular'),
          tooltip: 'Recalcular propuesta',
          onPressed: _enviando ? null : _actualizar,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<_DatosFicha>(
      future: _consulta,
      builder: (context, snapshot) {
        final datos = snapshot.data ?? _anterior;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_enviando || snapshot.connectionState != ConnectionState.done)
              const LinearProgressIndicator(),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (snapshot.hasError)
              const Text(
                'No se pudo actualizar la ficha. '
                'Pulsa Recalcular propuesta.',
              ),
            if (datos == null &&
                snapshot.connectionState == ConnectionState.done)
              const Text('No se pudo cargar la solicitud.'),
            if (datos != null) ...[
              Text(
                'Solicitud #${datos.pedido.numero} · '
                '${datos.pedido.grupo}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),

              _tarjeta('Saldos actuales', [
                Text('Solicitadas: ${datos.pedido.cantidadSolicitada}'),
                Text('Despachadas: ${datos.pedido.cantidadDespachada}'),
                Text('Reservadas: ${datos.pedido.cantidadReservada}'),
                Text(
                  'Pendiente de asignar: '
                  '${datos.pedido.pendienteAsignar}',
                  key: const Key('t093-pendiente-asignar'),
                ),
                Text(
                  'Pendiente de entregar: '
                  '${datos.pedido.pendienteEntregar}',
                  key: const Key('t093-pendiente-entregar'),
                ),
              ]),

              _tarjeta('Avisos registrados', [
                if (datos.pedido.avisos.isEmpty)
                  const Text('No hay avisos registrados.'),
                for (final aviso in datos.pedido.avisos)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Faltante registrado: ${aviso.cantidadFaltante}',
                      key: const Key('t093-faltante-guardado'),
                    ),
                    subtitle: Text('Decisión: ${aviso.decision}'),
                  ),
              ]),

              if (_esInventario) _propuesta(datos),
            ],
          ],
        );
      },
    ),
  );
}
