const express = require('express');
const { analyze } = require('./scoring');
const { ValidationError, validateAnalyze, validateUatScore } = require('./validate');
const { passwordHmac, safeEqual } = require('./hmac');
const { saveSession } = require('./db');
const { version } = require('../package.json');

/**
 * Builds the Express app.
 * opts = { apiKey, hmacSecret, db, lists: { top1000, rules, passphrases }, dictSize, log }
 */
function createApp(opts) {
  const { apiKey, hmacSecret, db, lists, dictSize } = opts;
  const log = opts.log || (() => {});
  const app = express();
  app.disable('x-powered-by');

  // Request log: method, path, status and time only. Bodies are never logged.
  app.use((req, res, next) => {
    const start = process.hrtime.bigint();
    res.on('finish', () => {
      const ms = Number(process.hrtime.bigint() - start) / 1e6;
      const extra = res.locals.hmacPrefix ? ` hmac=${res.locals.hmacPrefix}` : '';
      log(`${req.method} ${req.path} ${res.statusCode} ${ms.toFixed(1)}ms${extra}`);
    });
    next();
  });

  app.use((req, res, next) => {
    const key = req.get('x-api-key');
    if (!key || !safeEqual(key, apiKey)) {
      return res.status(401).json({ error: 'UNAUTHORIZED', message: 'Missing or wrong x-api-key header.' });
    }
    return next();
  });

  app.use(express.json({ limit: '64kb' }));

  app.get('/health', (req, res) => {
    res.json({
      status: 'ok',
      version,
      dictionaries_loaded: {
        top1000: lists.top1000.size,
        rules: lists.rules.size,
        passphrases: lists.passphrases.length,
      },
    });
  });

  app.post('/analyze', (req, res) => {
    const { password, passphrase } = validateAnalyze(req.body);
    const result = analyze(password, passphrase, lists, dictSize);
    const hmac = passwordHmac(password, hmacSecret);
    res.locals.hmacPrefix = hmac.slice(0, 8);
    res.json({ ...result, password_hmac: hmac });
  });

  app.post('/uat/score', (req, res) => {
    const record = validateUatScore(req.body);
    const sessionId = saveSession(db, record);
    res.status(201).json({ session_id: sessionId });
  });

  app.use((req, res) => {
    res.status(404).json({ error: 'NOT_FOUND', message: `No route for ${req.method} ${req.path}.` });
  });

  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    if (err instanceof ValidationError) {
      return res.status(400).json({ error: err.code, message: err.message });
    }
    if (err.type === 'entity.parse.failed') {
      return res.status(400).json({ error: 'BAD_JSON', message: 'Request body is not valid JSON.' });
    }
    if (err.type === 'entity.too.large') {
      return res.status(413).json({ error: 'TOO_LARGE', message: 'Request body is too large.' });
    }
    log(`error: ${err.message}`);
    return res.status(500).json({ error: 'SERVER_ERROR', message: 'Something went wrong on the server.' });
  });

  return app;
}

module.exports = { createApp };
