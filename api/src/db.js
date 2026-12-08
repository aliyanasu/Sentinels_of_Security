const fs = require('fs');
const path = require('path');
const Database = require('better-sqlite3');
const { vaultOutcome } = require('./scoring');

const SCHEMA = `
CREATE TABLE IF NOT EXISTS participant (
  participant_id   INTEGER PRIMARY KEY,
  participant_code TEXT NOT NULL UNIQUE,
  age_group        TEXT,
  education_level  TEXT,
  created_at       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE TABLE IF NOT EXISTS session (
  session_id         INTEGER PRIMARY KEY,
  participant_id     INTEGER NOT NULL REFERENCES participant(participant_id),
  mission_id         TEXT NOT NULL,
  started_at         TEXT NOT NULL,
  ended_at           TEXT NOT NULL,
  capsules_collected INTEGER NOT NULL CHECK (capsules_collected BETWEEN 0 AND 10),
  outcome            TEXT NOT NULL CHECK (outcome IN ('secured', 'damaged', 'breached'))
);

CREATE TABLE IF NOT EXISTS attempt (
  attempt_id     INTEGER PRIMARY KEY,
  session_id     INTEGER NOT NULL REFERENCES session(session_id),
  attempt_no     INTEGER NOT NULL,
  passphrase     TEXT NOT NULL,
  password_hmac  TEXT,
  entropy_bits   REAL NOT NULL,
  strength_label TEXT NOT NULL,
  timer_expired  INTEGER NOT NULL CHECK (timer_expired IN (0, 1)),
  UNIQUE (session_id, attempt_no)
);

CREATE TABLE IF NOT EXISTS wave_result (
  result_id   INTEGER PRIMARY KEY,
  attempt_id  INTEGER NOT NULL REFERENCES attempt(attempt_id),
  wave_number INTEGER NOT NULL CHECK (wave_number BETWEEN 1 AND 3),
  survived    INTEGER NOT NULL CHECK (survived IN (0, 1)),
  cracked_by  TEXT CHECK (cracked_by IN ('dictionary', 'rules', 'entropy')),
  ttc_seconds REAL NOT NULL
);

CREATE TABLE IF NOT EXISTS uat_score (
  score_id        INTEGER PRIMARY KEY,
  participant_id  INTEGER NOT NULL UNIQUE REFERENCES participant(participant_id),
  pre_test_score  REAL,
  post_test_score REAL,
  completed       INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1))
);

CREATE INDEX IF NOT EXISTS idx_attempt_hmac ON attempt(password_hmac);
`;

/** Opens (and creates if needed) the evaluation database. Use ':memory:' in tests. */
function openDb(file) {
  if (file !== ':memory:') fs.mkdirSync(path.dirname(file), { recursive: true });
  const db = new Database(file);
  db.pragma('journal_mode = WAL');
  db.pragma('foreign_keys = ON');
  db.exec(SCHEMA);
  return db;
}

/**
 * Stores one game session with its attempts and wave results in a single transaction.
 * The session outcome is the vault outcome of the last attempt. Returns the session_id.
 */
function saveSession(db, record) {
  const upsertParticipant = db.prepare(`
    INSERT INTO participant (participant_code, age_group, education_level)
    VALUES (@participant_code, @age_group, @education_level)
    ON CONFLICT (participant_code) DO UPDATE SET
      age_group = COALESCE(excluded.age_group, participant.age_group),
      education_level = COALESCE(excluded.education_level, participant.education_level)
    RETURNING participant_id`);
  const insertSession = db.prepare(`
    INSERT INTO session (participant_id, mission_id, started_at, ended_at, capsules_collected, outcome)
    VALUES (?, ?, ?, ?, ?, ?)`);
  const insertAttempt = db.prepare(`
    INSERT INTO attempt (session_id, attempt_no, passphrase, password_hmac, entropy_bits, strength_label, timer_expired)
    VALUES (?, ?, ?, ?, ?, ?, ?)`);
  const insertWave = db.prepare(`
    INSERT INTO wave_result (attempt_id, wave_number, survived, cracked_by, ttc_seconds)
    VALUES (?, ?, ?, ?, ?)`);

  const tx = db.transaction((r) => {
    const { participant_id } = upsertParticipant.get({
      participant_code: r.participant_code,
      age_group: r.age_group ?? null,
      education_level: r.education_level ?? null,
    });
    const last = r.attempts[r.attempts.length - 1];
    const outcome = vaultOutcome(last.waves).outcome;
    const sessionId = insertSession.run(
      participant_id, r.mission_id, r.started_at, r.ended_at, r.capsules_collected, outcome,
    ).lastInsertRowid;
    for (const a of r.attempts) {
      const attemptId = insertAttempt.run(
        sessionId, a.attempt_no, a.passphrase.toLowerCase(), a.password_hmac,
        a.entropy_bits, a.strength_label, a.timer_expired ? 1 : 0,
      ).lastInsertRowid;
      for (const w of a.waves) {
        insertWave.run(attemptId, w.wave, w.survived ? 1 : 0, w.cracked_by ?? null, w.ttc_seconds);
      }
    }
    return Number(sessionId);
  });
  return tx(record);
}

module.exports = { openDb, saveSession, SCHEMA };
