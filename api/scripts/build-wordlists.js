#!/usr/bin/env node
/*
 * Builds the two ranked attack lists the Security API loads:
 *   data/top1000.txt  - Wave 1 (dictionary attack), the 1,000 most common passwords
 *   data/rules50k.txt - Wave 2 (rule-based attack), the top 50,000, which starts with the top 1,000
 *
 * Usage: node scripts/build-wordlists.js <ranked-source.txt> [rulesSize]
 *
 * The source must be ranked most common first, one password per line (for example a
 * list from the Kaggle Bruteforce Database or SecLists). Entries are lowercased,
 * trimmed and de-duplicated, keeping the first (best) rank. Entries that are not
 * printable ASCII are skipped.
 */
const fs = require('fs');
const path = require('path');

const [, , source, rulesSizeArg] = process.argv;
if (!source) {
  console.error('Usage: node scripts/build-wordlists.js <ranked-source.txt> [rulesSize]');
  process.exit(1);
}
const rulesSize = Number(rulesSizeArg || 50000);

const seen = new Set();
const ranked = [];
for (const line of fs.readFileSync(source, 'utf8').split(/\r?\n/)) {
  const word = line.trim().toLowerCase();
  if (!word || seen.has(word) || !/^[\x20-\x7e]+$/.test(word)) continue;
  seen.add(word);
  ranked.push(word);
  if (ranked.length >= rulesSize) break;
}
if (ranked.length < rulesSize) {
  console.error(`Source has only ${ranked.length} usable entries; need ${rulesSize}.`);
  process.exit(1);
}

const dataDir = path.join(__dirname, '..', 'data');
fs.writeFileSync(path.join(dataDir, 'top1000.txt'), ranked.slice(0, 1000).join('\n') + '\n');
fs.writeFileSync(path.join(dataDir, 'rules50k.txt'), ranked.join('\n') + '\n');
console.log(`Wrote top1000.txt (1000) and rules50k.txt (${ranked.length}).`);
