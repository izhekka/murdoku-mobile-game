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
const golden = {
  'easy/1': '2acbf2351b25cf34',
  'easy/101': '7aefd210c3d4353d',
  'easy/201': '69b1b6da158b12c4',
  'easy/301': '6e1b9271d4f81b4a',
  'easy/11': 'b0d9a6a616e8861d',
  'easy/17': 'db56c0f13ee15d5c',
  'easy/23': '8753afcb8b010a15',
  'easy/29': '96445193ad58d66d',
  'standard/1': '5e407789293d10fd',
  'standard/101': 'c430b0b26b493d4f',
  'standard/201': '34fe42923a9951fb',
  'standard/301': 'c72563e3d6ef05fc',
  'standard/11': 'd1aa2f37389537a0',
  'standard/211': '1dda35b47eddb1b7',
  'standard/123': '58fdf4f681732e2a',
  'standard/129': '74da22ae69f4cdba',
  'standard/20261119': '2fc2182a915ec944',
  'standard/20261120': '353df4e4200841e5',
  'hard/1': 'a5d9984c258a49a7',
  'hard/101': '7eb612b1960ddfa3',
  'hard/201': '1e84ff2a34320fbf',
  'hard/301': '5abd3658c698bb3d',
  'hard/401': 'fbcba5bc582d4558',
  'hard/11': 'd0591fe07b878cbf',
  'hard/112': 'dfeb10de4ac6561d',
  'hard/211': '5ae3217d15d0553d',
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
