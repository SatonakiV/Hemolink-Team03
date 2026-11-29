import { randomUUID } from 'node:crypto';
import { GRUPOS_ABO, FACTORES_RH } from './blood-groups.mjs';
import { fechaValida } from './dates.mjs';
import {
  calcularSaldosPedido, calcularSaldosPedidoConReservas, obtenerReservasPedido, obtenerReservasPorPedido,
} from './order-balances.mjs';

const CLAVE_CONFIRMACION = /^[A-Za-z0-9_-]{16,64}$/;

export class SolicitudError extends Error {
  constructor(status, message, errors) {
    super(message);
    this.status = status;
    this.errors = errors;
  }
}

export function validarSolicitud(datos) {
  const errors = {};
  if (!datos || typeof datos !== 'object' || Array.isArray(datos)) {
    throw new SolicitudError(400, 'Revisa los datos de la solicitud.', {
      solicitud: 'Ingresa un cuerpo válido.',
    });
  }

  const grupoAbo = typeof datos.grupoAbo === 'string' ? datos.grupoAbo.trim().toUpperCase() : '';
  if (!GRUPOS_ABO.includes(grupoAbo)) {
    errors.grupoAbo = 'Ingresa un grupo ABO válido (A, B, AB u O).';
  }

  const factorRh = typeof datos.factorRh === 'string' ? datos.factorRh.trim().toLowerCase() : '';
  if (!FACTORES_RH.includes(factorRh)) {
    errors.factorRh = 'Ingresa un factor Rh válido (positivo o negativo).';
  }

  const rawCantidad = datos.cantidadSolicitada ?? datos.cantidad;
  if (!Number.isSafeInteger(rawCantidad) || rawCantidad <= 0) {
    errors.cantidad = 'La cantidad solicitada debe ser un entero positivo.';
  }

  const prioridad = typeof datos.prioridad === 'string' ? datos.prioridad.trim().toLowerCase() : '';
  if (prioridad !== 'urgente' && prioridad !== 'normal') {
    errors.prioridad = 'La prioridad debe ser urgente o normal.';
  }

  const { claveConfirmacion } = datos;
  if (claveConfirmacion !== undefined &&
      (typeof claveConfirmacion !== 'string' || !CLAVE_CONFIRMACION.test(claveConfirmacion))) {
    errors.claveConfirmacion = 'La clave de confirmación no es válida.';
  }

  if (Object.keys(errors).length > 0) {
    throw new SolicitudError(400, 'Revisa los datos de la solicitud.', errors);
  }

  return {
    grupoAbo,
    factorRh,
    cantidadSolicitada: rawCantidad,
    prioridad,
    ...(claveConfirmacion !== undefined ? { claveConfirmacion } : {}),
  };
}

export function compararSolicitudes(a, b) {
  const pesoPrioridad = p => (p?.toLowerCase() === 'urgente' ? 0 : 1);
  const prioridadDiff = pesoPrioridad(a.prioridad) - pesoPrioridad(b.prioridad);
  if (prioridadDiff !== 0) return prioridadDiff;

  const fechaA = a.fechaRegistro || '';
  const fechaB = b.fechaRegistro || '';
  const fechaDiff = fechaA.localeCompare(fechaB);
  if (fechaDiff !== 0) return fechaDiff;

  return (a.id || '').localeCompare(b.id || '', 'en');
}

export function ordenarBandeja(solicitudes) {
  return [...solicitudes].sort(compararSolicitudes);
}

function solicitudPublica(pedido) {
  const { claveConfirmacion, ...item } = pedido;
  return item;
}

export function confirmarSolicitud(db, user, datos, opciones) {
  const previa = datos.claveConfirmacion && db.records.find(r =>
    r.module === 'requests' && r.scopeId === user.hospitalId && r.claveConfirmacion === datos.claveConfirmacion);
  if (previa) {
    if (previa.grupoAbo !== datos.grupoAbo || previa.factorRh !== datos.factorRh ||
        previa.cantidadSolicitada !== datos.cantidadSolicitada || previa.prioridad !== datos.prioridad) {
      throw new SolicitudError(409, 'La clave de confirmación ya se usó con otros datos.');
    }
    return { item: solicitudPublica(previa), existente: true };
  }

  const creada = crearSolicitud(db, user, datos, opciones);
  return { item: solicitudPublica(creada), existente: false };
}

