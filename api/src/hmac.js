const crypto = require('crypto');

/** HMAC-SHA-256 of the exact password, hex. The only form a password is ever stored in. */
function passwordHmac(password, secret) {
  return crypto.createHmac('sha256', secret).update(password, 'utf8').digest('hex');
}

/** Constant-time string comparison, safe for different lengths. */
function safeEqual(a, b) {
  const ha = crypto.createHash('sha256').update(String(a)).digest();
  const hb = crypto.createHash('sha256').update(String(b)).digest();
  return crypto.timingSafeEqual(ha, hb);
}

module.exports = { passwordHmac, safeEqual };
