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
/// Re-measured 2026-12-02 for issue #125 (generator tag 13): the whole
/// table regenerates; seeds 0..60 converge, no exhausts.
/// Re-measured 2026-12-03 for issue #129 (generator tag 15): the whole
/// table regenerates; seeds 0..60 converge, no exhausts.
const _convergence = {
  'easy': {
    0: 0,
    1: 269157861,
    2: 479680206,
    3: 1526829037,
    4: 242975839,
    5: 328677112,
    6: 1886925676,
    7: 1780359642,
    8: 1872049718,
    9: 2145213143,
    10: 1848036934,
    11: 657354224,
    12: 434016003,
    13: 792109169,
    14: 1982840361,
    15: 737497093,
    16: 1233478731,
    17: 1914458558,
    18: 1990887537,
    19: 1472649530,
    20: 670917765,
    21: 1873750857,
    22: 914179662,
    23: 453083606,
    24: 1535560376,
    25: 114556472,
    26: 1625628779,
    27: 858394364,
    28: 1600277430,
    29: 666324818,
    30: 1578587484,
    31: 1136607192,
    32: 1233104197,
    33: 34105543,
    34: 1507107853,
    35: 1605021787,
    36: 1834291426,
    37: 2089658631,
    38: 1074869371,
    39: 1204080003,
    40: 1124418340,
    41: 1001954597,
    42: 1416787490,
    43: 1201199306,
    44: 1745468151,
    45: 745800229,
    46: 825863415,
    47: 1501354885,
    48: 663228993,
    49: 1841473880,
    50: 1096836912,
    51: 977653801,
    52: 635735079,
    53: 1612738422,
    54: 818264924,
    55: 1748805942,
    56: 689942532,
    57: 1381736465,
    58: 1025108367,
    59: 1823867422,
    60: 1403540709,
  },
  'standard': {
    0: 59854692,
    1: 3494849,
    2: 1568559919,
    3: 1662265584,
    4: 595118777,
    5: 518646248,
    6: 1510367449,
    7: 1929995237,
    8: 2080015582,
    9: 1047552100,
    10: 977539692,
    11: 2058377230,
    12: 796882670,
    13: 482886592,
    14: 11595998,
    15: 1660181831,
    16: 1574089563,
    17: 1915558245,
    18: 1486977411,
    19: 841388203,
    20: 1199712494,
    21: 2024949585,
    22: 839792982,
    23: 1059596476,
    24: 1302861712,
    25: 1174875082,
    26: 1254199014,
    27: 474269486,
    28: 2003076307,
    29: 1859233192,
    30: 1154341401,
    31: 1136607192,
    32: 2023635428,
    33: 1356990957,
    34: 1419480387,
    35: 113255102,
    36: 1978521466,
    37: 1077939005,
    38: 1987601203,
    39: 444572073,
    40: 410180882,
    41: 447191378,
    42: 1398300227,
    43: 1762416653,
    44: 2065955224,
    45: 1716725848,
    46: 1605949881,
    47: 1265858728,
    48: 679999396,
    49: 231814613,
    50: 1395656980,
    51: 977653801,
    52: 2097155339,
    53: 924906410,
    54: 2138692038,
    55: 91559252,
    56: 135708662,
    57: 263698012,
    58: 824599590,
    59: 1753495248,
    60: 1403540709,
  },
  'hard': {
    0: 59854692,
    1: 810393494,
    2: 517616153,
    3: 77720532,
    4: 1647545034,
    5: 680896798,
    6: 225645920,
    7: 1285332533,
    8: 485206504,
    9: 1190237555,
    10: 173551562,
    11: 1790774301,
    12: 434016003,
    13: 905478609,
    14: 903603774,
    15: 2070231559,
    16: 826905855,
    17: 1508603383,
    18: 473233245,
    19: 1305877642,
    20: 1853893861,
    21: 196834753,
    22: 1115733828,
    23: 1899031924,
    24: 1384429221,
    25: 1671318838,
    26: 813998018,
    27: 1870288046,
    28: 900082791,
    29: 1310381705,
    30: 1285803158,
    31: 2121202962,
    32: 1585741344,
    33: 2102600599,
    34: 1326774619,
    35: 113255102,
    36: 970902855,
    37: 2111385141,
    38: 1775108751,
    39: 1938280174,
    40: 1124418340,
    41: 1378504331,
    42: 319790930,
    43: 1187640928,
    44: 785420466,
    45: 1389860080,
    46: 192441037,
    47: 1501354885,
    48: 663228993,
    49: 1207513798,
    50: 1583610691,
    51: 1256455610,
    52: 839833580,
    53: 1975876374,
    54: 1928718460,
    55: 998910450,
    56: 129185163,
    57: 1512834459,
    58: 1776584404,
    59: 1742578588,
    60: 1625817339,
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
