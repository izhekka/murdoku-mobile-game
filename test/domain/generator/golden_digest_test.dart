import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// FNV-1a 64-bit digest of the JSON-encoded case, printed as 16 hex digits
/// (high word then low word; avoids negative toRadixString output). The
/// generator output is pinned by digest so any refactor that changes the
/// generated content (e.g. a reordered RNG call during extraction) fails
/// loudly, even though the output would still be internally deterministic
/// (issue 35).
String digestCase(CaseData c) {
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(jsonEncode(c.toJson()))) {
    hash ^= byte;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  final hi = (hash >> 32) & 0xFFFFFFFF;
  final lo = hash & 0xFFFFFFFF;
  return '${hi.toRadixString(16).padLeft(8, '0')}'
      '${lo.toRadixString(16).padLeft(8, '0')}';
}

/// Golden digests captured for the issue-#93 interim configuration
/// (2026-11-27): the four killer-naming/proximity-victim exclusion classes
/// removed at the emit sites, the take-all per-type pool (the historical
/// cap 10 starved the uniqueness search — see the cap comment in
/// `case_factory.dart`), easy at 5×5 with unchanged knobs, standard at the
/// new 7×7 with retuned knobs, and hard kept at 7×7 with its pre-change
/// knobs (the 9×9 leg is deferred to #98). Regenerated with
/// `dart run tool/probe_convergence.dart digests`. The digest-literal-copy
/// in test/tool/probe_convergence_test.dart moves together with this map.
///
/// Re-pinned 2026-11-28 for issue #106 (deduction-chain gate): exactly
/// four easy digests moved (easy/101, /301, /23, /29 — the chain gate
/// picked a different clue set there); every other entry, the convergence
/// table and all stored attempt seeds measured unchanged.
/// Re-pinned 2026-11-28 for issue #113 (object cards mean the item
/// TYPE, same-room near, no tautology classes — generator tag 3):
/// every digest regenerates, no exhausts.
/// Re-pinned 2026-11-28 for issue #111 (object-cell clue kinds join the
/// pool, positive direction candidates capped at 2, negated directions
/// removed): every digest regenerates.
/// Re-pinned 2026-11-29 for issue #114 (ADR 0011: the fill and negated
/// top-up skip cards entailed by the guest's own cards — generator tag
/// 4): 16 of 27 digests regenerate (the attempts whose picked set never
/// gained an entailed card keep their digest), no exhausts.
/// Re-pinned 2026-11-29 for issue #115 (hard boards place 12 blocking
/// items from 3-6 repeated kinds — generator tag 5): exactly the 8 hard
/// digests regenerate; every easy and standard entry re-measured
/// byte-identical (the extra placement rng draws are hard-path only).
/// Re-pinned 2026-11-29 for issue #116 (ADR 0012: the minimize, coverage,
/// fill and negated top-up sites skip negated room cards the picked set
/// plus the visible map already force — generator tag 6): 9 of 27 digests
/// regenerate — standard/1, /101, /201, /211 and hard/101, /301, /401,
/// /112, /211; easy, the two daily-date entries and all other entries
/// re-measured byte-identical, no exhausts.
/// Re-pinned 2026-11-30 for issue #118 (rooms hold several guests; the
/// victim's room keeps exactly one — generator tag 7): every digest
/// regenerates, no exhausts.
/// Re-pinned 2026-11-30 for issue #117 (ADR 0013 possible-room closure —
/// generator tag 8): every digest but hard/1, easy/101 and easy/201-301
/// regenerates, no exhausts.
/// Re-pinned 2026-12-01 for issue #119 (ADR 0015 — generator tag 9):
/// every digest regenerates, no exhausts.
/// Re-pinned 2026-12-01 for issue #120 (deducer clash fix, generator tag
/// 9 unchanged): only hard/201 moved.
/// Re-pinned 2026-12-02 for issue #121 (ADR 0016 murderer-ambiguity gate —
/// generator tag 10): easy unchanged; standard and hard digests regenerate
/// except standard/201, /301 and hard/201, no exhausts.
/// Re-pinned 2026-12-02 for issue #122 (ADR 0017 victim-room pin filter —
/// generator tag 11): standard/11, hard/101 and hard/112 regenerate, no
/// exhausts.
/// Re-pinned 2026-12-02 for issue #123 (ADR 0018 compact rooms — generator
/// tag 12): every digest regenerates, no exhausts.
/// Re-pinned 2026-12-02 for issue #125 (ADR-free budget change: item count
/// round(g*g/3)+level^2, grouped furniture, pin-pair clue filter, gated
/// budget 600 — generator tag 13): every digest regenerates, no exhausts.
/// Re-pinned 2026-12-03 for issue #128 (ADR 0019 natural, themed
/// furniture — generator tag 14): every digest regenerates, no exhausts.
const golden = {
  'easy/1': 'd272b1a0c0c5db29',
  'easy/101': '56788a762abcb693',
  'easy/201': '88d6e7df2230c1c3',
  'easy/301': '962bbbda421dcf95',
  'easy/11': '3753de46adcbd08a',
  'easy/17': '02146190bbe2c7cb',
  'easy/23': 'b10594c1c148ee58',
  'easy/29': '42c5475d4606d9cf',
  'standard/1': '91a058d10402b23e',
  'standard/101': '186f1005fdc94258',
  'standard/201': '24f54f5a9f14fd36',
  'standard/301': '712b36b0e0e13c9c',
  'standard/11': 'd5556f789a2e0ec0',
  'standard/211': '2ce6716e2eafeeac',
  'standard/123': '98fd790660f50b2b',
  'standard/129': 'f2c79e4c6bf49081',
  'standard/20261119': 'f0c4a5da346dba9f',
  'standard/20261120': 'bfd276b18e0a9d0d',
  'hard/1': '51f01cdfbd033006',
  'hard/101': '5a986f7bc448bb22',
  'hard/201': 'c147b71cfab3211c',
  'hard/301': '6c4b928994d72ea8',
  'hard/401': '4b333e5e6057e1e8',
  'hard/11': '11a1096366078364',
  'hard/112': 'af43f58525f33f71',
  'hard/211': '1e913f53102f62c3',
};

void main() {
  test('seeded generator digests match the pinned goldens', () {
    for (final entry in golden.entries) {
      final parts = entry.key.split('/');
      final difficulty = DifficultyX.fromName(parts[0]);
      final seed = int.parse(parts[1]);
      final digest = digestCase(
        generateCase(difficulty: difficulty, seed: seed),
      );
      expect(
        digest,
        entry.value,
        reason: '$difficulty seed $seed drifted from the golden',
      );
    }
  });
}
