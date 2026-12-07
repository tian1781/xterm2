import 'dart:math';

import 'package:test/test.dart';
import 'package:xterm2_core/xterm2_core.dart';

// CloverTerm fork：宽字符快路径（Buffer.writeWide）必须与逐字 writeChar 留下的格子
// 完全一样。这里拿同一段输入分别走解析器（快路径）和逐字 Terminal.writeChar（慢路径），
// 逐格比对，覆盖折行、右边缘、插入模式、关自动折行、左右边距、字符集、字素拼接与韩文。

/// Everything a cell and a line can carry, and the cursor, as one string.
String _dump(Terminal terminal) {
  final out = StringBuffer();
  final buffer = terminal.buffer;
  final cell = CellData.empty();
  for (var y = 0; y < buffer.lines.length; y++) {
    final line = buffer.lines[y];
    out.write('$y${line.isWrapped ? 'w' : ''}:');
    for (var x = 0; x < line.length; x++) {
      line.getCellData(x, cell);
      out.write(' ${cell.content.toRadixString(16)}'
          '/${cell.foreground}/${cell.background}/${cell.flags}'
          '/${cell.underlineColor}'
          '/${line.getCombiningCharacters(x) ?? ''}');
    }
    out.writeln();
  }
  out.write('cursor ${buffer.cursorX},${buffer.cursorY}');
  return out.toString();
}

/// Writes [setup] through the parser to both, then [text] through the parser
/// (fast path) to one and one code point at a time through
/// [Terminal.writeChar] (slow path) to the other, and compares them.
void _expectSameAsWriteChar(
  String text, {
  String setup = '',
  int cols = 10,
  int rows = 4,
  String? reason,
}) {
  final fast = Terminal(maxLines: 20)..resize(cols, rows);
  final slow = Terminal(maxLines: 20)..resize(cols, rows);
  fast.write(setup);
  slow.write(setup);
  fast.write(text);
  for (final rune in text.runes) {
    slow.writeChar(rune);
  }
  expect(_dump(fast), _dump(slow), reason: reason ?? text);
}

void main() {
  group('wide characters on the fast path', () {
    test('a run of Chinese wraps like writeChar, padding the last column', () {
      _expectSameAsWriteChar('中文测试一二三四五六七八九十');
      _expectSameAsWriteChar('a中文测试一二三四五六七八九十', cols: 9);
      _expectSameAsWriteChar('中文', setup: 'abcdefghi');
      _expectSameAsWriteChar('中文', setup: 'abcdefghij');
    });

    test('runs that share one fast-path call with ASCII and punctuation', () {
      _expectSameAsWriteChar('这是一个测试，hello 世界！「引号」。');
      _expectSameAsWriteChar('ひらがなとカタカナ、ＦＵＬＬ　ｗｉｄｔｈ');
    });

    test('styles and overwritten wide cells', () {
      _expectSameAsWriteChar(
        '中文',
        setup: '\x1b[31;44;4m\x1b[58;5;3m测试一二\x1b[1;2H',
      );
      _expectSameAsWriteChar('中', setup: '测试一二\x1b[1;3H');
      _expectSameAsWriteChar('中文', setup: 'ab测试\x1b[1;2H');
    });

    test('falls back with insert mode, no auto wrap or left/right margins', () {
      _expectSameAsWriteChar('中文', setup: 'abcdef\x1b[4h\x1b[1;2H');
      _expectSameAsWriteChar('中文测试一二三', setup: 'abcdef\x1b[4h\x1b[1;2H');
      _expectSameAsWriteChar('中文测试一二三四五六', setup: '\x1b[?7l');
      _expectSameAsWriteChar(
        '中文测试一二三四五六',
        setup: '\x1b[?69h\x1b[3;8s\x1b[1;3H',
      );
    });

    test('a single-shifted or designated charset goes through writeChar', () {
      _expectSameAsWriteChar('中文', setup: '\x1b(0');
      _expectSameAsWriteChar('中文', setup: '\x1bN');
    });

    test('joins with what came before exactly as writeChar decides', () {
      // A prepended concatenation mark, an emoji with its presentation
      // selector, a combining mark, a ZWJ and a Hangul jamo before the run.
      for (final before in [
        '؀',
        '☕️',
        'é',
        '\u{1F468}‍',
        'ᄀ',
        '한',
      ]) {
        _expectSameAsWriteChar('中文测试', setup: before, reason: before);
      }
    });

    test('grapheme clustering off', () {
      _expectSameAsWriteChar('中文测试', setup: '؀\x1b[?2027l');
    });

    test('a terminal one column wide drops wide characters like writeChar',
        () {
      _expectSameAsWriteChar('中文', cols: 1);
      _expectSameAsWriteChar('a中', cols: 2);
    });

    test('random mixes of wide, narrow, joining and Hangul text', () {
      const pieces = [
        '中', '文', '，', '。', 'ア', 'Ｆ', '　', '⌚', 'a', ' ', '-',
        'é', 'Ж', '─', '́', '‍', '️', '؀', '한', 'ᄀ',
        'ᅡ', '😀', '\u{1F3FB}', '\u{1F1E8}', '\u{20000}', 'क्',
      ];
      final random = Random(20261208);
      for (var round = 0; round < 300; round++) {
        final text = StringBuffer();
        final length = random.nextInt(24);
        for (var i = 0; i < length; i++) {
          text.write(pieces[random.nextInt(pieces.length)]);
        }
        _expectSameAsWriteChar(
          text.toString(),
          setup: 'x' * random.nextInt(12),
          cols: 3 + random.nextInt(8),
          reason: 'round $round: ${text.toString().runes.toList()}',
        );
      }
    });
  });
}
