import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// The generated case of (difficulty, seed), made once per test file.
///
/// `flutter test` runs every file in its own isolate, so the cache lives as
/// long as the file's run. Sweeps read the same seeds in several tests, and
/// a 9×9 hard case takes about half a second (issue #98), so repeated full
/// passes no longer fit a test run. A test that measures generation itself
/// (a counter, a timing) or needs a second, independent generation calls
/// `generateCase` directly.
MurderCase generatedCase(Difficulty difficulty, int seed) => _cases.putIfAbsent(
  '${difficulty.name}/$seed',
  () => generateCase(difficulty: difficulty, seed: seed),
);

final _cases = <String, MurderCase>{};
