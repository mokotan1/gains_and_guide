import { createPublicKey } from 'node:crypto';

// Only non-secret settings may be embedded in a prebuilt Worker.
export function stagingBindings(env) {
  const ids = new Set();
  const bindings = {};
  for (const key of ['FOODS_DB', 'RECORDS_DB']) {
    const id = env['GG_' + key + '_ID'];
    if (!id || !/^[0-9a-f]{32}$/.test(id) || ids.has(id)) throw Error('Invalid or reused ' + key + ' ID');
    ids.add(id);
    bindings[key] = { type: 'hyperdrive', id };
  }
  const origins = new Set();
  for (const key of ['WEB_ORIGIN', 'RECORDS_AUTH_URL']) {
    const value = env['GG_' + key];
    if (key === 'RECORDS_AUTH_URL' && env.GG_STAGING_TEST_SPKI) {
      const pem = env.GG_STAGING_TEST_SPKI.trim();
      if (value || !/^-----BEGIN PUBLIC KEY-----\n[A-Za-z0-9+/=\n]+\n-----END PUBLIC KEY-----$/.test(pem)
          || createPublicKey(pem).asymmetricKeyDetails?.namedCurve !== 'prime256v1') {
        throw Error('Synthetic staging requires only a P-256 public key');
      }
      bindings.STAGING_TEST_SPKI = { type: 'text', value: pem };
      continue;
    }
    const url = value && URL.parse(value);
    if (!url || url.protocol !== 'https:' || url.origin !== value || origins.has(value)) {
      throw Error('Expected a distinct HTTPS origin for ' + key);
    }
    origins.add(value);
    bindings[key] = { type: 'text', value };
  }
  return bindings;
}
