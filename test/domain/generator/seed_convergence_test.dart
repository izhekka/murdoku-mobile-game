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
    0: 565798388,
    1: 151149761,
    2: 776627590,
    3: 2072095113,
    4: 1268297776,
    5: 596231002,
    6: 1842403984,
    7: 2065162004,
    8: 1669809354,
    9: 1047552100,
    10: 691144057,
    11: 1966783341,
    12: 1461795772,
    13: 905478609,
    14: 476025610,
    15: 887756089,
    16: 1285859517,
    17: 887680465,
    18: 576176152,
    19: 1866668612,
    20: 1382288114,
    21: 937960903,
    22: 914179662,
    23: 1565063982,
    24: 1535107575,
    25: 114556472,
    26: 2047477467,
    27: 122973122,
    28: 863116194,
    29: 2025904127,
    30: 1775512178,
    31: 74379621,
    32: 1233104197,
    33: 34105543,
    34: 1507107853,
    35: 113255102,
    36: 1834291426,
    37: 1870007832,
    38: 380927664,
    39: 1565407014,
    40: 517196842,
    41: 1001954597,
    42: 1416787490,
    43: 1561734792,
    44: 1745468151,
    45: 213928662,
    46: 773992455,
    47: 591059996,
    48: 952627556,
    49: 1113770207,
    50: 1096836912,
    51: 1703413493,
    52: 635735079,
    53: 665525204,
    54: 1775498101,
    55: 1938557595,
    56: 1385470105,
    57: 1381736465,
    58: 913996152,
    59: 1823867422,
    60: 1403540709,
  },
  'standard': {
    0: 1503512311,
    1: 779974557,
    2: 1907894934,
    3: 961306283,
    4: 1583439631,
    5: 605154723,
    6: 823019643,
    7: 1914160807,
    8: 613236571,
    9: 1307046205,
    10: 450026949,
    11: 1392561654,
    12: 2113656292,
    13: 558105585,
    14: 1159283786,
    15: 426249176,
    16: 1660602566,
    17: 1742996030,
    18: 1242819649,
    19: 178994280,
    20: 632558103,
    21: 98827206,
    22: 503872378,
    23: 1899031924,
    24: 1545240001,
    25: 1730661897,
    26: 322929615,
    27: 78003592,
    28: 1722639280,
    29: 770122158,
    30: 64743684,
    31: 232849829,
    32: 1390784608,
    33: 1593393475,
    34: 731743414,
    35: 1605021787,
    36: 1231858589,
    37: 168755156,
    38: 711392657,
    39: 1425527293,
    40: 1608780222,
    41: 1493841126,
    42: 2126241668,
    43: 253890477,
    44: 636764321,
    45: 849014403,
    46: 2129952968,
    47: 331731517,
    48: 470001863,
    49: 1107708558,
    50: 31355242,
    51: 1613502185,
    52: 1209876898,
    53: 1895193362,
    54: 35846259,
    55: 1672917762,
    56: 1630343187,
    57: 211585625,
    58: 392545084,
    59: 819116092,
    60: 1828106642,
  },
  'hard': {
    0: 1103727299,
    1: 876413432,
    2: 265082669,
    3: 1610844614,
    4: 502776685,
    5: 800045415,
    6: 1173317217,
    7: 956987795,
    8: 623581513,
    9: 1307046205,
    10: 1338390355,
    11: 5062083,
    12: 1903175515,
    13: 1331216116,
    14: 1275235091,
    15: 1138447099,
    16: 1492011116,
    17: 2074729760,
    18: 2030832252,
    19: 287659633,
    20: 1794437641,
    21: 31708554,
    22: 1783821145,
    23: 1241624302,
    24: 397797555,
    25: 1156660399,
    26: 1862029061,
    27: 1210138457,
    28: 1868531502,
    29: 758703585,
    30: 1047153857,
    31: 495969745,
    32: 1587225857,
    33: 324434343,
    34: 804846343,
    35: 1134034248,
    36: 386520013,
    37: 1253911841,
    38: 402529946,
    39: 1724378082,
    40: 1904309037,
    41: 1553993222,
    42: 1825930446,
    43: 1274915711,
    44: 1308974216,
    45: 117298219,
    46: 608620382,
    47: 2033895389,
    48: 679999396,
    49: 1300071870,
    50: 913073156,
    51: 425437623,
    52: 2006245557,
    53: 312124427,
    54: 1816631767,
    55: 1031635237,
    56: 216838549,
    57: 1053071212,
    58: 1583205664,
    59: 1233417214,
    60: 1759033149,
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
