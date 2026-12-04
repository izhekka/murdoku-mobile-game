import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

import '../../support/generated_case.dart';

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
/// Re-measured 2026-12-03 for issue #130 (generator tag 16): the whole
/// table regenerates; seeds 0..60 converge, no exhausts.
/// Re-measured 2026-12-04 for issue #98 (hard boards at 9×9 with fresh
/// layouts per widening window — generator tag 17): the hard column
/// regenerates, the easy and standard columns are byte-identical; seeds
/// 0..60 converge with no exhausts. The pins share one generated case per
/// seed ([generatedCase]): four full passes no longer fit a run.
const _convergence = {
  'easy': {
    0: 0,
    1: 1867274152,
    2: 479680206,
    3: 1552257558,
    4: 1050790917,
    5: 328677112,
    6: 1886925676,
    7: 142168937,
    8: 1199405057,
    9: 389111904,
    10: 1385307336,
    11: 991611254,
    12: 497591383,
    13: 787429491,
    14: 1982840361,
    15: 1660181831,
    16: 1492011116,
    17: 786658147,
    18: 749758562,
    19: 2026830218,
    20: 670917765,
    21: 779188571,
    22: 914179662,
    23: 453083606,
    24: 11017796,
    25: 1129667816,
    26: 692615336,
    27: 858394364,
    28: 1600277430,
    29: 1618976026,
    30: 1578587484,
    31: 74379621,
    32: 1233104197,
    33: 810447585,
    34: 68501812,
    35: 1605021787,
    36: 125191589,
    37: 2089658631,
    38: 1483810615,
    39: 1565407014,
    40: 1124418340,
    41: 1001954597,
    42: 1416787490,
    43: 1688254010,
    44: 1745468151,
    45: 745800229,
    46: 825863415,
    47: 1265858728,
    48: 1144150553,
    49: 1841473880,
    50: 1657937414,
    51: 1317486696,
    52: 635735079,
    53: 1975876374,
    54: 1476174280,
    55: 886343928,
    56: 1385470105,
    57: 1521845270,
    58: 1643127993,
    59: 1823867422,
    60: 1625817339,
  },
  'standard': {
    0: 875774881,
    1: 3494849,
    2: 258107809,
    3: 1980630696,
    4: 631155512,
    5: 518646248,
    6: 823019643,
    7: 1298535192,
    8: 732314940,
    9: 1117669597,
    10: 375518630,
    11: 1963219396,
    12: 94870229,
    13: 920325477,
    14: 995490812,
    15: 270586954,
    16: 1641017394,
    17: 1877186949,
    18: 1547373462,
    19: 1237596383,
    20: 473891256,
    21: 829119442,
    22: 892613259,
    23: 1006878845,
    24: 1840757459,
    25: 1333399953,
    26: 912485512,
    27: 1868230824,
    28: 2048920106,
    29: 134336368,
    30: 1154341401,
    31: 626563834,
    32: 2067947576,
    33: 688972029,
    34: 1507107853,
    35: 166788757,
    36: 668166236,
    37: 575920407,
    38: 596235425,
    39: 1205938086,
    40: 410180882,
    41: 1176446243,
    42: 1089506543,
    43: 253890477,
    44: 416681114,
    45: 745800229,
    46: 417258796,
    47: 1892729020,
    48: 2054581541,
    49: 45106735,
    50: 2127140715,
    51: 1891957913,
    52: 1209876898,
    53: 1422794,
    54: 796355430,
    55: 2059096740,
    56: 689942532,
    57: 737955300,
    58: 1776584404,
    59: 483568861,
    60: 408308651,
  },
  'hard': {
    0: 1031934747,
    1: 1359066553,
    2: 1342404883,
    3: 1662265584,
    4: 1859988176,
    5: 1151972159,
    6: 1829402892,
    7: 773940442,
    8: 283206358,
    9: 1973378983,
    10: 1562659162,
    11: 237780177,
    12: 979052350,
    13: 284037924,
    14: 1307890595,
    15: 2105830605,
    16: 659637260,
    17: 1866876744,
    18: 37454149,
    19: 1144593597,
    20: 1183531372,
    21: 470594949,
    22: 310608702,
    23: 405045904,
    24: 830005271,
    25: 1751307979,
    26: 1472083103,
    27: 1853404254,
    28: 1574073911,
    29: 1406483066,
    30: 772718594,
    31: 217452796,
    32: 383906305,
    33: 881281413,
    34: 138505899,
    35: 1077301330,
    36: 95965773,
    37: 354421652,
    38: 1652129367,
    39: 1949270830,
    40: 1517861961,
    41: 623007262,
    42: 223012305,
    43: 896927547,
    44: 1309822161,
    45: 65798023,
    46: 2040545405,
    47: 1572396041,
    48: 1705646018,
    49: 664834014,
    50: 995377258,
    51: 230496008,
    52: 1802605066,
    53: 1983198390,
    54: 818264924,
    55: 1282321578,
    56: 815697140,
    57: 62690744,
    58: 96820646,
    59: 38247358,
    60: 1021941654,
  },
};

void main() {
  test('pin: requested seeds 0..60 map to the measured derived attempt seeds (#61)', () {
    for (final entry in _convergence.entries) {
      final difficulty = DifficultyX.fromName(entry.key);
      final diverging = entry.value;
      for (var seed = 0; seed <= 60; seed++) {
        final c = generatedCase(difficulty, seed);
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
        final c = generatedCase(difficulty, seed);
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
          final a = generatedCase(difficulty, seed);
          final b = generatedCase(difficulty, seed + 1);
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
        final c = generatedCase(difficulty, seed);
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
