import 'package:flutter_test/flutter_test.dart';
import 'package:handwriting_app/logic.dart';
import 'package:handwriting_app/models.dart';

InkStroke line(double x0, double y0, double x1, double y1) =>
    InkStroke(0, [InkPoint(x0, y0, 0), InkPoint(x1, y1, 100)]);

void main() {
  test('strokes are grouped into lines top to bottom', () {
    final lines = groupLines([
      line(0.1, 0.10, 0.15, 0.20),
      line(0.2, 0.11, 0.25, 0.21),
      line(0.1, 0.50, 0.15, 0.60),
      line(0.22, 0.08, 0.221, 0.081), // dot of an i
    ]);
    expect(lines.length, 2);
    expect(lines.first.length, 3);
  });

  test('only similar words are learned', () {
    expect(learnable('teh cat sat', 'the cat sat'), [('teh', 'the')]);
    expect(learnable('I like apples', 'I like oranges'), isEmpty);
    expect(learnable('a cat', 'a big cat'), isEmpty);
    expect(learnable('helo, world', 'hello, world'), [('helo', 'hello')]);
  });

  test('suggestions keep punctuation and capitals', () {
    const memory = {'teh': 'the'};
    expect(suggestionFor('teh,', memory), 'the,');
    expect(suggestionFor('Teh', memory), 'The');
    expect(suggestionFor('cat', memory), null);
  });

  test('uncertain words come from the other candidates', () {
    expect(alternatives(['the cat', 'the oat', 'thecat']), [
      <String>[],
      ['oat'],
    ]);
  });

  test('profile words are preferred', () {
    expect(preferTerms(['hi Rani', 'hi Ravi'], ['Ravi']), 'hi Ravi');
  });

  test('pad messages are validated', () {
    expect(
      validateMessage({'type': 'point', 'x': 0.5, 'y': 0.5, 't_ms': 1}),
      isNotNull,
    );
    expect(
      validateMessage({'type': 'point', 'x': 5, 'y': 0.5, 't_ms': 1}),
      isNull,
    );
    expect(validateMessage({'type': 'format_disk'}), isNull);
    expect(validateMessage('text'), isNull);
    expect(validateMessage({'type': 'hello'}), isNull);
    expect(validateMessage({'type': 'pair_request', 'pairing_code': '123456'}), isNotNull);
    expect(validateMessage({'type': 'stroke_start'}), isNotNull);
  });

  test('strokes survive saving', () {
    final s = InkStroke(2, [const InkPoint(0.25, 0.75, 9, 0.5)]);
    final back = InkStroke.fromJson(s.toJson());
    expect(back.page, 2);
    expect(back.points.single.y, 0.75);
  });

  test('replay time only moves forward', () {
    final t = replayTimeline([line(0, 0, 1, 1), line(0, 0, 1, 1)]);
    expect(t[1].first > t[0].last, true);
  });

  test('profile ids and file names', () {
    expect(nextProfileId(['HC001', 'HC007', 'x']), 'HC008');
    expect(nextProfileId([]), 'HC001');
    expect(safeFileName('a/b: c?'), 'ab_c');
  });
}
