/// Latency and convergence sweep of bare `generateCase` (issue #98).
///
/// Run: `dart run tool/probe_latency.dart [<difficulty> [<start> <end>]]`
/// (defaults `hard 1 150`). One row is printed per seed as it is measured:
/// `hard 1 -> 555 ms clues=17`, or `hard 7 -> exhausts after 1234 ms` when
/// the seed's whole budget ends in a `StateError`. Two lines close the run:
/// `SUMMARY …` (seeds, ok, exhausts, p50, p95, max, mean) and `CLUES …`
/// (the shipped clue-count distribution).
///
/// Method — the evidence rule of issues #93 and #98: a `Stopwatch` around
/// the public `generateCase(difficulty, seed)` for each of 150 consecutive
/// seeds, streamed and summarized. p50 and p95 are nearest-rank quantiles
/// ([percentile]) of the successful seeds' wall times.
///
/// Read-only over the generator: every number is measured live. MANUAL
/// invocation only — never wired into `make quality` (same boundary as
/// tool/probe_convergence.dart). Usage errors exit 2, the
/// tool/flutter_test_lock.dart convention.
library;

import 'dart:io';

import 'package:murdoku/domain/generator/case_factory.dart';
import 'package:murdoku/domain/models.dart';

/// One measured seed: the wall time of the generator and the shipped clue
/// count. `clues == null` marks a seed whose whole budget exhausted.
typedef SweepRow = ({int seed, int ms, int? clues});

/// The sweep's summary. Quantiles and [totalMs] cover the successful seeds
/// only; they are -1 (0 for [totalMs]) when every seed exhausted.
typedef SweepSummary = ({
  int n,
  int ok,
  int exhausts,
  int totalMs,
  int p50,
  int p95,
  int max,
  Map<int, int> clueCounts,
});

/// The p-quantile (0..1) of the ascending [sortedMs], nearest rank: the
/// value at index `ceil(p * n) - 1`. -1 for an empty list.
int percentile(List<int> sortedMs, double p) =>
    sortedMs.isEmpty ? -1 : sortedMs[(p * sortedMs.length).ceil() - 1];

/// Measures the generator on every seed from [start] to [end] inclusive,
/// handing each row to [onRow] before the next seed starts. A `StateError`
/// from the generator is the measured result (an exhausted seed), never a
/// crash. [generate] is a seam for tests; it defaults to the public
/// generator at [difficulty].
List<SweepRow> sweepLatency(
  Difficulty difficulty, {
  int start = 1,
  int end = 150,
  void Function(SweepRow row)? onRow,
  MurderCase Function(int seed)? generate,
}) {
  final run =
      generate ?? (seed) => generateCase(difficulty: difficulty, seed: seed);
  return [
    for (var seed = start; seed <= end; seed++) _measure(seed, run, onRow),
  ];
}

SweepRow _measure(
  int seed,
  MurderCase Function(int seed) generate,
  void Function(SweepRow row)? onRow,
) {
  final watch = Stopwatch()..start();
  int? clues;
  try {
    clues = generate(seed).clues.length;
  } on StateError {
    // The whole budget exhausted: reported as the row's result.
  }
  final row = (seed: seed, ms: watch.elapsedMilliseconds, clues: clues);
  onRow?.call(row);
  return row;
}

/// Quantiles, totals and the clue-count histogram of [rows].
SweepSummary summarizeSweep(List<SweepRow> rows) {
  final times = [
    for (final r in rows)
      if (r.clues != null) r.ms,
  ]..sort();
  final clueCounts = <int, int>{};
  for (final r in rows) {
    final clues = r.clues;
    if (clues != null) {
      clueCounts.update(clues, (v) => v + 1, ifAbsent: () => 1);
    }
  }
  return (
    n: rows.length,
    ok: times.length,
    exhausts: rows.length - times.length,
    totalMs: times.fold(0, (a, b) => a + b),
    p50: percentile(times, 0.5),
    p95: percentile(times, 0.95),
    max: times.isEmpty ? -1 : times.last,
    clueCounts: clueCounts,
  );
}

/// One streamed row of [difficulty]: `hard 1 -> 555 ms clues=17`, or the
/// exhaust form when the seed found no case.
String formatRow(Difficulty difficulty, SweepRow row) => row.clues == null
    ? '${difficulty.name} ${row.seed} -> exhausts after ${row.ms} ms'
    : '${difficulty.name} ${row.seed} -> ${row.ms} ms clues=${row.clues}';

/// Parsed CLI usage: `[<difficulty> [<start> <end>]]`, defaults
/// `hard 1 150`. Null on any malformed invocation: an unknown difficulty,
/// a non-integer or negative bound, an inverted range, or a lone bound.
({Difficulty difficulty, int start, int end})? parseArgs(List<String> args) {
  if (args.isEmpty) return (difficulty: Difficulty.hard, start: 1, end: 150);
  // A lone difficulty sweeps its default range, per the advertised usage.
  if (args.length == 1) args = [args.first, '1', '150'];
  if (args.length != 3) return null;
  final difficulty = Difficulty.values
      .where((d) => d.name == args[0])
      .firstOrNull;
  final start = int.tryParse(args[1]);
  final end = int.tryParse(args[2]);
  if (difficulty == null ||
      start == null ||
      end == null ||
      start < 0 ||
      end < start) {
    return null;
  }
  return (difficulty: difficulty, start: start, end: end);
}

void main(List<String> args) {
  final parsed = parseArgs(args);
  if (parsed == null) {
    stderr.writeln(
      'probe_latency: usage: dart run tool/probe_latency.dart '
      '[<difficulty> [<start> <end>]]',
    );
    exitCode = 2;
    return;
  }
  final rows = sweepLatency(
    parsed.difficulty,
    start: parsed.start,
    end: parsed.end,
    onRow: (row) => stdout.writeln(formatRow(parsed.difficulty, row)),
  );
  final s = summarizeSweep(rows);
  final mean = s.ok == 0 ? -1 : (s.totalMs / s.ok).toStringAsFixed(0);
  stdout.writeln(
    'SUMMARY ${parsed.difficulty.name} seeds ${parsed.start}..${parsed.end} '
    'n=${s.n} ok=${s.ok} exhausts=${s.exhausts} '
    'p50=${s.p50}ms p95=${s.p95}ms max=${s.max}ms mean=${mean}ms',
  );
  final counts = s.clueCounts.keys.toList()..sort();
  stdout.writeln(
    'CLUES ${[for (final k in counts) '$k:${s.clueCounts[k]}'].join(' ')}',
  );
}
