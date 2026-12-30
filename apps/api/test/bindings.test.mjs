import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import test from 'node:test';
import { stagingBindings } from '../scripts/bindings.mjs';

const settings = {
  GG_FOODS_DB_ID: '2'.repeat(32), GG_RECORDS_DB_ID: '3'.repeat(32),
  GG_WEB_ORIGIN: 'https://web.example.test', GG_RECORDS_AUTH_URL: 'https://auth.example.test',
};

test('only the two isolated database bindings and public origins are packaged', () => {
  const bindings = stagingBindings(settings);
  assert.deepEqual(Object.keys(bindings).sort(), ['FOODS_DB', 'RECORDS_AUTH_URL', 'RECORDS_DB', 'WEB_ORIGIN']);
  assert.deepEqual(stagingBindings({ ...settings, GG_HYPERDRIVE_ID: '1'.repeat(32) }), bindings);
  for (const key of Object.keys(settings)) {
    assert.throws(() => stagingBindings({ ...settings, [key]: '' }));
  }
  assert.throws(() => stagingBindings({ ...settings, GG_RECORDS_DB_ID: settings.GG_FOODS_DB_ID }));
  assert.throws(() => stagingBindings({ ...settings, GG_WEB_ORIGIN: settings.GG_RECORDS_AUTH_URL }));
});

test('a fixture build accepts a public P-256 key and rejects mixed or private credentials', () => {
  const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  const pem = publicKey.export({ type: 'spki', format: 'pem' });
  const env = { ...settings, GG_RECORDS_AUTH_URL: '', GG_STAGING_TEST_SPKI: pem };
  const bindings = stagingBindings(env);
  assert.equal(bindings.STAGING_TEST_SPKI.value, pem.trim());
  assert.ok(!('RECORDS_AUTH_URL' in bindings));
  assert.throws(() => stagingBindings({ ...settings, GG_STAGING_TEST_SPKI: pem }));
  assert.throws(() => stagingBindings({ ...env,
    GG_STAGING_TEST_SPKI: privateKey.export({ type: 'pkcs8', format: 'pem' }),
  }));
});
