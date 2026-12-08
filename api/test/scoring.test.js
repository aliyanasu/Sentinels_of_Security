const s = require('../src/scoring');
const { loadLists } = require('../src/wordlists');

const D = 1024;
const lists = loadLists();
const ranked = (...words) => new Map(words.map((w, i) => [w, i + 1]));

describe('poolSize', () => {
  test.each([
    ['abc', 26],
    ['ABC', 26],
    ['123', 10],
    ['!?#', 32],
    ['a b', 58],
    ['aB', 52],
    ['aB1', 62],
    ['aB1!', 94],
  ])('%s -> %i', (pw, r) => expect(s.poolSize(pw)).toBe(r));
});

describe('entropy', () => {
  test('equation (1): E = L * log2(R)', () => {
    expect(s.baseEntropy('abcdefgh')).toBeCloseTo(8 * Math.log2(26), 10);
    expect(s.baseEntropy('')).toBe(0);
  });

  test('equation (2): passphrase scored as one word from |D|', () => {
    // 3 extra characters over a pool of 94, plus log2(1024) = 10 bits
    expect(s.effectiveEntropy('Froggy!23', 'froggy', D)).toBeCloseTo(3 * Math.log2(94) + 10, 10);
  });

  test('passphrase alone is worth exactly log2|D| bits', () => {
    expect(s.effectiveEntropy('froggy', 'froggy', D)).toBe(10);
    expect(s.effectiveEntropy('froggy', 'froggy', 256)).toBe(8);
  });

  test('passphrase match is case-insensitive', () => {
    expect(s.containsPassphrase('xxFROGGYxx', 'froggy')).toBe(true);
    expect(s.containsPassphrase('FrOgGy', 'FROGGY')).toBe(true);
  });

  test('passphrase match takes no substitutions', () => {
    expect(s.containsPassphrase('Fr0ggy!23', 'froggy')).toBe(false);
  });

  test('without the passphrase, falls back to equation (1)', () => {
    expect(s.effectiveEntropy('abcdefgh', 'froggy', D)).toBe(s.baseEntropy('abcdefgh'));
  });

  test('empty password has zero entropy', () => {
    expect(s.effectiveEntropy('', 'froggy', D)).toBe(0);
  });
});

describe('strength labels', () => {
  test.each([
    [0, 'Very Weak'],
    [27.99, 'Very Weak'],
    [28, 'Weak'],
    [35.99, 'Weak'],
    [36, 'Fair'],
    [49.99, 'Fair'],
    [50, 'Strong'],
    [71.99, 'Strong'],
    [72, 'Very Strong'],
    [200, 'Very Strong'],
  ])('%d bits -> %s', (bits, label) => expect(s.strengthLabel(bits)).toBe(label));
});

describe('time to crack, equation (3)', () => {
  test('half the search space over the rate', () => {
    expect(s.timeToCrack(10, 1e4)).toBeCloseTo(2 ** 9 / 1e4, 12);
    expect(s.timeToCrack(50, 1e9)).toBeCloseTo(2 ** 49 / 1e9, 6);
  });
});

describe('rule-based normalisation', () => {
  test('remainder removes the first passphrase occurrence, lowercased', () => {
    expect(s.remainder('Froggy_P@ssw0rd!', 'froggy')).toBe('_p@ssw0rd!');
    expect(s.remainder('xFROGGYy', 'froggy')).toBe('xy');
  });

  test('stripEnds removes leading and trailing digits and symbols', () => {
    expect(s.stripEnds('123abc!!')).toBe('abc');
    expect(s.stripEnds('!23')).toBe('');
  });

  test('reverseSubstitutions maps @ 0 1 3 $', () => {
    expect(s.reverseSubstitutions('p@$$w0rd')).toBe('password');
    expect(s.reverseSubstitutions('l1v3')).toBe('live');
  });

  test('candidates cover both orders, so a trailing 123 is stripped before 1 and 3 are mapped', () => {
    const c = s.ruleCandidates('froggyMonkey123', 'froggy');
    expect(c).toContain('monkey');
  });

  test('candidates shorter than 3 characters are ignored', () => {
    expect(s.ruleCandidates('froggy!2', 'froggy')).not.toContain('!2');
  });
});