export function crearSolicitud(db, user, datosValidados, { id, ahora, fecha } = {}) {
  const solicitudes = db.records.filter(r => r.module === 'requests' && typeof r.numero === 'number');
  const maxNumero = solicitudes.reduce((max, r) => (r.numero > max ? r.numero : max), 0);
  const numero = maxNumero + 1;

  const saldos = calcularSaldosPedido({
    cantidadSolicitada: datosValidados.cantidadSolicitada,
    cantidadDespachada: 0,
    cantidadReservada: 0,
  });

  const solicitudId = id || randomUUID();
  const item = {
    id: solicitudId,
    numero,
    module: 'requests',
    scopeId: user.hospitalId,
    hospitalId: user.hospitalId,
    responsableId: user.id,
    grupoAbo: datosValidados.grupoAbo,
    factorRh: datosValidados.factorRh,
    prioridad: datosValidados.prioridad,
    fecha: fecha || ahora?.slice(0, 10),
    fechaRegistro: ahora || new Date().toISOString(),
    ...(datosValidados.claveConfirmacion ? { claveConfirmacion: datosValidados.claveConfirmacion } : {}),
    ...saldos,
    label: `Solicitud #${numero} · ${datosValidados.grupoAbo}${datosValidados.factorRh === 'positivo' ? '+' : '-'} (${datosValidados.prioridad})`,
  };

  db.records.push(item);
  return item;
}

function reservasConVencimientoValido(reservas) {
  return reservas.filter(reserva => fechaValida(reserva.fechaVencimiento));
}

function saldosParaConsulta(pedido, reservas, hoy) {
  if (hoy && typeof pedido.cantidadSolicitada === 'number') {
    try {
      return calcularSaldosPedidoConReservas({
        cantidadSolicitada: pedido.cantidadSolicitada,
        cantidadDespachada: pedido.cantidadDespachada ?? 0,
        reservas: reservasConVencimientoValido(reservas),
        hoy,
      });
    } catch {
      // Conservar los saldos guardados si los datos históricos no permiten recalcular.
    }
  }
  return {
    cantidadSolicitada: pedido.cantidadSolicitada,
    cantidadDespachada: pedido.cantidadDespachada ?? 0,
    cantidadReservada: pedido.cantidadReservada ?? 0,
    pendienteAsignar: pedido.pendienteAsignar ?? pedido.cantidadSolicitada,
    pendienteEntregar: pedido.pendienteEntregar ?? pedido.cantidadSolicitada,
    estado: pedido.estado ?? 'pendiente',
  };
}

export function listarSolicitudes(db, user, hoy) {
  const pedidos = db.records.filter(r =>
    r.module === 'requests' && (user.role === 'inventory' || r.scopeId === user.hospitalId));
  if (pedidos.length === 0) return [];
  const reservas = obtenerReservasPorPedido(db, pedidos);
  return ordenarBandeja(pedidos).map(pedido => ({
    ...solicitudPublica(pedido),
    ...saldosParaConsulta(pedido, reservas.get(pedido.id), hoy),
  }));
}

export function obtenerFichaSolicitud(db, user, id, { hoy } = {}) {
  const pedido = db.records.find(r => r.module === 'requests' && r.id === id);
  if (!pedido) {
    throw new SolicitudError(404, 'Solicitud no encontrada.');
  }

  if (user.role === 'hospital' && pedido.scopeId !== user.hospitalId && pedido.hospitalId !== user.hospitalId) {
    throw new SolicitudError(404, 'Solicitud no encontrada.');
  }

  if (user.role !== 'hospital' && user.role !== 'inventory') {
    throw new SolicitudError(403, 'Tu perfil no puede consultar solicitudes.');
  }

  const reservas = reservasConVencimientoValido(obtenerReservasPedido(db, pedido));

  const avisos = db.records.filter(r =>
    (r.module === 'notices' || r.module === 'avisos') &&
    r.pedidoId === id,
  );

  const despachos = db.records.filter(r =>
    r.module === 'dispatches' &&
    r.pedidoId === id,
  );

  return {
    ...solicitudPublica(pedido),
    ...saldosParaConsulta(pedido, reservas, hoy),
    reservas: hoy ? reservas.filter(reserva => hoy < reserva.fechaVencimiento) : reservas,
    avisos,
    despachos,
  };
}
