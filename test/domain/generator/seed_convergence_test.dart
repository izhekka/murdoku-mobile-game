import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// Pins the attempt-seed mapping of [generateCase]: each attempt derives its
/// rng seed from `(requested seed, attempt index)` (splitmix64 stream step +
/// finalizer), so failure basins measured under the old sequential mapping
/// (easy 1–4 → 5, standard 28–43 → 44, hard 26–44 → 45) are genuinely
/// removed (issue 61, landing §13's "hash the seed per attempt" option).
///
/// The table below pins the measured requested → stored mapping (seeds
/// 0..60, all difficulties). Measured 2026-11-27 for the issue-#93 interim
/// configuration (killer-naming exclusions + take-all pool + easy 5×5 /
/// standard 7×7 / hard 7×7 with pre-change knobs): every difficulty now
/// succeeds on attempt 0 across the whole pinned range — all three columns
/// are identical because the stored seed is the attempt-0 derivation, which
/// is difficulty-independent — and requested seed 0 maps to itself (the
/// derived seed of attempt 0 over requested 0 is 0). Update only together
/// with a fresh `dart run tool/probe_convergence.dart map` run (transcribe
/// its `map` output) — never by hand, and only in the same change as the
/// regenerated golden digests (§13).
///
/// Re-measured 2026-11-28 for issue #106 (deduction-chain gate): the table
/// is byte-identical — every pinned seed still converges on attempt 0, no
/// exhaust in 0..60 — so all values stand as transcribed above.
///
/// Re-measured 2026-11-28 for issue #113 (type-anchored object cards,
/// no tautology classes — generator tag 3): the table regenerates;
/// dropped attempts now also come from the weaker type-level keep
/// masks, but seeds 0..60 still all converge within window 0 — no
/// exhausts.
/// Re-measured 2026-11-28 for issue #111 (object-cell clue kinds join the
/// pool, positive direction candidates capped at 2, negated directions
/// removed): the table regenerates — dropped attempts now occur when a
/// suspect has no pool candidate, so some seeds land on later attempts.
/// Seeds 0..60 still all converge within window 0; no exhausts.
/// Re-measured 2026-11-29 for issue #114 (ADR 0011 entailment skips,
/// generator tag 4): the table is byte-identical — the skips change what
/// a winning attempt ships, never which attempt wins.
/// Re-measured 2026-11-29 for issue #115 (hard 12 blocking items from
/// 3-6 repeated kinds, generator tag 5): the easy and standard columns
/// are byte-identical (hard-path-only rng draws); the hard column
/// regenerates — dropped attempts now come from the wider 12-item layout
/// and the duplicated-kind keep masks — but seeds 0..60 still all
/// converge within window 0; no exhausts.
/// Re-measured 2026-11-30 for issue #118 (rooms hold several guests; the
/// victim's room keeps exactly one — generator tag 7): the table fully
/// regenerates (placement, engine and the standard negated-cap retune all
/// move the stored attempt seeds); seeds 0..60 still converge with no
/// exhausts. The attempt-0-only equality of the 2026-11-27 pin no longer
/// holds — dropped attempts differ per difficulty (hard drops attempt 0
/// far more often), and requested seed 0 no longer maps to itself.
/// Re-measured 2026-12-02 for issue #121 (murderer gate, tag 10): standard
/// and hard regenerate, easy unchanged.
/// Re-measured 2026-12-02 for issue #122 (victim-room pin filter, tag 11):
/// the table regenerates; seeds 0..60 still converge, no exhausts.
/// Re-measured 2026-12-02 for issue #123 (ADR 0018 compact rooms, tag 12):
/// the whole table regenerates; seeds 0..60 converge, no exhausts.
const _convergence = {
  'easy': {
    0: 0,
    1: 151149761,
    2: 201072194,
    3: 1662265584,
    4: 1951803668,
    5: 1052460508,
    6: 1886925676,
    7: 1496452567,
    8: 1872049718,
    9: 1047552100,
    10: 691144057,
    11: 1855656557,
    12: 1461795772,
    13: 792109169,
    14: 1982840361,
    15: 887756089,
    16: 1285859517,
    17: 251326467,
    18: 1990887537,
    19: 1866668612,
    20: 1382288114,
    21: 937960903,
    22: 872734075,
    23: 1046035621,
    24: 1535560376,
    25: 114556472,
    26: 2047477467,
    27: 858394364,
    28: 863116194,
    29: 666324818,
    30: 1775512178,
    31: 74379621,
    32: 894313473,
    33: 378061314,
    34: 677652540,
    35: 1605021787,
    36: 119847451,
    37: 1870007832,
    38: 380927664,
    39: 1204080003,
    40: 211915026,
    41: 1001954597,
    42: 1416787490,
    43: 1201199306,
    44: 1745468151,
    45: 849014403,
    46: 2092071243,
    47: 591059996,
    48: 952627556,
    49: 1113770207,
    50: 1096836912,
    51: 2118185977,
    52: 635735079,
    53: 1612738422,
    54: 818264924,
    55: 1938557595,
    56: 129185163,
    57: 84879921,
    58: 913996152,
    59: 819116092,
    60: 295270247,
  },
  'standard': {
    0: 332466371,
    1: 311956411,
    2: 975901834,
    3: 1526829037,
    4: 1647545034,
    5: 275497287,
    6: 550402427,
    7: 1825822383,
    8: 1594113449,
    9: 483161209,
    10: 920913434,
    11: 1391501156,
    12: 1999746778,
    13: 1945917802,
    14: 41260174,
    15: 1436516882,
    16: 1233478731,
    17: 1981423710,
    18: 535581844,
    19: 412491238,
    20: 522536846,
    21: 2019477183,
    22: 1647151592,
    23: 997385719,
    24: 1151853959,
    25: 1129667816,
    26: 1772080251,
    27: 858394364,
    28: 447356291,
    29: 520814936,
    30: 1614117669,
    31: 1149464973,
    32: 1585845338,
    33: 34105543,
    34: 677652540,
    35: 113255102,
    36: 936805478,
    37: 1870007832,
    38: 899088412,
    39: 26368488,
    40: 1255362255,
    41: 236723164,
    42: 608707570,
    43: 212947459,
    44: 1588694944,
    45: 1938731534,
    46: 882361191,
    47: 586644695,
    48: 679999396,
    49: 1055934158,
    50: 1219453898,
    51: 173347024,
    52: 839833580,
    53: 1895193362,
    54: 293681498,
    55: 1653681463,
    56: 2090012325,
    57: 173728206,
    58: 2040996542,
    59: 868125195,
    60: 1403540709,
  },
  'hard': {
    0: 205546688,
    1: 22433633,
    2: 2145908324,
    3: 297386040,
    4: 2120491053,
    5: 1690936501,
    6: 1405041736,
    7: 689776541,
    8: 1017728098,
    9: 1969141681,
    10: 1384841840,
    11: 1391501156,
    12: 1246403192,
    13: 1675540033,
    14: 1583155880,
    15: 2069161643,
    16: 619202164,
    17: 986597468,
    18: 2112375666,
    19: 1544837731,
    20: 2110871716,
    21: 2024949585,
    22: 1647151592,
    23: 997385719,
    24: 1315766848,
    25: 1031888809,
    26: 1772080251,
    27: 732889039,
    28: 1503524278,
    29: 1225827899,
    30: 1775512178,
    31: 1136607192,
    32: 894313473,
    33: 1384578154,
    34: 506554573,
    35: 1537944299,
    36: 37226414,
    37: 451454346,
    38: 1909260792,
    39: 26368488,
    40: 1589521282,
    41: 1493055295,
    42: 608707570,
    43: 1274915711,
    44: 364240078,
    45: 1148119105,
    46: 1480669110,
    47: 955721329,
    48: 947196794,
    49: 1921864139,
    50: 1261752618,
    51: 1317486696,
    52: 661826661,
    53: 763867458,
    54: 1186904515,
    55: 1423753265,
    56: 1754750794,
    57: 245757361,
    58: 1439333290,
    59: 1859750793,
    60: 295270247,
  },
};

