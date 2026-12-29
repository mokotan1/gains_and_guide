// Only non-secret settings may be embedded in a prebuilt Worker.
export function stagingBindings(env) {
  const ids = new Set();
  const bindings = {};
  for (const key of ['HYPERDRIVE', 'FOODS_DB', 'RECORDS_DB']) {
    const id = env['GG_' + key + '_ID'];
    if (!id || !/^[0-9a-f]{32}$/.test(id) || ids.has(id)) throw Error('Invalid or reused ' + key + ' ID');
    ids.add(id);
    bindings[key] = { type: 'hyperdrive', id };
  }
  const origins = new Set();
  for (const key of ['WEB_ORIGIN', 'RECORDS_AUTH_URL']) {
    const value = env['GG_' + key];
    const url = value && URL.parse(value);
    if (!url || url.protocol !== 'https:' || url.origin !== value || origins.has(value)) {
      throw Error('Expected a distinct HTTPS origin for ' + key);
    }
    origins.add(value);
    bindings[key] = { type: 'text', value };
  }
  return bindings;
}
