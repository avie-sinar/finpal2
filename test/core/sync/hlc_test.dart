import 'package:finance_planner/core/sync/hlc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tick advances wall time or the counter', () {
    const clock = Hlc(1000, 0, 'a');
    expect(clock.tick(2000), const Hlc(2000, 0, 'a'));
    expect(clock.tick(1000), const Hlc(1000, 1, 'a'));
    expect(clock.tick(500), const Hlc(1000, 1, 'a'));
  });

  test('receive never goes backwards', () {
    const local = Hlc(1000, 0, 'a');
    const remote = Hlc(1000, 5, 'b');
    expect(local.receive(remote, 500), const Hlc(1000, 6, 'a'));
    expect(
      local.receive(const Hlc(3000, 2, 'b'), 500),
      const Hlc(3000, 3, 'a'),
    );
    expect(local.receive(remote, 9000), const Hlc(9000, 0, 'a'));
  });

  test('encoding round trips and sorts like time', () {
    const clock = Hlc(1000, 2, 'dev-1');
    expect(clock.encode(), '000000000001000-00002-dev-1');
    expect(Hlc.parse(clock.encode()), clock);

    final ordered = [
      const Hlc(2000, 0, 'a'),
      const Hlc(1000, 3, 'a'),
      const Hlc(1000, 3, 'b'),
      const Hlc(1000, 0, 'z'),
    ]..sort();
    expect(
      ordered.map((h) => h.encode()).toList(),
      ([...ordered.map((h) => h.encode())]..sort()),
    );
  });

  test('parse rejects malformed values', () {
    expect(() => Hlc.parse('nope'), throwsFormatException);
  });
}
