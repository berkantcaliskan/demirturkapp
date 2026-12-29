import assert from 'node:assert/strict'
import test from 'node:test'
import { normalizePhone } from '../../supabase/functions/_shared/phone.ts'

test('Turkish numbers are accepted with and without the country code', () => {
  for (const value of ['5305524454', '0530 552 44 54', '905305524454', '00905305524454', '+90 530 552 44 54', '+90 0530 552 44 54'])
    assert.equal(normalizePhone(value), '+905305524454', value)
  for (const value of ['', '1234', '+902125524454', '+90530552445', '2125524454']) assert.equal(normalizePhone(value), null, value)
})

test('Foreign numbers need a country code and never turn into a Turkish number', () => {
  assert.equal(normalizePhone('+49 1512 3456789'), '+4915123456789')
  assert.equal(normalizePhone('004915123456789'), '+4915123456789')
  assert.equal(normalizePhone('+53 51234567'), '+5351234567')
  for (const value of ['4915123456789', '+0123456789', '+1234567', `+${'1'.repeat(16)}`]) assert.equal(normalizePhone(value), null, value)
})
