const request = require('supertest');
const { makeApp, API_KEY } = require('./helpers');
const { failAllResult } = require('../src/scoring');

let ctx;
beforeEach(() => {
  ctx = makeApp();
});
afterEach(() => ctx.db.close());

const post = (path, body) => request(ctx.app).post(path).set('x-api-key', API_KEY).send(body);

/** Turns an /analyze response into the attempt record the game sends to /uat/score. */
function attemptFrom(result, attemptNo, timerExpired = false) {
  return {
    attempt_no: attemptNo,
    passphrase: 'froggy',
    password_hmac: result.password_hmac ?? null,
    entropy_bits: result.entropy_bits,
    strength_label: result.strength_label,
    timer_expired: timerExpired,
    waves: result.waves.map(({ wave, survived, cracked_by, ttc_seconds }) => ({ wave, survived, cracked_by, ttc_seconds })),
  };
}

function sessionRecord(attempts, extra = {}) {
  return {
    participant_code: 'P001',
    age_group: '13-15',
    mission_id: 'mission-1',
    started_at: '2026-12-08T09:00:00Z',
    ended_at: '2026-12-08T09:12:00Z',
    capsules_collected: 10,
    attempts,
    ...extra,
  };
}

describe('POST /uat/score', () => {
  test('stores the session, attempts and wave results; outcome comes from the last attempt', async () => {
    const weak = (await post('/analyze', { password: 'Froggy!23', passphrase: 'froggy' })).body;
    const strong = (await post('/analyze', { password: 'froggyK7#mQ2!xLp9&', passphrase: 'froggy' })).body;

    const res = await post('/uat/score', sessionRecord([attemptFrom(weak, 1), attemptFrom(strong, 2)]));
    expect(res.status).toBe(201);
    expect(res.body.session_id).toEqual(expect.any(Number));

    const session = ctx.db.prepare('SELECT * FROM session WHERE session_id = ?').get(res.body.session_id);
    expect(session).toMatchObject({ mission_id: 'mission-1', capsules_collected: 10, outcome: 'secured' });

    const attempts = ctx.db.prepare('SELECT * FROM attempt WHERE session_id = ? ORDER BY attempt_no').all(res.body.session_id);
    expect(attempts).toHaveLength(2);
    expect(attempts[0]).toMatchObject({ attempt_no: 1, strength_label: 'Weak', password_hmac: weak.password_hmac });

    const waves = ctx.db.prepare('SELECT COUNT(*) AS n FROM wave_result').get();
    expect(waves.n).toBe(6);
  });

  test('a timer-zero attempt with no password is stored with a null HMAC and a breached outcome', async () => {
    const res = await post('/uat/score', sessionRecord([attemptFrom(failAllResult(), 1, true)]));
    expect(res.status).toBe(201);
    const a = ctx.db.prepare('SELECT * FROM attempt').get();
    expect(a).toMatchObject({ password_hmac: null, timer_expired: 1, entropy_bits: 0 });
    expect(ctx.db.prepare('SELECT outcome FROM session').get().outcome).toBe('breached');
  });

  test('a missing password_hmac is stored as null (Roblox JSONEncode drops nil fields)', async () => {
    const attempt = attemptFrom(failAllResult(), 1, true);
    delete attempt.password_hmac;
    attempt.waves.forEach((w) => delete w.cracked_by);
    const res = await post('/uat/score', sessionRecord([attempt]));
    expect(res.status).toBe(201);
    expect(ctx.db.prepare('SELECT password_hmac FROM attempt').get().password_hmac).toBeNull();
  });

  test('repeat sessions reuse the participant, and repeated passwords match by HMAC', async () => {
    const r = (await post('/analyze', { password: 'Froggy!23', passphrase: 'froggy' })).body;
    await post('/uat/score', sessionRecord([attemptFrom(r, 1)]));
    await post('/uat/score', sessionRecord([attemptFrom(r, 1)], { started_at: '2026-12-09T09:00:00Z', ended_at: '2026-12-09T09:10:00Z' }));
    expect(ctx.db.prepare('SELECT COUNT(*) AS n FROM participant').get().n).toBe(1);
    expect(ctx.db.prepare('SELECT COUNT(*) AS n FROM session').get().n).toBe(2);
    const dupes = ctx.db.prepare('SELECT password_hmac, COUNT(*) AS n FROM attempt GROUP BY password_hmac').all();
    expect(dupes).toEqual([{ password_hmac: r.password_hmac, n: 2 }]);
  });

  test('nothing in the database holds a plaintext password', async () => {
    const r = (await post('/analyze', { password: 'froggySecret#99', passphrase: 'froggy' })).body;
    await post('/uat/score', sessionRecord([attemptFrom(r, 1)]));
    const tables = ['participant', 'session', 'attempt', 'wave_result', 'uat_score'];
    const dump = tables.map((t) => JSON.stringify(ctx.db.prepare(`SELECT * FROM ${t}`).all())).join();
    expect(dump).not.toContain('froggySecret#99');
    expect(dump.toLowerCase()).not.toContain('secret#99');
  });

  test.each([
    ['bad participant code', { participant_code: 'has space' }],
    ['capsules out of range', { capsules_collected: 11 }],
    ['bad time', { started_at: 'yesterday' }],
    ['no attempts', { attempts: [] }],
  ])('%s returns 400', async (_, override) => {
    const r = failAllResult();
    const res = await post('/uat/score', sessionRecord([attemptFrom(r, 1, true)], override));
    expect(res.status).toBe(400);
    expect(res.body.error).toBe('BAD_REQUEST');
  });

  test('a plaintext password in place of the HMAC is rejected', async () => {
    const a = { ...attemptFrom(failAllResult(), 1), password_hmac: 'froggy123' };
    const res = await post('/uat/score', sessionRecord([a]));
    expect(res.status).toBe(400);
    expect(ctx.db.prepare('SELECT COUNT(*) AS n FROM attempt').get().n).toBe(0);
  });

  test('wrong number of waves is rejected', async () => {
    const a = attemptFrom(failAllResult(), 1);
    a.waves.pop();
    const res = await post('/uat/score', sessionRecord([a]));
    expect(res.status).toBe(400);
  });
});
