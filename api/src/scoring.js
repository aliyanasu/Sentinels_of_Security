/*
 * Security API scoring core. Pure functions only: no I/O, no globals.
 *
 * Equations follow the IEEE technical report:
 *   (1) E     = L * log2(R)
 *   (2) E_eff = (L - |p|) * log2(R) + log2(|D|)   when the password contains passphrase p
 *   (3) T     = 2^(E_eff - 1) / v
 */

const POOLS = { lower: 26, upper: 26, digit: 10, symbol: 32 };

const WAVES = [
  { wave: 1, attack: 'dictionary', rate: 1e4, minEntropy: 28 },
  { wave: 2, attack: 'rules', rate: 1e6, minEntropy: 36 },
  { wave: 3, attack: 'brute_force', rate: 1e9, minEntropy: 50 },
];

const LABELS = ['Very Weak', 'Weak', 'Fair', 'Strong', 'Very Strong'];

const VAULT = { capsulesTotal: 10, capsulesLostPerFailedWave: 3 };

const MIN_RULE_CANDIDATE = 3;

const SUBSTITUTIONS = { '@': 'a', 0: 'o', 1: 'i', 3: 'e', $: 's' };

/** Character pool size R: the sum of the classes present. Space counts as a symbol. */
function poolSize(password) {
  let r = 0;
  if (/[a-z]/.test(password)) r += POOLS.lower;
  if (/[A-Z]/.test(password)) r += POOLS.upper;
  if (/[0-9]/.test(password)) r += POOLS.digit;
  if (/[^a-zA-Z0-9]/.test(password)) r += POOLS.symbol;
  return r;
}

/** Equation (1): baseline entropy in bits. */
function baseEntropy(password) {
  const r = poolSize(password);
  return r === 0 ? 0 : password.length * Math.log2(r);
}

/** Case-insensitive substring match, no substitutions. */
function containsPassphrase(password, passphrase) {
  return passphrase.length > 0 && password.toLowerCase().includes(passphrase.toLowerCase());
}

/**
 * Equation (2): effective entropy. The required passphrase counts as one word
 * drawn from a dictionary of dictSize words, whatever its length.
 * Falls back to equation (1) when the passphrase is absent.
 */
function effectiveEntropy(password, passphrase, dictSize) {
  if (!password) return 0;
  if (!containsPassphrase(password, passphrase)) return baseEntropy(password);
  const r = poolSize(password);
  const rest = password.length - passphrase.length;
  return (rest > 0 ? rest * Math.log2(r) : 0) + Math.log2(dictSize);
}

/** What is left of the lowercased password once the first passphrase occurrence is removed. */
function remainder(password, passphrase) {
  const lower = password.toLowerCase();
  const p = passphrase.toLowerCase();
  const i = lower.indexOf(p);
  return i === -1 ? lower : lower.slice(0, i) + lower.slice(i + p.length);
}

/** Strip leading and trailing digits and symbols (anything that is not a letter). */
function stripEnds(s) {
  return s.replace(/^[^a-z]+/, '').replace(/[^a-z]+$/, '');
}

/** Reverse common substitutions: @->a, 0->o, 1->i, 3->e, $->s. */
function reverseSubstitutions(s) {
  return s.replace(/[@013$]/g, (c) => SUBSTITUTIONS[c]);
}

/** Wave 2 candidates, built from the remainder in every order of the two rules. */
function ruleCandidates(password, passphrase) {
  const rem = remainder(password, passphrase);
  const all = [
    password.toLowerCase(),
    rem,
    stripEnds(rem),
    reverseSubstitutions(rem),
    reverseSubstitutions(stripEnds(rem)),
    stripEnds(reverseSubstitutions(rem)),
  ];
  return [...new Set(all)].filter((c) => c.length >= MIN_RULE_CANDIDATE);
}

/** Best (lowest) 1-based rank of any candidate in a ranked list (Map word -> rank), or null. */
function bestRank(candidates, rankedList) {
  let best = null;
  for (const c of candidates) {
    const rank = rankedList.get(c);
    if (rank !== undefined && (best === null || rank < best)) best = rank;
  }
  return best;
}

/** Equation (3): expected time-to-crack in seconds, half the search space. */
function timeToCrack(entropyBits, rate) {
  return 2 ** (entropyBits - 1) / rate;
}

