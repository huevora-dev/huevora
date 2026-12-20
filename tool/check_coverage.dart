/// Coverage gate: fails when aggregate line coverage in an LCOV file
/// is below a specified minimum.
///
/// Usage:
///   dart tool/check_coverage.dart <lcov.info> <minimum-percent>
///
/// Aggregates LF (lines found) and LH (lines hit) across all source records.
///
/// Validates:
/// - LCOV source-record boundaries.
/// - Exactly one LF and LH summary per source record.
/// - Non-negative summary values.
/// - LH <= LF for every source record.
/// - A finite minimum percentage between 0 and 100.
///
/// Uses only dart:io.
library;

import 'dart:io';

Never _fail(String message) {
  stderr.writeln('coverage check failed: $message');
  exit(1);
}

int _parseCount(String value, String record, int lineNumber) {
  final count = int.tryParse(value);

  if (count == null || count < 0) {
    _fail('invalid $record value "$value" at line $lineNumber');
  }

  return count;
}

void main(List<String> args) {
  if (args.length != 2) {
    _fail('usage: dart tool/check_coverage.dart <lcov.info> <minimum-percent>');
  }

  final file = File(args[0]);

  if (!file.existsSync()) {
    _fail('${args[0]} does not exist');
  }

  final minimum = double.tryParse(args[1]);

  if (minimum == null || !minimum.isFinite || minimum < 0 || minimum > 100) {
    _fail('minimum must be a finite percentage between 0 and 100');
  }

  var totalFound = 0;
  var totalHit = 0;
  var recordCount = 0;

  var inRecord = false;
  var sourceFile = '';

  int? recordFound;
  int? recordHit;

  final lines = file.readAsLinesSync();

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final lineNumber = i + 1;

    if (line.isEmpty || line.startsWith('#')) {
      continue;
    }

    if (line.startsWith('TN:')) {
      if (inRecord) {
        _fail('TN record inside source record at line $lineNumber');
      }
      continue;
    }

    if (line.startsWith('SF:')) {
      if (inRecord) {
        _fail('nested SF record at line $lineNumber');
      }

      sourceFile = line.substring(3).trim();

      if (sourceFile.isEmpty) {
        _fail('empty source filename at line $lineNumber');
      }

      inRecord = true;
      recordFound = null;
      recordHit = null;
      continue;
    }

    if (line == 'end_of_record') {
      if (!inRecord) {
        _fail('end_of_record without an open source record at line $lineNumber');
      }

      if (recordFound == null) {
        _fail('missing LF record for $sourceFile');
      }

      if (recordHit == null) {
        _fail('missing LH record for $sourceFile');
      }

      if (recordHit > recordFound) {
        _fail('LH ($recordHit) exceeds LF ($recordFound) for $sourceFile');
      }

      totalFound += recordFound;
      totalHit += recordHit;
      recordCount++;

      inRecord = false;
      sourceFile = '';
      recordFound = null;
      recordHit = null;
      continue;
    }

    if (line.startsWith('LF:')) {
      if (!inRecord) {
        _fail('LF record outside a source record at line $lineNumber');
      }

      if (recordFound != null) {
        _fail('duplicate LF record for $sourceFile');
      }

      recordFound = _parseCount(line.substring(3), 'LF', lineNumber);
      continue;
    }

    if (line.startsWith('LH:')) {
      if (!inRecord) {
        _fail('LH record outside a source record at line $lineNumber');
      }

      if (recordHit != null) {
        _fail('duplicate LH record for $sourceFile');
      }

      recordHit = _parseCount(line.substring(3), 'LH', lineNumber);
      continue;
    }

    if (!inRecord) {
      _fail('unexpected LCOV record outside a source record at line $lineNumber');
    }

    // Other valid LCOV records (DA, FN, BRDA, etc.)
    // are not needed for aggregate line coverage.
  }

  if (inRecord) {
    _fail('unterminated LCOV source record for $sourceFile');
  }

  if (recordCount == 0) {
    _fail('no valid source records found in ${args[0]}');
  }

  if (totalFound == 0) {
    _fail('no instrumented lines found in ${args[0]}');
  }

  final percent = 100.0 * totalHit / totalFound;

  stdout.writeln(
    'line coverage ${percent.toStringAsFixed(2)}% '
    '($totalHit/$totalFound), minimum $minimum%',
  );

  if (percent < minimum) {
    _fail('below the $minimum% minimum');
  }

  stdout.writeln('coverage check passed');
}
