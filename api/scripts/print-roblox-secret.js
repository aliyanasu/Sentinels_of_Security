/*
 * Prints the API key in the two forms Roblox needs, read from api/.env:
 *   - the plain key, for Creator Hub > Secrets (live game and Team Test)
 *   - a Local Secrets line for Studio, where the value must be base64-encoded
 * Run: npm run roblox:secret   (prints to your screen only; never commit the output)
 */
require('dotenv').config({ quiet: true });

const key = process.env.API_KEY;
if (!key || key.length < 16 || key.startsWith('change-me')) {
  console.error('Set API_KEY in api/.env first (see .env.example).');
  process.exit(1);
}

const name = 'SOS_API_KEY';
const domain = '*.trycloudflare.com';
const b64 = Buffer.from(key, 'utf8').toString('base64');

console.log('\nCreator Hub > your experience > Secrets > Create Secret');
console.log(`  Name:   ${name}`);
console.log(`  Secret: ${key}`);
console.log(`  Domain: ${domain}`);
console.log('\nStudio > File > Experience Settings > Security > Local Secrets');
console.log(`  Name:   ${name}`);
console.log(`  Secret: ${b64}   (base64 of the key)`);
console.log(`  Domain: ${domain}`);
console.log('\n  If Studio asks for one line of JSON instead, paste this:');
console.log(`  {"${name}": ["${b64}", "${domain}"]}\n`);
