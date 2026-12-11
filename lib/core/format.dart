// Human-friendly formatting of sizes, durations and percentages.

const List<String> _byteUnits = ['B', 'KB', 'MB', 'GB', 'TB'];

/// Decimals shown for each entry of [_byteUnits]: whole bytes, one decimal
/// for KB and MB, two for GB and TB (most games are a few GB, where a single
/// decimal hides too much).
const List<int> _byteUnitDecimals = [0, 1, 1, 2, 2];

/// Formats a size with 1024-based units, the same way Windows Explorer and
/// most file managers do: `512 B`, `1.5 KB`, `700.0 MB`, `4.37 GB`.
/// Negative values keep the sign (used for "saved" when a CHD got bigger).
String formatBytes(int bytes) {
  final sign = bytes < 0 ? '-' : '';
  var value = bytes.abs().toDouble();
  var unit = 0;

  // Move up one unit while the number would be shown as 1024 or more.
  // Checking the rounded text (not the raw value) avoids "1024.0 KB".
  while (unit < _byteUnits.length - 1 &&
      double.parse(value.toStringAsFixed(_byteUnitDecimals[unit])) >= 1024) {
    value /= 1024;
    unit++;
  }

  final number = value.toStringAsFixed(_byteUnitDecimals[unit]);
  return '$sign$number ${_byteUnits[unit]}';
}

/// Formats a duration compactly: `12s`, `4m 05s`, `1h 02m 03s`.
String formatDuration(Duration duration) {
  final positive = duration.abs();
  final hours = positive.inHours;
  final minutes = positive.inMinutes.remainder(60);
  final seconds = positive.inSeconds.remainder(60);
  // No minus sign when the duration is shown as "0s".
  final sign = duration.isNegative && positive.inSeconds > 0 ? '-' : '';

  if (hours > 0) {
    return '$sign${hours}h ${_twoDigits(minutes)}m ${_twoDigits(seconds)}s';
  }
  if (minutes > 0) {
    return '$sign${minutes}m ${_twoDigits(seconds)}s';
  }
  return '$sign${seconds}s';
}

/// Formats a 0-100 percentage with one decimal: `45.3%`.
String formatPercent(double percent) {
  final text = percent.toStringAsFixed(1);
  // toStringAsFixed keeps the sign of tiny negative numbers ("-0.0").
  return text == '-0.0' ? '0.0%' : '$text%';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
