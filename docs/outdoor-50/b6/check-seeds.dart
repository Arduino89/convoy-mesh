import 'dart:math';

void main() {
  for (int seed = 10000; seed < 10064; seed++) {
    final r = Random(seed);
    print(
      [
        seed,
        2 + r.nextInt(2),
        for (var k = 1; k < 50; k++) r.nextInt(3),
      ].join(' '),
    );
  }
}
