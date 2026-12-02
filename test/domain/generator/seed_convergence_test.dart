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
const _convergence = {
  'easy': {
    0: 0,
    1: 269157861,
    2: 975901834,
    3: 1526829037,
    4: 1951803668,
    5: 596231002,
    6: 1886925676,
    7: 1496452567,
    8: 485206504,
    9: 2145213143,
    10: 691144057,
    11: 1966783341,
    12: 1461795772,
    13: 905478609,
    14: 903603774,
    15: 887756089,
    16: 980914695,
    17: 1914458558,
    18: 1990887537,
    19: 804170973,
    20: 1382288114,
    21: 1873750857,
    22: 872734075,
    23: 997385719,
    24: 1535560376,
    25: 1892136713,
    26: 2047477467,
    27: 858394364,
    28: 863116194,
    29: 666324818,
    30: 1775512178,
    31: 1136607192,
    32: 2023635428,
    33: 34105543,
    34: 677652540,
    35: 113255102,
    36: 796625681,
    37: 1870007832,
    38: 1712690030,
    39: 1204080003,
    40: 1890816805,
    41: 1001954597,
    42: 845607171,
    43: 90724455,
    44: 377184546,
    45: 849014403,
    46: 943464469,
    47: 652790635,
    48: 952627556,
    49: 1841473880,
    50: 315839691,
    51: 2118185977,
    52: 635735079,
    53: 665525204,
    54: 818264924,
    55: 1938557595,
    56: 689942532,
    57: 84879921,
    58: 913996152,
    59: 819116092,
    60: 1403540709,
  },
  'standard': {
    0: 565798388,
    1: 628705851,
    2: 2145908324,
    3: 1662265584,
    4: 242975839,
    5: 110751531,
    6: 1461135984,
    7: 2065162004,
    8: 1840633387,
    9: 27133386,
    10: 1240175368,
    11: 1303512618,
    12: 1903175515,
    13: 835522082,
    14: 1900373939,
    15: 1000873808,
    16: 1285859517,
    17: 1936923424,
    18: 2134828163,
    19: 778223808,
    20: 2029270442,
    21: 637457855,
    22: 839792982,
    23: 1230826325,
    24: 11017796,
    25: 1637857067,
    26: 222428204,
    27: 955868728,
    28: 1283729868,
    29: 604814092,
    30: 1775512178,
    31: 1609581762,
    32: 378035750,
    33: 2099213126,
    34: 787298414,
    35: 778789298,
    36: 1834291426,
    37: 965538552,
    38: 451421092,
    39: 1284885200,
    40: 95542960,
    41: 1493055295,
    42: 319790930,
    43: 2063109739,
    44: 1428134290,
    45: 787766622,
    46: 1447107083,
    47: 1248731078,
    48: 1061972336,
    49: 23791880,
    50: 1583610691,
    51: 1317486696,
    52: 2097155339,
    53: 1063320338,
    54: 1921742421,
    55: 1423753265,
    56: 2138775879,
    57: 1638445126,
    58: 913996152,
    59: 1823867422,
    60: 625485103,
  },
  'hard': {
    0: 1018248457,
    1: 1462479601,
    2: 1125504958,
    3: 1635947498,
    4: 1951803668,
    5: 1510324549,
    6: 1461135984,
    7: 205818488,
    8: 1199405057,
    9: 1817688117,
    10: 173551562,
    11: 2053837729,
    12: 1115622396,
    13: 778752663,
    14: 476025610,
    15: 427183667,
    16: 285165358,
    17: 1944091306,
    18: 1690075082,
    19: 1472649530,
    20: 1089297394,
    21: 1633691825,
    22: 872734075,
    23: 707722142,
    24: 1046683448,
    25: 849486674,
    26: 222428204,
    27: 1331523544,
    28: 1962530735,
    29: 604814092,
    30: 783291539,
    31: 1747196269,
    32: 1325755239,
    33: 1400513880,
    34: 731743414,
    35: 1785853829,
    36: 119847451,
    37: 73269167,
    38: 583017877,
    39: 1205358186,
    40: 1322481463,
    41: 888837699,
    42: 1311467833,
    43: 1561734792,
    44: 1745858657,
    45: 1296815236,
    46: 773992455,
    47: 1575314907,
    48: 1061972336,
    49: 1558997131,
    50: 175850976,
    51: 1613502185,
    52: 120446000,
    53: 1063320338,
    54: 568745273,
    55: 53256694,
    56: 2120770621,
    57: 245757361,
    58: 1720233564,
    59: 662859970,
    60: 625485103,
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
