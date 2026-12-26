import 'dart:math';

void main() {
  for (final seed in [
    1, 3, 2, 4, 5, 7, 9, 13, 22, 42, 63, 137, 313, 997, 2026, 99991,
    for (var k = 10000; k < 10064; k++) k,
  ]) {
    final r = Random(seed);
    print([
      seed,
      2 + r.nextInt(2),
      for (var k = 1; k < 50; k++) r.nextInt(2),
    ].join(' '));
  }
}
