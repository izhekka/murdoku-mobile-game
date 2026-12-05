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
String digestCase(MurderCase c) {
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
/// Re-pinned 2026-12-01 for issue #120 (engine clash fix, generator tag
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
/// Re-pinned 2026-12-03 for issue #129 (ADR 0020 corner and alone clues,
/// hard clue mix — generator tag 15): every digest regenerates, no exhausts.
/// Re-pinned 2026-12-03 for issue #130 (ADR 0021 candidate gate, positional
/// cap — generator tag 16): every digest regenerates, no exhausts.
/// Re-pinned 2026-12-04 for issue #98 (hard boards at 9×9, clue window
/// 12–20, fresh layouts per widening window, guest-first placement —
/// generator tag 17): exactly the 8 hard digests regenerate; every easy and
/// standard entry re-measured byte-identical (300 seeds per level), no
/// exhausts.
/// Re-pinned 2026-12-05 for issue 137 (switchable classic/cozy item sets):
/// SERIALIZATION ONLY — `MurderCase.toJson` gained the mandated `'itemSet'`
/// key, so every digest regenerates with zero generation drift. Verified:
/// hashing the same JSON with the `itemSet` key removed reproduces the
/// pre-137 goldens byte-identically (spot-checked easy/1, /301,
/// standard/1, /20261119, hard/1 against the pre-pin values), no exhausts.
const golden = {
  'easy/1': '449af3d992bdd769',
  'easy/101': '7740899956a327f5',
  'easy/201': '3776184ac107aa85',
  'easy/301': '9b1eff145a544ac7',
  'easy/11': '9a919d2ca430a13f',
  'easy/17': 'bbff2b6fbb698330',
  'easy/23': '4cb92cef4a61390b',
  'easy/29': '7c39dab271ac4cd1',
  'standard/1': '500884434b0e8975',
  'standard/101': 'f4970cfef0ec4229',
  'standard/201': '5418fd5c2cfb6c4a',
  'standard/301': '194093def521b2ed',
  'standard/11': 'cf72d1b7987d52ce',
  'standard/211': 'c2c71bff1a44859d',
  'standard/123': '3bb516570803b670',
  'standard/129': 'f6b2b76fe8113386',
  'standard/20261119': '194d93b666bafb1b',
  'standard/20261120': '01434d488471b28e',
  'hard/1': 'cd089ae5d9d68a06',
  'hard/101': 'e12b790e3b307343',
  'hard/201': '509a3a804ae98819',
  'hard/301': 'e3a568b60069cc82',
  'hard/401': '144ea7a477dab412',
  'hard/11': '7d4a19975ea46548',
  'hard/112': '146713dbe509b096',
  'hard/211': '8c63af960241fb46',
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
