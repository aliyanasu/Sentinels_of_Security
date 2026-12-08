require('dotenv').config({ quiet: true });
const { createApp } = require('./app');
const { openDb } = require('./db');
const { loadLists } = require('./wordlists');

function required(name) {
  const value = process.env[name];
  if (!value || value.length < 16) {
    console.error(`Set ${name} in api/.env (at least 16 characters). See .env.example.`);
    process.exit(1);
  }
  return value;
}

const apiKey = required('API_KEY');
const hmacSecret = required('HMAC_SECRET');
const port = Number(process.env.PORT || 3000);
const dbPath = process.env.DB_PATH || './var/sos.db';
const dictSize = Number(process.env.PASSPHRASE_DICT_SIZE || 1024);

const lists = loadLists();
const db = openDb(dbPath);
const app = createApp({
  apiKey,
  hmacSecret,
  db,
  lists,
  dictSize,
  log: (line) => console.log(`${new Date().toISOString()} ${line}`),
});

app.listen(port, () => {
  console.log(`Security API listening on http://localhost:${port}`);
  console.log(`Lists: top1000=${lists.top1000.size} rules=${lists.rules.size} passphrases=${lists.passphrases.length}`);
  console.log(`Database: ${dbPath}`);
});
