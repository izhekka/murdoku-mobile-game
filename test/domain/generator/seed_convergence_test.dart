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
const _convergence = {
  'easy': {
    0: 2065550767,
    1: 269157861,
    2: 975901834,
    3: 1347476737,
    4: 242975839,
    5: 1052460508,
    6: 1923755846,
    7: 2065162004,
    8: 1872049718,
    9: 128969314,
    10: 173551562,
    11: 2053837729,
    12: 1461795772,
    13: 792109169,
    14: 903603774,
    15: 737497093,
    16: 1285859517,
    17: 47455116,
    18: 2065188768,
    19: 406976599,
    20: 1382288114,
    21: 1873750857,
    22: 914179662,
    23: 1565063982,
    24: 11017796,
    25: 1129667816,
    26: 750043910,
    27: 1501628042,
    28: 1419711596,
    29: 643790983,
    30: 1775512178,
    31: 74379621,
    32: 2079164047,
    33: 34105543,
    34: 1507107853,
    35: 1605021787,
    36: 1834291426,
    37: 250402750,
    38: 1185072286,
    39: 1204080003,
    40: 1890816805,
    41: 691784009,
    42: 1161260381,
    43: 1800400776,
    44: 377184546,
    45: 849014403,
    46: 116433452,
    47: 652790635,
    48: 952627556,
    49: 1113770207,
    50: 315839691,
    51: 173347024,
    52: 635735079,
    53: 665525204,
    54: 818264924,
    55: 1528706227,
    56: 689942532,
    57: 1381736465,
    58: 1025108367,
    59: 1398051713,
    60: 625485103,
  },
  'standard': {
    0: 607567,
    1: 269157861,
    2: 1756423733,
    3: 1757597485,
    4: 653523102,
    5: 596231002,
    6: 961666969,
    7: 424699745,
    8: 485206504,
    9: 427434228,
    10: 1745764648,
    11: 991611254,
    12: 564174523,
    13: 284227427,
    14: 631031521,
    15: 1660181831,
    16: 1679935706,
    17: 485082933,
    18: 534157813,
    19: 804170973,
    20: 1406933488,
    21: 937960903,
    22: 872734075,
    23: 1240192286,
    24: 1777472420,
    25: 1892136713,
    26: 2047477467,
    27: 568454854,
    28: 863116194,
    29: 666324818,
    30: 721429790,
    31: 74379621,
    32: 878315235,
    33: 34105543,
    34: 677652540,
    35: 1537944299,
    36: 970902855,
    37: 2089658631,
    38: 1483810615,
    39: 2057760112,
    40: 1244866655,
    41: 1034515073,
    42: 1988075037,
    43: 778044235,
    44: 416681114,
    45: 1389860080,
    46: 1658437744,
    47: 1517919712,
    48: 982365876,
    49: 45106735,
    50: 315839691,
    51: 1613502185,
    52: 635735079,
    53: 1895193362,
    54: 420989100,
    55: 1528706227,
    56: 689942532,
    57: 84879921,
    58: 913996152,
    59: 1859750793,
    60: 894856942,
  },
  'hard': {
    0: 915189926,
    1: 269812352,
    2: 2076684979,
    3: 396173715,
    4: 1466625364,
    5: 275497287,
    6: 961666969,
    7: 1893651666,
    8: 485206504,
    9: 9333758,
    10: 1174876696,
    11: 1963219396,
    12: 632198202,
    13: 1693357327,
    14: 1900373939,
    15: 1511518966,
    16: 980914695,
    17: 485082933,
    18: 156626994,
    19: 1237596383,
    20: 225765821,
    21: 196834753,
    22: 872734075,
    23: 1006878845,
    24: 1535560376,
    25: 1730661897,
    26: 2047477467,
    27: 1014577293,
    28: 661062661,
    29: 643790983,
    30: 1775512178,
    31: 374703215,
    32: 378035750,
    33: 2102600599,
    34: 1507107853,
    35: 910666005,
    36: 1850833693,
    37: 15061672,
    38: 711392657,
    39: 458306741,
    40: 1056580316,
    41: 1661997829,
    42: 48729820,
    43: 1201199306,
    44: 416681114,
    45: 164260894,
    46: 825863415,
    47: 1248731078,
    48: 982365876,
    49: 1921864139,
    50: 2054710263,
    51: 1703413493,
    52: 129253450,
    53: 1612738422,
    54: 690667597,
    55: 62065035,
    56: 129185163,
    57: 84879921,
    58: 913996152,
    59: 1859750793,
    60: 442200349,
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
