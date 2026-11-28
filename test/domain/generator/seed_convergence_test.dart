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
const _convergence = {
  'easy': {
    0: 0,
    1: 1703865447,
    2: 201072194,
    3: 1526829037,
    4: 1951803668,
    5: 596231002,
    6: 1886925676,
    7: 1496452567,
    8: 485206504,
    9: 389111904,
    10: 173551562,
    11: 1966783341,
    12: 1740964116,
    13: 2024639231,
    14: 1974256250,
    15: 887756089,
    16: 1285859517,
    17: 786658147,
    18: 749758562,
    19: 1472649530,
    20: 1378198007,
    21: 637457855,
    22: 872734075,
    23: 453083606,
    24: 1535560376,
    25: 1892136713,
    26: 2047477467,
    27: 858394364,
    28: 863116194,
    29: 1618976026,
    30: 369570260,
    31: 2121202962,
    32: 1233104197,
    33: 810447585,
    34: 677652540,
    35: 1605021787,
    36: 1834291426,
    37: 250402750,
    38: 1712690030,
    39: 1204080003,
    40: 1479729084,
    41: 2144209458,
    42: 803958421,
    43: 1274915711,
    44: 697979987,
    45: 1367771968,
    46: 192441037,
    47: 1501354885,
    48: 663228993,
    49: 1921864139,
    50: 315839691,
    51: 2118185977,
    52: 839833580,
    53: 665525204,
    54: 901570238,
    55: 1938557595,
    56: 129185163,
    57: 1521845270,
    58: 805855186,
    59: 2057509952,
    60: 625485103,
  },
  'standard': {
    0: 406497583,
    1: 1703865447,
    2: 2145908324,
    3: 570649458,
    4: 595118777,
    5: 596231002,
    6: 1481969447,
    7: 2065162004,
    8: 232635828,
    9: 389111904,
    10: 1240175368,
    11: 1963219396,
    12: 839949639,
    13: 2024639231,
    14: 1798806598,
    15: 1511518966,
    16: 1679935706,
    17: 1190818820,
    18: 638846681,
    19: 466676435,
    20: 1533178849,
    21: 2019477183,
    22: 1829382195,
    23: 1262244158,
    24: 1594243715,
    25: 1699026997,
    26: 2047477467,
    27: 479889651,
    28: 1671183019,
    29: 516034690,
    30: 783291539,
    31: 1747196269,
    32: 921599111,
    33: 1042421928,
    34: 445755009,
    35: 1905496626,
    36: 1850833693,
    37: 266932680,
    38: 380927664,
    39: 1204080003,
    40: 3516187,
    41: 1729805700,
    42: 803958421,
    43: 90724455,
    44: 1745468151,
    45: 1296815236,
    46: 2092071243,
    47: 959191253,
    48: 1537162623,
    49: 1375017404,
    50: 315839691,
    51: 1714975233,
    52: 258929363,
    53: 361675542,
    54: 1239319375,
    55: 1423753265,
    56: 689942532,
    57: 84879921,
    58: 805855186,
    59: 1825530496,
    60: 2120270412,
  },
  'hard': {
    0: 524628705,
    1: 1849870603,
    2: 479680206,
    3: 1212804730,
    4: 653523102,
    5: 596231002,
    6: 961666969,
    7: 1496452567,
    8: 232635828,
    9: 1152747958,
    10: 691144057,
    11: 166834016,
    12: 434016003,
    13: 284227427,
    14: 1900373939,
    15: 887756089,
    16: 1233478731,
    17: 1190818820,
    18: 156626994,
    19: 406976599,
    20: 1382288114,
    21: 1873750857,
    22: 1829382195,
    23: 1570979062,
    24: 940952491,
    25: 1699026997,
    26: 1500904056,
    27: 633863690,
    28: 1600277430,
    29: 334394776,
    30: 1146328674,
    31: 74379621,
    32: 1233104197,
    33: 34105543,
    34: 901215068,
    35: 1605021787,
    36: 796625681,
    37: 250402750,
    38: 1712690030,
    39: 1204080003,
    40: 3516187,
    41: 691784009,
    42: 803958421,
    43: 1201199306,
    44: 1745468151,
    45: 213928662,
    46: 2092071243,
    47: 591059996,
    48: 726917140,
    49: 1550016697,
    50: 1096836912,
    51: 1714975233,
    52: 129253450,
    53: 1612738422,
    54: 1775498101,
    55: 1423753265,
    56: 689942532,
    57: 84879921,
    58: 805855186,
    59: 1660219416,
    60: 435328059,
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
