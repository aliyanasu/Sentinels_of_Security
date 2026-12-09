# Sentinels of Security

A Roblox serious game that teaches password security through consequence. The player recovers ten Data Capsules, locks them in a vault with a password, and watches three attack waves try to crack it.

This repository holds:

- `api/`: the **Security API** (Node.js, Express, SQLite). It scores a password, runs the three attack waves and stores anonymised evaluation data.
- `roblox/`: the Roblox game. Stage 1 builds the tiny planet in code, the springy Platformer-style movement on R6 (double jump, roll, long jump, air dash) and the hunt for the 10 Data Capsules; then the core loop runs (briefing, passphrase and timer, the three waves played one at a time against the vault, the outcome and debrief), with the live strength meter. **Setup steps: [`roblox/README.md`](roblox/README.md).**

## Security API

### Run it

You need Node.js 20 or newer (the LTS release is fine).

```bash
cd api
npm install
cp .env.example .env      # on Windows: copy .env.example .env
```

Open `api/.env` and set `API_KEY` and `HMAC_SECRET` to two different long random strings. This command prints one:

```bash
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

Then start the server and run the tests:

```bash
npm start      # http://localhost:3000
npm test       # unit and API tests (Jest + Supertest)
```

The SQLite database is created at `api/var/sos.db` on first start. `.env` and the database are in `.gitignore`, so neither is committed.

### Try it

Every request needs the `x-api-key` header, or the API answers 401.

```bash
curl http://localhost:3000/health -H "x-api-key: YOUR_KEY"

curl http://localhost:3000/analyze \
  -H "x-api-key: YOUR_KEY" -H "Content-Type: application/json" \
  -d '{"password": "Froggy!23", "passphrase": "froggy"}'
