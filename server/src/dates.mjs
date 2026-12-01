// Fechas civiles: comprobar el calendario evita aceptar 2026-02-30.
export function fechaValida(valor) {
  if (typeof valor !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(valor)) return false;
  const [anio, mes, dia] = valor.split('-').map(Number);
  const fecha = new Date(`${valor}T00:00:00.000Z`);
  return anio > 0 && fecha.getUTCFullYear() === anio &&
    fecha.getUTCMonth() === mes - 1 && fecha.getUTCDate() === dia;
}

export function fechaLocal(clock) {
  const fecha = new Date(clock());
  const anio = String(fecha.getFullYear()).padStart(4, '0');
  const mes = String(fecha.getMonth() + 1).padStart(2, '0');
  const dia = String(fecha.getDate()).padStart(2, '0');
  return `${anio}-${mes}-${dia}`;
}

// Suma días calendario a una fecha civil YYYY-MM-DD usando UTC: el horario de
// verano local no puede correr el resultado un día.
export function sumarDias(fecha, dias) {
  const calendario = new Date(`${fecha}T00:00:00.000Z`);
  calendario.setUTCDate(calendario.getUTCDate() + dias);
  return calendario.toISOString().slice(0, 10);
}
