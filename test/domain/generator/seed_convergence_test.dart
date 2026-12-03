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
const _convergence = {
  'easy': {
    0: 607567,
    1: 269157861,
    2: 776627590,
    3: 1526829037,
    4: 242975839,
    5: 328677112,
    6: 1886925676,
    7: 1780359642,
    8: 1872049718,
    9: 2145213143,
    10: 1848036934,
    11: 2058377230,
    12: 434016003,
    13: 1675540033,
    14: 1982840361,
    15: 737497093,
    16: 2124453273,
    17: 1914458558,
    18: 1990887537,
    19: 1472649530,
    20: 670917765,
    21: 1873750857,
    22: 914179662,
    23: 681843064,
    24: 11017796,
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
    35: 2131261231,
    36: 1834291426,
    37: 2089658631,
    38: 1074869371,
    39: 1674370796,
    40: 1124418340,
    41: 1001954597,
    42: 1416787490,
    43: 1201199306,
    44: 1745468151,
    45: 745800229,
    46: 1770698334,
    47: 1501354885,
    48: 663228993,
    49: 1207513798,
    50: 1096836912,
    51: 977653801,
    52: 635735079,
    53: 1612738422,
    54: 2138692038,
    55: 1748805942,
    56: 689942532,
    57: 1521845270,
    58: 1025108367,
    59: 1823867422,
    60: 1403540709,
  },
  'standard': {
    0: 1330598618,
    1: 1103336299,
    2: 1568559919,
    3: 1657593892,
    4: 674337991,
    5: 518646248,
    6: 1002734813,
    7: 1908820872,
    8: 882671649,
    9: 143238685,
    10: 1684283704,
    11: 2058377230,
    12: 126925612,
    13: 199150786,
    14: 1475053964,
    15: 1660181831,
    16: 1574089563,
    17: 13868776,
    18: 1486977411,
    19: 804170973,
    20: 1199712494,
    21: 1995880942,
    22: 1803441488,
    23: 1059596476,
    24: 929930603,
    25: 1730661897,
    26: 1405516284,
    27: 1844385021,
    28: 445430553,
    29: 1859233192,
    30: 1006415905,
    31: 696160301,
    32: 149928779,
    33: 1171246885,
    34: 1419480387,
    35: 113255102,
    36: 273812875,
    37: 798187387,
    38: 1846703264,
    39: 613222555,
    40: 95542960,
    41: 478400219,
    42: 699906384,
    43: 253890477,
    44: 2065955224,
    45: 1716725848,
    46: 865183406,
    47: 1265858728,
    48: 679999396,
    49: 1314785881,
    50: 1395656980,
    51: 2087785109,
    52: 2071349060,
    53: 2146873805,
    54: 690667597,
    55: 1630992962,
    56: 1133158986,
    57: 1745188812,
    58: 824599590,
    59: 1753495248,
    60: 1403540709,
  },
  'hard': {
    0: 875444180,
    1: 648990673,
    2: 1443516091,
    3: 696303457,
    4: 961443996,
    5: 1181073342,
    6: 792446950,
    7: 1749240950,
    8: 1647233095,
    9: 1643604529,
    10: 1005739416,
    11: 2067237528,
    12: 2105898654,
    13: 829519067,
    14: 269366494,
    15: 377759125,
    16: 338975368,
    17: 304467499,
    18: 749758562,
    19: 1548380520,
    20: 276438160,
    21: 2070797296,
    22: 2245824,
    23: 905577421,
    24: 1200361561,
    25: 1174875082,
    26: 163809284,
    27: 1381880191,
    28: 980085333,
    29: 741021867,
    30: 715093807,
    31: 74379621,
    32: 1477475825,
    33: 2068107101,
    34: 1112576621,
    35: 91215287,
    36: 95965773,
    37: 999604741,
    38: 1896954705,
    39: 26368488,
    40: 1965278906,
    41: 942589082,
    42: 1243073418,
    43: 1915337721,
    44: 667175271,
    45: 1702622528,
    46: 1623333337,
    47: 120741824,
    48: 1745825720,
    49: 1192218083,
    50: 1626641361,
    51: 977653801,
    52: 91837885,
    53: 395369679,
    54: 1651149192,
    55: 277018791,
    56: 960987690,
    57: 33804249,
    58: 824599590,
    59: 1233417214,
    60: 2137313210,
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
