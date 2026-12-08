const request = require('supertest');
const { makeApp, API_KEY, HMAC_SECRET } = require('./helpers');
const { passwordHmac } = require('../src/hmac');

let ctx;
beforeEach(() => {
  ctx = makeApp();
});
afterEach(() => ctx.db.close());

const post = (path, body) => request(ctx.app).post(path).set('x-api-key', API_KEY).send(body);
const analyze = (password, passphrase = 'froggy') => post('/analyze', { password, passphrase });

describe('API key', () => {
  test('missing key returns 401', async () => {
    const res = await request(ctx.app).get('/health');
    expect(res.status).toBe(401);
    expect(res.body.error).toBe('UNAUTHORIZED');
  });

  test('wrong key returns 401', async () => {
    const res = await request(ctx.app).post('/analyze').set('x-api-key', 'nope').send({ password: 'froggy', passphrase: 'froggy' });
    expect(res.status).toBe(401);
  });
});

describe('GET /health', () => {
  test('reports status, version and loaded lists', async () => {
    const res = await request(ctx.app).get('/health').set('x-api-key', API_KEY);
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      status: 'ok',
      dictionaries_loaded: { top1000: 1000, passphrases: 1024 },
    });
    expect(res.body.dictionaries_loaded.rules).toBeGreaterThanOrEqual(50000);
  });
});

describe('POST /analyze', () => {
  test('returns all three waves, the vault outcome and an HMAC in one call', async () => {
    const res = await analyze('Froggy!23');
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      entropy_bits: 29.66,
      strength_label: 'Weak',
      vault: { segments_left: 1, outcome: 'damaged', capsules_kept: 4, capsules_lost: 6 },
    });
    expect(res.body.waves).toHaveLength(3);
    expect(res.body.waves[0]).toMatchObject({ wave: 1, attack: 'dictionary', survived: true, cracked_by: null });
    expect(res.body.waves[1]).toMatchObject({ wave: 2, attack: 'rules', survived: false, cracked_by: 'entropy' });
    expect(res.body.ttc_seconds).toBe(res.body.waves[1].ttc_seconds);
  });

  test('password_hmac is HMAC-SHA-256 of the exact password, and the password is not echoed', async () => {
    const res = await analyze('Froggy!23');
    expect(res.body.password_hmac).toBe(passwordHmac('Froggy!23', HMAC_SECRET));
    expect(res.body.password_hmac).toMatch(/^[0-9a-f]{64}$/);
    expect(JSON.stringify(res.body)).not.toContain('Froggy!23');
  });

  test('the same password always gives the same HMAC; a different case does not', async () => {
    const a = await analyze('Froggy!23');
    const b = await analyze('Froggy!23');
    const c = await analyze('froggy!23');
    expect(a.body.password_hmac).toBe(b.body.password_hmac);
    expect(c.body.password_hmac).not.toBe(a.body.password_hmac);
  });

  test('the log line carries the HMAC prefix and never the password', async () => {
    await analyze('Froggy!23');
    const line = ctx.logs.find((l) => l.includes('/analyze'));
    expect(line).toMatch(/POST \/analyze 200 .*hmac=[0-9a-f]{8}$/);
    expect(ctx.logs.join('\n')).not.toContain('Froggy!23');
  });

  test('passphrase only fails all three waves', async () => {
    const res = await analyze('froggy');
    expect(res.body.waves.every((w) => !w.survived)).toBe(true);
    expect(res.body.vault.outcome).toBe('breached');
  });

  test('passphrase plus 12 random mixed characters survives all three waves', async () => {
    const res = await analyze('froggy#Qm7!vX2p$Lz');
    expect(res.body.waves.every((w) => w.survived)).toBe(true);
    expect(res.body.vault.outcome).toBe('secured');
  });

  test('a 64-character password is accepted', async () => {
    const res = await analyze(`froggy${'x'.repeat(58)}`);
    expect(res.status).toBe(200);
  });

  test('responds well under 2 seconds', async () => {
    const start = Date.now();
    await analyze('froggyK7#mQ2!xLp9&');
    expect(Date.now() - start).toBeLessThan(2000);
  });

  test.each([
    ['empty password', { password: '', passphrase: 'froggy' }, 'EMPTY'],
    ['65 characters', { password: `froggy${'x'.repeat(59)}`, passphrase: 'froggy' }, 'TOO_LONG'],
    ['non-ASCII characters', { password: 'froggyé123', passphrase: 'froggy' }, 'BAD_CHARS'],
    ['a tab character', { password: 'froggy\t123', passphrase: 'froggy' }, 'BAD_CHARS'],
    ['password without the passphrase', { password: 'Fr0ggy!23', passphrase: 'froggy' }, 'PASSPHRASE_MISSING'],
    ['missing password', { passphrase: 'froggy' }, 'BAD_REQUEST'],
    ['number as password', { password: 123456, passphrase: 'froggy' }, 'BAD_REQUEST'],
    ['missing passphrase', { password: 'froggy' }, 'BAD_REQUEST'],
    ['passphrase with digits', { password: 'froggy1', passphrase: 'froggy1' }, 'BAD_PASSPHRASE'],
  ])('%s returns 400 %s', async (_, body, code) => {
    const res = await post('/analyze', body);
    expect(res.status).toBe(400);
    expect(res.body.error).toBe(code);
    expect(typeof res.body.message).toBe('string');
  });

  test('malformed JSON returns 400 BAD_JSON', async () => {
    const res = await request(ctx.app)
      .post('/analyze')
      .set('x-api-key', API_KEY)
      .set('Content-Type', 'application/json')
      .send('{"password": ');
    expect(res.status).toBe(400);
    expect(res.body.error).toBe('BAD_JSON');
  });

  test('unknown route returns 404', async () => {
    const res = await request(ctx.app).get('/nope').set('x-api-key', API_KEY);
    expect(res.status).toBe(404);
  });
});