describe('waves with small lists', () => {
  const small = { top1000: ranked('123456', 'password'), rules: ranked('123456', 'password', 'monkey') };

  test('wave 1 fails when the remainder is in the top list, at rank / rate', () => {
    const e = s.effectiveEntropy('froggy123456', 'froggy', D);
    const [w1] = s.waveOutcomes('froggy123456', 'froggy', e, small);
    expect(w1).toMatchObject({ survived: false, cracked_by: 'dictionary', ttc_seconds: 1 / 1e4 });
  });

  test('wave 2 fails on a mangled word, at rank / rate', () => {
    const e = s.effectiveEntropy('froggy$m0nk3y99', 'froggy', D);
    const waves = s.waveOutcomes('froggy$m0nk3y99', 'froggy', e, small);
    expect(waves[1]).toMatchObject({ survived: false, cracked_by: 'rules', ttc_seconds: 3 / 1e6 });
  });

  test('a list match wins over the entropy check', () => {
    const waves = s.waveOutcomes('froggypassword', 'froggy', 10, small);
    expect(waves[0].cracked_by).toBe('dictionary');
  });

  test('waves fail on entropy below 28 / 36 / 50 bits', () => {
    const at = (bits) => s.waveOutcomes('froggyqzx', 'froggy', bits, small).map((w) => w.survived);
    expect(at(27.9)).toEqual([false, false, false]);
    expect(at(28)).toEqual([true, false, false]);
    expect(at(36)).toEqual([true, true, false]);
    expect(at(50)).toEqual([true, true, true]);
  });

  test('a surviving wave reports the entropy time to crack', () => {
    const [w1] = s.waveOutcomes('froggyqzx', 'froggy', 40, small);
    expect(w1).toMatchObject({ survived: true, cracked_by: null, ttc_seconds: 2 ** 39 / 1e4 });
  });
});

describe('vault outcome', () => {
  const waves = (...survived) => survived.map((ok, i) => ({ wave: i + 1, survived: ok }));

  test('3 segments left: Secured, all 10 capsules kept', () => {
    expect(s.vaultOutcome(waves(true, true, true))).toEqual({
      segments_left: 3, outcome: 'secured', capsules_kept: 10, capsules_lost: 0,
    });
  });

  test('1 failed wave: Damaged, 3 capsules lost', () => {
    expect(s.vaultOutcome(waves(true, true, false))).toMatchObject({ outcome: 'damaged', capsules_kept: 7 });
  });

  test('2 failed waves: Damaged, 6 capsules lost', () => {
    expect(s.vaultOutcome(waves(true, false, false))).toMatchObject({ outcome: 'damaged', capsules_kept: 4 });
  });

  test('0 segments left: Breached, all capsules lost', () => {
    expect(s.vaultOutcome(waves(false, false, false))).toMatchObject({
      segments_left: 0, outcome: 'breached', capsules_kept: 0, capsules_lost: 10,
    });
  });
});

describe('fail-all result (empty input or no passphrase at timer zero)', () => {
  test('zero entropy, every wave fails, vault breached', () => {
    const r = s.failAllResult();
    expect(r.entropy_bits).toBe(0);
    expect(r.strength_label).toBe('Very Weak');
    expect(r.waves.every((w) => !w.survived)).toBe(true);
    expect(r.vault.outcome).toBe('breached');
  });
});

