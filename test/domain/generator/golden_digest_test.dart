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
const golden = {
  'easy/1': '9a4cde0e044d3e9e',
  'easy/101': '6c843c803a3c0232',
  'easy/201': 'b673549009cbe542',
  'easy/301': '43e7b2f6efc79ee3',
  'easy/11': 'cab6ed49a5e56886',
  'easy/17': 'a8f250550c1e8032',
  'easy/23': '47ae58e009f30b4b',
  'easy/29': '93011d10ce3faa2c',
  'standard/1': '3c8a98e8071ff570',
  'standard/101': 'ae98e98fac4898bd',
  'standard/201': 'ec9b266ca8018da7',
  'standard/301': 'eac5fb8dfcd4fb4c',
  'standard/11': 'ad9252e9a7ae043c',
  'standard/211': '569232c36bb3b994',
  'standard/123': 'dd7302e6ad21e5b0',
  'standard/129': 'f542138daaf5b283',
  'standard/20261119': 'd6e8dbe5b4d2ce2d',
  'standard/20261120': '9b1cffd6b5c19d1b',
  'hard/1': '8c82c358ed6d8af9',
  'hard/101': '6d31f6c55d576fa6',
  'hard/201': '3c648a47d4a441af',
  'hard/301': '9b52ffe6e9655033',
  'hard/401': 'd4e0fbed2abda36a',
  'hard/11': '8e3d86d0cb5f2212',
  'hard/112': 'cc4305868e85f366',
  'hard/211': '76cc2dedd10ec756',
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
