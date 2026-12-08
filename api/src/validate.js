const { containsPassphrase, LABELS } = require('./scoring');

const MAX_PASSWORD = 64;
const PRINTABLE_ASCII = /^[\x20-\x7e]+$/;
const PASSPHRASE = /^[a-zA-Z]{1,32}$/;

class ValidationError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

/** Validates a POST /analyze body. Throws ValidationError; returns { password, passphrase }. */
function validateAnalyze(body) {
  if (!body || typeof body !== 'object') {
    throw new ValidationError('BAD_REQUEST', 'Send a JSON object with password and passphrase.');
  }
  const { password, passphrase } = body;
  if (typeof password !== 'string' || typeof passphrase !== 'string') {
    throw new ValidationError('BAD_REQUEST', 'password and passphrase must both be strings.');
  }
  if (!PASSPHRASE.test(passphrase)) {
    throw new ValidationError('BAD_PASSPHRASE', 'passphrase must be 1 to 32 letters.');
  }
  if (password.length === 0) {
    throw new ValidationError('EMPTY', 'Password is empty.');
  }
  if (password.length > MAX_PASSWORD) {
    throw new ValidationError('TOO_LONG', `Password must be at most ${MAX_PASSWORD} characters.`);
  }
  if (!PRINTABLE_ASCII.test(password)) {
    throw new ValidationError('BAD_CHARS', 'Use only letters, digits, spaces and keyboard symbols.');
  }
  if (!containsPassphrase(password, passphrase)) {
    throw new ValidationError('PASSPHRASE_MISSING', `Your password must contain the word "${passphrase}".`);
  }
  return { password, passphrase };
}

const isInt = (v, min, max) => Number.isInteger(v) && v >= min && v <= max;
const isNum = (v) => typeof v === 'number' && Number.isFinite(v) && v >= 0;
const isStr = (v, max) => typeof v === 'string' && v.length > 0 && v.length <= max;
const isTime = (v) => isStr(v, 40) && !Number.isNaN(Date.parse(v));
const CRACKED_BY = new Set(['dictionary', 'rules', 'entropy', null]);

/** Validates a POST /uat/score body. Throws ValidationError on the first problem found. */
function validateUatScore(body) {
  const fail = (msg) => {
    throw new ValidationError('BAD_REQUEST', msg);
  };
  if (!body || typeof body !== 'object') fail('Send a JSON object.');
  const b = body;
  if (!isStr(b.participant_code, 32) || !/^[A-Za-z0-9_-]+$/.test(b.participant_code)) {
    fail('participant_code must be 1 to 32 letters, digits, - or _.');
  }
  if (b.age_group !== undefined && !isStr(b.age_group, 32)) fail('age_group must be a short string.');
  if (b.education_level !== undefined && !isStr(b.education_level, 64)) fail('education_level must be a short string.');
  if (!isStr(b.mission_id, 64)) fail('mission_id is required.');
  if (!isTime(b.started_at) || !isTime(b.ended_at)) fail('started_at and ended_at must be ISO 8601 times.');
  if (!isInt(b.capsules_collected, 0, 10)) fail('capsules_collected must be 0 to 10.');
  if (!Array.isArray(b.attempts) || b.attempts.length === 0 || b.attempts.length > 50) {
    fail('attempts must be a list of 1 to 50 attempts.');
  }
  b.attempts.forEach((a, i) => {
    const at = `attempts[${i}]`;
    if (!a || typeof a !== 'object') fail(`${at} must be an object.`);
    if (!isInt(a.attempt_no, 1, 1000)) fail(`${at}.attempt_no must be a positive integer.`);
    if (!PASSPHRASE.test(a.passphrase || '')) fail(`${at}.passphrase must be 1 to 32 letters.`);
    // Roblox's JSONEncode cannot write null, so a missing password_hmac means null.
    if (a.password_hmac === undefined) a.password_hmac = null;
    if (a.password_hmac !== null && !/^[0-9a-f]{64}$/.test(a.password_hmac || '')) {
      fail(`${at}.password_hmac must be a 64-character hex digest, or null when no password was sent.`);
    }
    if (!isNum(a.entropy_bits)) fail(`${at}.entropy_bits must be a number.`);
    if (!LABELS.includes(a.strength_label)) fail(`${at}.strength_label must be one of ${LABELS.join(', ')}.`);
    if (typeof a.timer_expired !== 'boolean') fail(`${at}.timer_expired must be true or false.`);
    if (!Array.isArray(a.waves) || a.waves.length !== 3) fail(`${at}.waves must hold the 3 wave results.`);
    a.waves.forEach((w, j) => {
      const wt = `${at}.waves[${j}]`;
      if (!w || typeof w !== 'object') fail(`${wt} must be an object.`);
      if (w.wave !== j + 1) fail(`${wt}.wave must be ${j + 1}.`);
      if (typeof w.survived !== 'boolean') fail(`${wt}.survived must be true or false.`);
      if (!CRACKED_BY.has(w.cracked_by === undefined ? null : w.cracked_by)) {
        fail(`${wt}.cracked_by must be dictionary, rules, entropy or null.`);
      }
      if (!isNum(w.ttc_seconds)) fail(`${wt}.ttc_seconds must be a number.`);
    });
  });
  return b;
}

module.exports = { ValidationError, validateAnalyze, validateUatScore, MAX_PASSWORD };