void main() {
  test('pin: requested seeds 0..60 map to the measured derived attempt seeds (#61)', () {
    for (final entry in _convergence.entries) {
      final difficulty = DifficultyX.fromName(entry.key);
      final diverging = entry.value;
      for (var seed = 0; seed <= 60; seed++) {
        final c = generateCase(difficulty: difficulty, seed: seed);
        expect(
          // Full table coverage: a missing entry fails here (the derived
          // mapping never stores the requested seed itself, so `?? seed`
          // would silently hide drift).
          diverging[seed]!,
          c.seed,
          reason: '${difficulty.name} seed $seed mapped differently',
        );
      }
    }
  });

  test('pin: requested seeds 0..5 each produce one distinct case per difficulty (#61)', () {
    // Issue 61's user story: nearby seeds must not collapse onto one
    // stored attempt seed. Basins measured under the old sequential
    // mapping put seeds 0..5 in one basin; the derived mapping must
    // produce one distinct stored seed AND one distinct case per seed.
    for (final entry in _convergence.entries) {
      final difficulty = DifficultyX.fromName(entry.key);
      final stored = <int>{};
      final jsons = <String>{};
      for (var seed = 0; seed <= 5; seed++) {
        final c = generateCase(difficulty: difficulty, seed: seed);
        stored.add(c.seed);
        jsons.add(jsonEncode(c.toJson()));
      }
      expect(
        stored.length,
        6,
        reason:
            '${difficulty.name} seeds 0..5 must map to distinct '
            'attempt seeds',
      );
      expect(
        jsons.length,
        6,
        reason: '${difficulty.name} seeds 0..5 must produce distinct cases',
      );
    }
  });

  test(
    'pin: no two adjacent requested seeds 1..59 share a stored seed (#61)',
    () {
      for (final entry in _convergence.entries) {
        final difficulty = DifficultyX.fromName(entry.key);
        for (var seed = 1; seed <= 59; seed++) {
          final a = generateCase(difficulty: difficulty, seed: seed);
          final b = generateCase(difficulty: difficulty, seed: seed + 1);
          expect(
            a.seed == b.seed,
            isFalse,
            reason:
                '${difficulty.name} adjacent seeds $seed/${seed + 1} share '
                'stored seed ${a.seed} — a convergence basin survived',
          );
        }
      }
    },
  );

  test('pin: stored seed identifies the generated case over 1..60 (#46)', () {
    // The convergence pin assumes two different stored attempt seeds never
    // produce identical non-seed content; otherwise a stored-seed table
    // would mask a real variety change.
    for (final entry in _convergence.entries) {
      final difficulty = DifficultyX.fromName(entry.key);
      final stored = <int>{};
      final contents = <String>{};
      for (var seed = 1; seed <= 60; seed++) {
        final c = generateCase(difficulty: difficulty, seed: seed);
        final json = c.toJson()..remove('seed');
        if (stored.add(c.seed)) contents.add(jsonEncode(json));
      }
      expect(
        contents.length,
        stored.length,
        reason:
            '${difficulty.name}: two stored seeds produced identical '
            'non-seed content over seeds 1..60',
      );
    }
  });
}