// Test vectors from the plan (passphrase froggy, |D| = 1,024), with the shipped word lists.
describe('plan test vectors', () => {
  const run = (pw) => s.analyze(pw, 'froggy', lists, D);
  const pattern = (r) => r.waves.map((w) => (w.survived ? 'survive' : w.cracked_by));

  test('froggy: passphrase only, fails all three waves', () => {
    const r = run('froggy');
    expect(r.entropy_bits).toBe(10);
    expect(r.waves.every((w) => !w.survived)).toBe(true);
    expect(r.vault).toMatchObject({ segments_left: 0, outcome: 'breached' });
    expect(r.strength_label).toBe('Very Weak');
  });

  test('Froggy!23: survives wave 1, fails waves 2 and 3', () => {
    const r = run('Froggy!23');
    expect(r.entropy_bits).toBeCloseTo(29.7, 1);
    expect(pattern(r)).toEqual(['survive', 'entropy', 'entropy']);
    expect(r.vault).toMatchObject({ segments_left: 1, outcome: 'damaged', capsules_kept: 4 });
    expect(r.strength_label).toBe('Weak');
  });

  test('froggy123456: remainder is in the top 1,000, breached', () => {
    const r = run('froggy123456');
    expect(r.entropy_bits).toBeCloseTo(41.0, 1);
    expect(pattern(r)[0]).toBe('dictionary');
    expect(r.vault.outcome).toBe('breached');
    expect(r.strength_label).toBe('Very Weak');
    expect(r.ttc_seconds).toBe(1 / 1e4); // 123456 is rank 1
  });

  test('froggypassword: remainder "password" is in the top 1,000, breached', () => {
    // The plan's table shows wave 1 surviving here, but its own wave 1 rule
    // (remainder in the top 1,000) fails it: "password" is rank 2.
    const r = run('froggypassword');
    expect(r.entropy_bits).toBeCloseTo(47.6, 1);
    expect(pattern(r)[0]).toBe('dictionary');
    expect(r.vault.outcome).toBe('breached');
    expect(r.strength_label).toBe('Very Weak');
  });

  test('Froggy_P@ssw0rd!: high entropy but cracked by rules, label capped at Weak', () => {
    const r = run('Froggy_P@ssw0rd!');
    expect(r.entropy_bits).toBeCloseTo(75.5, 1);
    expect(pattern(r)).toEqual(['survive', 'rules', 'survive']);
    expect(r.vault).toMatchObject({ segments_left: 2, outcome: 'damaged', capsules_kept: 7 });
    expect(r.strength_label).toBe('Weak');
  });

  test('froggyK7#mQ2!xLp9&: survives all three waves, Very Strong', () => {
    const r = run('froggyK7#mQ2!xLp9&');
    expect(r.entropy_bits).toBeCloseTo(88.7, 1);
    expect(pattern(r)).toEqual(['survive', 'survive', 'survive']);
    expect(r.vault).toMatchObject({ segments_left: 3, outcome: 'secured', capsules_kept: 10 });
    expect(r.strength_label).toBe('Very Strong');
    expect(r.ttc_seconds).toBe(r.waves[2].ttc_seconds);
  });

  test('froggy plus 12 random mixed characters survives all three waves', () => {
    const r = run('froggy#Qm7!vX2p$Lz');
    expect(r.vault.outcome).toBe('secured');
  });
});

describe('shipped word lists', () => {
  test('top 1,000 has 1,000 entries and the rules list contains it with the same ranks', () => {
    expect(lists.top1000.size).toBe(1000);
    expect(lists.rules.size).toBeGreaterThanOrEqual(50000);
    for (const [word, rank] of lists.top1000) expect(lists.rules.get(word)).toBe(rank);
  });

  test('passphrase list has 1,024 unique lowercase words of 4 to 8 letters, none in the top 1,000', () => {
    expect(lists.passphrases).toHaveLength(1024);
    expect(new Set(lists.passphrases).size).toBe(1024);
    for (const w of lists.passphrases) {
      expect(w).toMatch(/^[a-z]{4,8}$/);
      expect(lists.top1000.has(w)).toBe(false);
    }
  });
});
