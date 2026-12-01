import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fechaValida, sumarDias } from '../src/dates.mjs';

test('fechas civiles conservan el año exacto y rechazan desbordes de calendario', () => {
  for (const fecha of ['0001-01-01', '0099-12-31', '2000-02-29']) {
    assert.equal(fechaValida(fecha), true, fecha);
  }
  for (const fecha of ['0000-01-01', '1900-02-29', '2026-02-30', '09-11-2026']) {
    assert.equal(fechaValida(fecha), false, fecha);
  }
  assert.equal(sumarDias('0099-12-31', 1), '0100-01-01');
  assert.equal(sumarDias('2024-02-28', 2), '2024-03-01');
});
