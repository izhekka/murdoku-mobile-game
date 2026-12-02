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
const golden = {
  'easy/1': '83a2e66338739e41',
  'easy/101': 'c2a6352fd7d5899e',
  'easy/201': 'c3a52b95b0f35efb',
  'easy/301': '0460d037abadf226',
  'easy/11': '2cbac305d524944f',
  'easy/17': 'f2abb79447a0fe14',
  'easy/23': 'dfe9eb96ee2abd5f',
  'easy/29': '5d7f154263e8fb02',
  'standard/1': '4978136158ab4a4d',
  'standard/101': 'cde0e8d4b20073f0',
  'standard/201': '9793c26be3ae6d55',
  'standard/301': '10d66476879c33b0',
  'standard/11': '63fae0e6f588dd81',
  'standard/211': '2d5a34c76e5e122a',
  'standard/123': '27d71db9b577a533',
  'standard/129': '2bfae544fb7b25ab',
  'standard/20261119': 'a8615ce2355402f7',
  'standard/20261120': 'febbedf58892a1e6',
  'hard/1': '7b07f4f461c188e7',
  'hard/101': '3a328aa89d653e4c',
  'hard/201': 'db7b0e2d91d2a653',
  'hard/301': '226bc279aff99f16',
  'hard/401': 'e379214cda1ce595',
  'hard/11': '0191613c84d60d67',
  'hard/112': '8d5bacc13ae81ff8',
  'hard/211': 'cdf243dac4bd7984',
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
