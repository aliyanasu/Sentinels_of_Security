const fs = require('fs');
const path = require('path');

const DATA_DIR = path.join(__dirname, '..', 'data');

/** Reads a ranked list (one entry per line, most common first) into a Map word -> 1-based rank. */
function loadRanked(file) {
  const ranked = new Map();
  for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const word = line.trim().toLowerCase();
    if (word && !ranked.has(word)) ranked.set(word, ranked.size + 1);
  }
  return ranked;
}

function loadWords(file) {
  return fs
    .readFileSync(file, 'utf8')
    .split(/\r?\n/)
    .map((w) => w.trim())
    .filter(Boolean);
}

/** Loads the attack lists and the passphrase list from api/data (or another folder). */
function loadLists(dir = DATA_DIR) {
  const top1000 = loadRanked(path.join(dir, 'top1000.txt'));
  const rules = loadRanked(path.join(dir, 'rules50k.txt'));
  const passphrases = loadWords(path.join(dir, 'passphrases.txt'));
  return { top1000, rules, passphrases };
}

module.exports = { loadRanked, loadWords, loadLists, DATA_DIR };
