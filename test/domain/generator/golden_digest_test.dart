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
const golden = {
  'easy/1': '7ca3fcfd4e03c396',
  'easy/101': '7b55693046d3ce79',
  'easy/201': '7da72a0f432defc1',
  'easy/301': 'f862dfe9691f1f39',
  'easy/11': 'a50bf6d934508bb0',
  'easy/17': 'fa3d89805cb3d924',
  'easy/23': '4ea9125a7e0d7c6d',
  'easy/29': '41fc10e39cba7a99',
  'standard/1': 'a0ee019c4f4c086d',
  'standard/101': '8ac9d39454676e8c',
  'standard/201': '34e62cf856e74eab',
  'standard/301': 'b1e8c2283ca9b3dc',
  'standard/11': '5adda96d287ee572',
  'standard/211': 'cdf98fe193c8a258',
  'standard/123': '66a05126803b1a98',
  'standard/129': 'e0dfc6115f9b78d7',
  'standard/20261119': '437bc783988f3078',
  'standard/20261120': 'a269172c7f14b4c8',
  'hard/1': 'de3e24c61cea34aa',
  'hard/101': '92da33b25598308f',
  'hard/201': 'e0778aa09fea61a3',
  'hard/301': '65f5ea5ede1a976e',
  'hard/401': 'ca181a15a56fdd5e',
  'hard/11': 'ad761dc7c0de5588',
  'hard/112': '62c50f95ec46cdfd',
  'hard/211': '850caf25a22667f2',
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
