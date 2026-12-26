import 'dart:math';

void main() {
  for (int i in [
    1,
    3,
    2,
    4,
    5,
    7,
    9,
    13,
    22,
    42,
    63,
    137,
    313,
    997,
    2026,
    99991,
  ]) {
    final r = Random(i);
    print(
      [2 + r.nextInt(2), for (var k = 1; k < 50; k++) r.nextInt(3)].join(" "),
    );
  }
}
