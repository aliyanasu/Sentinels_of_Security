const { createApp } = require('../src/app');
const { openDb } = require('../src/db');
const { loadLists } = require('../src/wordlists');

const API_KEY = 'test-api-key-0123456789';
const HMAC_SECRET = 'test-hmac-secret-0123456789';
const lists = loadLists();

function makeApp() {
  const db = openDb(':memory:');
  const logs = [];
  const app = createApp({ apiKey: API_KEY, hmacSecret: HMAC_SECRET, db, lists, dictSize: 1024, log: (l) => logs.push(l) });
  return { app, db, logs };
}

module.exports = { makeApp, API_KEY, HMAC_SECRET };