```

### Endpoints

| Endpoint | Request | Response |
|---|---|---|
| `GET /health` | none | `{status, version, dictionaries_loaded}` |
| `POST /analyze` | `{password, passphrase}` | `{entropy_bits, strength_label, ttc_seconds, waves[3], vault, password_hmac}` |
| `POST /uat/score` | session record (below) | `{session_id}` (201) |

`POST /analyze` is called **once per password**, when the player confirms (or the timer hits zero). It returns all three waves at once:

```json
{
  "entropy_bits": 29.66,
  "strength_label": "Weak",
  "ttc_seconds": 425.26,
  "waves": [
    { "wave": 1, "attack": "dictionary",  "survived": true,  "cracked_by": null,      "ttc_seconds": 42525.9 },
    { "wave": 2, "attack": "rules",       "survived": false, "cracked_by": "entropy", "ttc_seconds": 425.26 },
    { "wave": 3, "attack": "brute_force", "survived": false, "cracked_by": "entropy", "ttc_seconds": 0.43 }
  ],
  "vault": { "segments_left": 1, "outcome": "damaged", "capsules_kept": 4, "capsules_lost": 6 },
  "password_hmac": "3f9c…64 hex characters…"
}
```

`cracked_by` is `dictionary` (Wave 1 list), `rules` (Wave 2 list), `entropy` (below the wave's threshold) or `null` (survived).

Bad input returns HTTP 400 with `{error, message}`. The `message` is written to be shown to the player.

| `error` | When |
|---|---|
| `EMPTY` | Password is empty |
| `TOO_LONG` | Password is over 64 characters |
| `BAD_CHARS` | Anything other than printable ASCII (letters, digits, space, keyboard symbols) |
| `PASSPHRASE_MISSING` | Password does not contain the passphrase (case-insensitive, no substitutions) |
| `BAD_PASSPHRASE` | Passphrase is not 1 to 32 letters |
| `BAD_REQUEST`, `BAD_JSON` | Missing fields, wrong types, or broken JSON |

### Scoring rules

These follow the IEEE technical report, with the resolutions from the development plan.

- **Pool size R**: 26 lowercase + 26 uppercase + 10 digits + 32 symbols, counting only the classes present. Space counts as a symbol.
- **Entropy**: `E = L × log2(R)` (equation 1). The required passphrase counts as **one dictionary word** from a list of |D| = 1,024 words, so `E_eff = (L − |p|) × log2(R) + log2(1024)` (equation 2). The passphrase alone is worth 10 bits, whatever its length.
- **Wave 1, dictionary** (10⁴ guesses/s): fails if the lowercased password, or what is left after removing the passphrase, is in the top 1,000 list, or if `E_eff` < 28 bits.
- **Wave 2, rule-based** (10⁶ guesses/s): fails if any candidate built from the remainder is in the 50,000 list, or if `E_eff` < 36 bits. Candidates: as is, leading and trailing digits and symbols stripped, substitutions reversed (`@→a 0→o 1→i 3→e $→s`), and both orders of those two steps. Candidates under 3 characters are ignored.
- **Wave 3, brute force** (10⁹ guesses/s): fails if `E_eff` < 50 bits.
- **Time to crack**: on a list match, `rank / rate`. Otherwise `2^(E_eff − 1) / rate` (equation 3). The top-level `ttc_seconds` is the first wave that cracks the password, or Wave 3's time if none does.
- **Strength label**: Very Weak < 28, Weak 28–35, Fair 36–49, Strong 50–71, Very Strong 72+. Capped at Very Weak on a Wave 1 match and Weak on a Wave 2 match, so a cracked password never reads as strong.
- **Vault outcome**: 3 waves survived is **Secured** (10 capsules kept). 1 or 2 survived is **Damaged**, losing 3 capsules per failed wave (7 or 4 kept). 0 survived is **Breached** (all 10 lost).

### What the game server does itself

These rules live in the Roblox server script, not the API:

- **Timer zero** submits the current input automatically.
- **Empty input at timer zero, or input without the passphrase at timer zero**, scores 0 bits and fails all three waves. The game uses this result without calling the API, and sends `password_hmac: null` for that attempt to `/uat/score`. The shape is the same as an `/analyze` response; see `failAllResult()` in `api/src/scoring.js`.
- **HTTP failure**: retry once. If it fails again, show "Can't reach the vault server" and offer a retry. Never show a made-up result.
- **Retry** (default): the player retries the vault with a new passphrase, as a new attempt in the same session.
- **Passphrase choice**: a random word from `api/data/passphrases.txt` (1,024 words). The game should copy this list so |D| matches.

### Privacy

- Passwords are never stored or logged. `/analyze` returns `password_hmac`, an HMAC-SHA-256 of the exact password keyed with `HMAC_SECRET`. The game sends only this digest to `/uat/score`, so repeated passwords can be spotted across sessions without revealing them.
- The request log shows method, path, status, time and the first 8 characters of the HMAC. Request bodies are never logged.
- No personal data: players are identified by a participant code typed on the briefing screen.

### `POST /uat/score` body

```json
{
  "participant_code": "P001",
  "age_group": "13-15",
  "education_level": "secondary",
  "mission_id": "mission-1",
  "started_at": "2026-12-08T09:00:00Z",
  "ended_at": "2026-12-08T09:12:00Z",
  "capsules_collected": 10,
  "attempts": [
    {
      "attempt_no": 1,
      "passphrase": "froggy",
      "password_hmac": "3f9c…",
      "entropy_bits": 29.66,
      "strength_label": "Weak",
      "timer_expired": false,
      "waves": [
        { "wave": 1, "survived": true,  "cracked_by": null,      "ttc_seconds": 42525.9 },
        { "wave": 2, "survived": false, "cracked_by": "entropy", "ttc_seconds": 425.26 },
        { "wave": 3, "survived": false, "cracked_by": "entropy", "ttc_seconds": 0.43 }
      ]
    }
  ]
}
```

`age_group` and `education_level` are optional. A missing `password_hmac` or `cracked_by` is read as `null`, because Roblox's `JSONEncode` cannot write `null`. The session outcome is worked out from the last attempt.

### Database

SQLite, five tables (`api/src/db.js`): `participant`, `session`, `attempt`, `wave_result` and `uat_score`. Pre-test and post-test scores go in `uat_score`, one row per participant, imported from the questionnaires. Open `api/var/sos.db` with DB Browser for SQLite to inspect it.

### Helper scripts

- `npm run build:roblox` copies `data/passphrases.txt` into `roblox/src/server/Passphrases.luau`.
- `npm run roblox:secret` prints the API key in the forms Roblox's Secrets Store needs (see `roblox/README.md`, step 5).

### Word lists

See [`api/data/SOURCES.md`](api/data/SOURCES.md). The attack lists come from SecLists; `npm run build:wordlists` rebuilds them from the Kaggle Bruteforce Database or any other ranked list.

### Project layout

```
api/
  src/scoring.js     entropy, waves, labels, vault outcome (pure functions)
  src/validate.js    request validation and error codes
  src/hmac.js        HMAC-SHA-256 and constant-time key check
  src/db.js          SQLite schema and session storage
  src/app.js         Express routes
  src/server.js      reads .env, loads lists, starts the server
  data/              word lists
  scripts/           word list builder
  test/              Jest tests
```