function strengthLabel(entropyBits) {
  if (entropyBits < 28) return LABELS[0];
  if (entropyBits < 36) return LABELS[1];
  if (entropyBits < 50) return LABELS[2];
  if (entropyBits < 72) return LABELS[3];
  return LABELS[4];
}

/** Label capped by dictionary matches, so a cracked password never reads as strong. */
function cappedLabel(entropyBits, waves) {
  const label = strengthLabel(entropyBits);
  let cap = LABELS.length - 1;
  if (waves[0].cracked_by === 'dictionary') cap = 0;
  else if (waves[1].cracked_by === 'rules') cap = 1;
  return LABELS[Math.min(LABELS.indexOf(label), cap)];
}

/**
 * Runs all three waves. lists = { top1000: Map, rules: Map }, each word -> 1-based rank.
 * A wave fails on a list match (time = rank / rate) or when E_eff is below its threshold.
 */
function waveOutcomes(password, passphrase, entropyBits, lists) {
  return WAVES.map((w) => {
    let rank = null;
    if (w.wave === 1) {
      const rem = remainder(password, passphrase);
      const candidates = [password.toLowerCase()];
      if (rem.length > 0) candidates.push(rem);
      rank = bestRank(candidates, lists.top1000);
    } else if (w.wave === 2) {
      rank = bestRank(ruleCandidates(password, passphrase), lists.rules);
    }

    if (rank !== null) {
      return { wave: w.wave, attack: w.attack, survived: false, cracked_by: w.attack, ttc_seconds: rank / w.rate };
    }
    const ttc = timeToCrack(entropyBits, w.rate);
    if (entropyBits < w.minEntropy) {
      return { wave: w.wave, attack: w.attack, survived: false, cracked_by: 'entropy', ttc_seconds: ttc };
    }
    return { wave: w.wave, attack: w.attack, survived: true, cracked_by: null, ttc_seconds: ttc };
  });
}

/** Secured at 3/3 segments, Damaged at 1-2 (3 capsules lost per failed wave), Breached at 0. */
function vaultOutcome(waves) {
  const segmentsLeft = waves.filter((w) => w.survived).length;
  const failed = waves.length - segmentsLeft;
  let outcome = 'damaged';
  if (failed === 0) outcome = 'secured';
  if (segmentsLeft === 0) outcome = 'breached';
  const kept = outcome === 'breached' ? 0 : VAULT.capsulesTotal - failed * VAULT.capsulesLostPerFailedWave;
  return {
    segments_left: segmentsLeft,
    outcome,
    capsules_kept: kept,
    capsules_lost: VAULT.capsulesTotal - kept,
  };
}

/** Top-level time-to-crack: the first wave that cracks it, or Wave 3's time if none does. */
function overallTimeToCrack(waves) {
  const first = waves.find((w) => !w.survived);
  return (first || waves[waves.length - 1]).ttc_seconds;
}

/** Full analysis of a validated password. The caller adds password_hmac. */
function analyze(password, passphrase, lists, dictSize) {
  const entropy = effectiveEntropy(password, passphrase, dictSize);
  const waves = waveOutcomes(password, passphrase, entropy, lists);
  return {
    entropy_bits: round(entropy, 2),
    strength_label: cappedLabel(entropy, waves),
    ttc_seconds: overallTimeToCrack(waves),
    waves,
    vault: vaultOutcome(waves),
  };
}

/**
 * The result the game server uses without calling the API: empty input at timer zero,
 * or input without the passphrase at timer zero. Zero entropy, every wave fails.
 */
function failAllResult() {
  const waves = WAVES.map((w) => ({
    wave: w.wave,
    attack: w.attack,
    survived: false,
    cracked_by: 'entropy',
    ttc_seconds: 0,
  }));
  return {
    entropy_bits: 0,
    strength_label: LABELS[0],
    ttc_seconds: 0,
    waves,
    vault: vaultOutcome(waves),
  };
}

function round(n, places) {
  const f = 10 ** places;
  return Math.round(n * f) / f;
}

module.exports = {
  POOLS,
  WAVES,
  LABELS,
  VAULT,
  poolSize,
  baseEntropy,
  containsPassphrase,
  effectiveEntropy,
  remainder,
  stripEnds,
  reverseSubstitutions,
  ruleCandidates,
  timeToCrack,
  strengthLabel,
  cappedLabel,
  waveOutcomes,
  vaultOutcome,
  overallTimeToCrack,
  analyze,
  failAllResult,
};
