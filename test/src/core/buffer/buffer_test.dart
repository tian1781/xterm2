import 'package:test/test.dart';
import 'package:xterm2/xterm.dart';

void main() {
  group('Buffer.writeChar()', () {
    test('returns the resolved display width', () {
      final terminal = Terminal();

      expect(terminal.buffer.writeChar('a'.codeUnitAt(0)), 1);
      expect(terminal.buffer.writeChar('界'.codeUnitAt(0)), 2);
      expect(terminal.buffer.writeChar(0x0301), 0);
    });

    test('shifts cells in insert mode', () {
      final terminal = Terminal()..resize(5, 3);
      terminal.write('abcde\r\x1b[2C\x1b[4hX');

      expect(terminal.buffer.lines[0].toString(), 'abXcd');
    });

    test('shifts two cells for wide glyphs in insert mode', () {
      final terminal = Terminal()..resize(6, 3);
      terminal.write('abcd\r\x1b[C\x1b[4h界');

      expect(terminal.buffer.lines[0].toString(), 'a界bcd');
      expect(terminal.buffer.lines[0].getWidth(1), 2);
      expect(terminal.buffer.lines[0].getWidth(2), 0);
    });

    test('overwrites cells after insert mode is disabled', () {
      final terminal = Terminal()..resize(5, 3);
      terminal.write('abcde\r\x1b[2C\x1b[4hX\x1b[4lY');

      expect(terminal.buffer.lines[0].toString(), 'abXYd');
    });

    test('wraps a wide character before the right margin', () {
      final terminal = Terminal()..resize(4, 3);

      terminal.write('abc界');

      expect(terminal.buffer.lines[0].toString(), 'abc');
      expect(terminal.buffer.lines[1].toString(), '界');
      expect(terminal.buffer.lines[1].isWrapped, isTrue);
      expect(terminal.buffer.lines[1].getWidth(0), 2);
      expect(terminal.buffer.lines[1].getWidth(1), 0);
      expect(terminal.buffer.cursorX, 2);
      expect(terminal.buffer.cursorY, 1);
      expect(terminal.buffer.getText(), startsWith('abc界'));
    });

    test('overwrites the last column when autowrap is disabled', () {
      final terminal = Terminal()..resize(4, 3);
      terminal.write('\x1b[?7labcdX');

      expect(terminal.buffer.lines[0].toString(), 'abcX');
      expect(terminal.buffer.cursorY, 0);
    });

    test('suppresses a wide character that cannot fit without wrap', () {
      final terminal = Terminal()..resize(4, 3);
      terminal.write('\x1b[?7labc界X');

      expect(terminal.buffer.lines[0].toString(), 'abcX');
      expect(terminal.buffer.cursorY, 0);
    });

    test('overwriting wide glyph trailing spacer clears the wide glyph', () {
      final terminal = Terminal()..resize(4, 3);
      terminal.write('界\r\x1b[CX');

      final line = terminal.buffer.lines[0];
      expect(line.toString(), 'X');
      expect(line.getCodePoint(0), 0);
      expect(line.getWidth(0), 0);
      expect(line.getCodePoint(1), 'X'.codeUnitAt(0));
      expect(line.getWidth(1), 1);
    });

    test('overwriting across a wide glyph clears its spacer', () {
      final terminal = Terminal()..resize(5, 3);
      terminal.write('a界d\r界');

      final line = terminal.buffer.lines[0];
      expect(line.toString(), '界d');
      expect(line.getWidth(0), 2);
      expect(line.getWidth(1), 0);
      expect(line.getCodePoint(2), 0);
      expect(line.getWidth(2), 0);
      expect(line.getCodePoint(3), 'd'.codeUnitAt(0));
    });
  });

  group('Buffer.getText()', () {
    test('should return the text', () {
      final terminal = Terminal();
      terminal.write('Hello World');
      expect(terminal.buffer.getText(), startsWith('Hello World'));
    });

    test('includes content in the final column', () {
      final terminal = Terminal()..resize(3, 2);
      terminal.write('abc');

      expect(terminal.buffer.getText(), startsWith('abc'));
    });

    test('expands ranges that split a wide grapheme', () {
      final terminal = Terminal()..resize(4, 2);
      terminal.write('好x');

      expect(
        terminal.buffer.getText(
          BufferRangeLine(const CellOffset(1, 0), const CellOffset(2, 0)),
        ),
        '好',
      );
      expect(
        terminal.buffer.getText(
          BufferRangeLine(const CellOffset(0, 0), const CellOffset(1, 0)),
        ),
        '好',
      );
    });

    test('can handle line wrap', () {
      final terminal = Terminal();
      terminal.resize(10, 10);

      final line1 = 'This is a long line that should wrap';
      final line2 = 'This is a short line';
      final line3 = 'This is a long long long long line that should wrap';
      final line4 = 'Short';

      terminal.write('$line1\r\n');
      terminal.write('$line2\r\n');
      terminal.write('$line3\r\n');
      terminal.write('$line4\r\n');

      final lines = terminal.buffer.getText().split('\n');
      expect(lines[0], line1);
      expect(lines[1], line2);
      expect(lines[2], line3);
      expect(lines[3], line4);
    });

    test('can handle negative start', () {
      final terminal = Terminal();

      terminal.write('Hello World');

      expect(
        terminal.buffer.getText(
          BufferRangeLine(CellOffset(-100, -100), CellOffset(100, 100)),
        ),
        startsWith('Hello World'),
      );
    });

    test('can handle invalid end', () {
      final terminal = Terminal();

      terminal.write('Hello World');

      expect(
        terminal.buffer.getText(
          BufferRangeLine(CellOffset(0, 0), CellOffset(100, 100)),
        ),
        startsWith('Hello World'),
      );
    });

    test('can handle reversed range', () {
      final terminal = Terminal();

      terminal.write('Hello World');

      expect(
        terminal.buffer.getText(
          BufferRangeLine(CellOffset(5, 5), CellOffset(0, 0)),
        ),
        startsWith('Hello World'),
      );
    });

    test('can handle block range', () {
      final terminal = Terminal();

      terminal.write('Hello World\r\n');
      terminal.write('Nice to meet you\r\n');

      expect(
        terminal.buffer.getText(
          BufferRangeBlock(CellOffset(2, 0), CellOffset(5, 1)),
        ),
        startsWith('llo\nce '),
      );
    });

    test('preserves wrapped rows in block ranges', () {
      final terminal = Terminal()..resize(5, 3);

      terminal.write('abcdefghi');

      expect(
        terminal.buffer.getText(
          BufferRangeBlock(const CellOffset(1, 0), const CellOffset(3, 1)),
        ),
        'bc\ngh',
      );
    });

    test('can trim trailing whitespace at hard line breaks', () {
      final terminal = Terminal()..resize(5, 3);
      terminal.write('1AB  \r\n2EFGH');

      final range = BufferRangeLine(
        const CellOffset(0, 0),
        const CellOffset(3, 1),
      );

      expect(terminal.buffer.getText(range), '1AB  \n2EF');
      expect(terminal.buffer.getText(range, true), '1AB\n2EF');
    });

    test('keeps trailing whitespace inside soft-wrapped selections', () {
      final terminal = Terminal()..resize(5, 3);
      terminal.write('1AB  2EF');

      final range = BufferRangeLine(
        const CellOffset(0, 0),
        const CellOffset(3, 1),
      );

      expect(terminal.buffer.getText(range, true), '1AB  2EF');
    });
  });

  group('Buffer.resize()', () {
    test('should resize the buffer', () {
      final terminal = Terminal();
      terminal.resize(10, 10);

      expect(terminal.viewWidth, 10);
      expect(terminal.viewHeight, 10);

      for (var i = 0; i < terminal.lines.length; i++) {
        final line = terminal.lines[i];
        expect(line.length, 10);
      }

      terminal.resize(20, 20);

      expect(terminal.viewWidth, 20);
      expect(terminal.viewHeight, 20);

      for (var i = 0; i < terminal.lines.length; i++) {
        final line = terminal.lines[i];
        expect(line.length, 20);
      }
    });
  });

  group('Buffer.deleteLines()', () {
    test('works', () {
      final terminal = Terminal();
      terminal.resize(10, 10);

      for (var i = 1; i <= 10; i++) {
        terminal.write('line$i');

        if (i < 10) {
          terminal.write('\r\n');
        }
      }

      terminal.setMargins(3, 7);
      terminal.setCursor(0, 5);

      terminal.buffer.deleteLines(1);

      expect(terminal.buffer.lines[2].toString(), 'line3');
      expect(terminal.buffer.lines[3].toString(), 'line4');
      expect(terminal.buffer.lines[4].toString(), 'line5');
      expect(terminal.buffer.lines[5].toString(), 'line7');
      expect(terminal.buffer.lines[6].toString(), 'line8');
      expect(terminal.buffer.lines[7].toString(), '');
      expect(terminal.buffer.lines[8].toString(), 'line9');
      expect(terminal.buffer.lines[9].toString(), 'line10');
    });
  });

  group('Buffer.insertLines()', () {
    test('works', () {
      final terminal = Terminal();

      for (var i = 0; i < 10; i++) {
        terminal.write('line$i\r\n');
      }

      print(terminal.buffer);

      terminal.setMargins(2, 6);
      terminal.setCursor(0, 4);

      print(terminal.buffer.absoluteCursorY);

      terminal.buffer.insertLines(1);

      print(terminal.buffer);

      expect(terminal.buffer.lines[3].toString(), 'line3');
      expect(terminal.buffer.lines[4].toString(), ''); // inserted
      expect(terminal.buffer.lines[5].toString(), 'line4'); // moved
      expect(terminal.buffer.lines[6].toString(), 'line5'); // moved
      expect(terminal.buffer.lines[7].toString(), 'line7');
    });

    test('has no effect if cursor is out of scroll region', () {
      final terminal = Terminal();

      for (var i = 0; i < 10; i++) {
        terminal.write('line$i\r\n');
      }

      terminal.setMargins(2, 6);
      terminal.setCursor(0, 1);

      terminal.buffer.insertLines(1);

      expect(terminal.buffer.lines[2].toString(), 'line2');
      expect(terminal.buffer.lines[3].toString(), 'line3');
      expect(terminal.buffer.lines[4].toString(), 'line4');
      expect(terminal.buffer.lines[5].toString(), 'line5');
      expect(terminal.buffer.lines[6].toString(), 'line6');
      expect(terminal.buffer.lines[7].toString(), 'line7');
    });
  });

  group('Buffer.getWordBoundary supports custom word separators', () {
    test('can set word separators', () {
      final terminal = Terminal(wordSeparators: {'o'.codeUnitAt(0)});

      terminal.write('Hello World');

      expect(
        terminal.mainBuffer.getWordBoundary(CellOffset(0, 0)),
        BufferRangeLine(CellOffset(0, 0), CellOffset(4, 0)),
      );

      expect(
        terminal.mainBuffer.getWordBoundary(CellOffset(5, 0)),
        BufferRangeLine(CellOffset(5, 0), CellOffset(7, 0)),
      );
    });
  });

  group('Buffer.getWordBoundary preserves wide graphemes', () {
    test('selects a CJK word across spacer cells', () {
      final terminal = Terminal()..resize(10, 2);
      terminal.write('你好 world');

      final boundary = terminal.buffer.getWordBoundary(
        const CellOffset(1, 0),
      );

      expect(boundary?.begin, const CellOffset(0, 0));
      expect(boundary?.end, const CellOffset(4, 0));
      expect(terminal.buffer.getText(boundary), '你好');
    });

    test('selects words across soft-wrapped lines', () {
      final terminal = Terminal()..resize(5, 3);
      terminal.write('helloworld');

      final boundary = terminal.buffer.getWordBoundary(
        const CellOffset(1, 1),
      );

      expect(boundary?.begin, const CellOffset(0, 0));
      expect(boundary?.end, const CellOffset(5, 1));
      expect(terminal.buffer.getText(boundary), 'helloworld');
    });

    test('stops at separators across soft-wrapped lines', () {
      final terminal = Terminal()..resize(5, 3);
      terminal.write('hello,world');

      final boundary = terminal.buffer.getWordBoundary(
        const CellOffset(1, 1),
      );

      expect(boundary?.begin, const CellOffset(1, 1));
      expect(boundary?.end, const CellOffset(1, 2));
      expect(terminal.buffer.getText(boundary), 'world');
    });

    test('keeps path and filename punctuation inside words', () {
      final terminal = Terminal()..resize(30, 2);
      terminal.write('src/foo-bar.dart');

      final boundary = terminal.buffer.getWordBoundary(
        const CellOffset(5, 0),
      );

      expect(boundary?.begin, const CellOffset(0, 0));
      expect(boundary?.end, const CellOffset(16, 0));
      expect(terminal.buffer.getText(boundary), 'src/foo-bar.dart');
    });

    test('breaks at shell punctuation', () {
      final terminal = Terminal()..resize(30, 2);
      terminal.write('echo (foo,bar)');

      final boundary = terminal.buffer.getWordBoundary(
        const CellOffset(11, 0),
      );

      expect(boundary?.begin, const CellOffset(10, 0));
      expect(boundary?.end, const CellOffset(13, 0));
      expect(terminal.buffer.getText(boundary), 'bar');
    });
  });

  group('Buffer.getLineBoundary', () {
    test('selects soft-wrapped logical lines', () {
      final terminal = Terminal()..resize(5, 4);
      terminal.write('old\r\nhelloworld\r\nafter');

      final boundary = terminal.buffer.getLineBoundary(
        const CellOffset(1, 2),
      );

      expect(boundary?.begin, const CellOffset(0, 1));
      expect(boundary?.end, const CellOffset(5, 2));
      expect(terminal.buffer.getText(boundary), 'helloworld');
    });

    test('keeps hard line breaks separate', () {
      final terminal = Terminal()..resize(5, 4);
      terminal.write('hello\r\nworld');

      final boundary = terminal.buffer.getLineBoundary(
        const CellOffset(1, 1),
      );

      expect(boundary?.begin, const CellOffset(0, 1));
      expect(boundary?.end, const CellOffset(5, 1));
      expect(terminal.buffer.getText(boundary), 'world');
    });

    test('trims soft-wrapped leading and trailing whitespace', () {
      final terminal = Terminal()..resize(5, 10);
      terminal.write(' 12 34012             \n 123');

      final firstBoundary = terminal.buffer.getLineBoundary(
        const CellOffset(1, 0),
      );
      final secondBoundary = terminal.buffer.getLineBoundary(
        const CellOffset(1, 1),
      );

      expect(firstBoundary?.begin, const CellOffset(1, 0));
      expect(firstBoundary?.end, const CellOffset(4, 1));
      expect(secondBoundary?.begin, const CellOffset(1, 0));
      expect(secondBoundary?.end, const CellOffset(4, 1));
      expect(terminal.buffer.getText(firstBoundary), '12 34012');
    });
  });

  test('does not delete lines beyond the scroll region', () {
    final terminal = Terminal();
    terminal.resize(10, 10);

    for (var i = 1; i <= 10; i++) {
      terminal.write('line$i');

      if (i < 10) {
        terminal.write('\r\n');
      }
    }

    terminal.setMargins(3, 7);
    terminal.setCursor(0, 5);

    terminal.buffer.deleteLines(20);

    expect(terminal.buffer.lines[2].toString(), 'line3');
    expect(terminal.buffer.lines[3].toString(), 'line4');
    expect(terminal.buffer.lines[4].toString(), 'line5');
    expect(terminal.buffer.lines[5].toString(), '');
    expect(terminal.buffer.lines[6].toString(), '');
    expect(terminal.buffer.lines[7].toString(), '');
    expect(terminal.buffer.lines[8].toString(), 'line9');
    expect(terminal.buffer.lines[9].toString(), 'line10');
  });

  group('Buffer.eraseDisplayFromCursor()', () {
    test('works', () {
      final terminal = Terminal();
      terminal.resize(3, 3);
      terminal.write('123\r\n456\r\n789');

      terminal.setCursor(1, 1);
      terminal.buffer.eraseDisplayFromCursor();

      expect(terminal.buffer.lines[0].toString(), '123');
      expect(terminal.buffer.lines[1].toString(), '4');
      expect(terminal.buffer.lines[2].toString(), '');
    });
  });

  group('Buffer.eraseLineToCursor()', () {
    test('erases the cursor cell', () {
      final terminal = Terminal();
      terminal.resize(5, 3);
      terminal.write('abcde');

      terminal.setCursor(2, 0);
      terminal.buffer.eraseLineToCursor();

      expect(terminal.buffer.lines[0].toString(), 'de');
      expect(terminal.buffer.lines[0].getCodePoint(2), 0);
    });
  });

  group('Buffer.eraseDisplayToCursor()', () {
    test('erases the cursor cell', () {
      final terminal = Terminal();
      terminal.resize(3, 3);
      terminal.write('123\r\n456\r\n789');

      terminal.setCursor(1, 1);
      terminal.buffer.eraseDisplayToCursor();

      expect(terminal.buffer.lines[0].toString(), '');
      expect(terminal.buffer.lines[1].toString(), '6');
      expect(terminal.buffer.lines[1].getCodePoint(1), 0);
      expect(terminal.buffer.lines[2].toString(), '789');
    });
  });

  group('lines falling off a full scrollback are reused', () {
    /// A terminal whose scrollback is already full (it starts at 24 rows, so
    /// it holds 24 lines even after shrinking to [rows]).
    Terminal filled({int cols = 10, int rows = 3, bool reflow = true}) {
      final terminal = Terminal(maxLines: 5, reflowEnabled: reflow)
        ..resize(cols, rows);
      for (var i = 0; i < 40; i++) {
        terminal.write('$i\r\n');
      }
      terminal.write('end');
      expect(terminal.buffer.lines.isFull, isTrue);
      return terminal;
    }

    BufferLine last(Terminal terminal) =>
        terminal.buffer.lines[terminal.buffer.lines.length - 1];

    test('a line feed at the bottom reuses the line that falls off the top',
        () {
      final terminal = filled();
      final oldest = terminal.buffer.lines[0];
      final second = terminal.buffer.lines[1].toString();

      terminal.write('\r\nnext');

      expect(last(terminal), same(oldest));
      expect(oldest.toString(), 'next');
      expect(terminal.buffer.lines[0].toString(), second);
      expect(terminal.buffer.lines[terminal.buffer.lines.length - 2].toString(),
          'end');
    });

    test('the same holds with an explicit full-screen scroll region', () {
      final terminal = filled();
      terminal.write('\x1b[1;3r\x1b[3;1H');
      final oldest = terminal.buffer.lines[0];

      terminal.write('\r\nnext');

      expect(last(terminal), same(oldest));
      expect(oldest.toString(), 'next');
    });

    test('a reused line starts out blank', () {
      // Lines from before the resize are sized for 80 columns and are never
      // reused; scroll them all out so the line written next is a 4-column one.
      final terminal = filled(cols: 4);
      terminal.write('\r\n');
      // Colors, a wide glyph, a combining mark, an underline color and a soft
      // wrap: everything a line can carry.
      terminal.write('\x1b[31;44;4m\x1b[58;5;3m界e\u0301xyz\x1b[0m');
      final wrapped = terminal.buffer.currentLine;
      expect(wrapped.isWrapped, isTrue);
      final firstDirty =
          terminal.buffer.lines[terminal.buffer.absoluteCursorY - 1];
      expect(firstDirty.hasCombiningCharacters, isTrue);
      expect(firstDirty.getUnderlineColor(0), isNot(0));

      while (!identical(terminal.buffer.lines[0], firstDirty)) {
        terminal.write('\r\nx');
      }
      terminal.write('\r\nr');

      final reused = last(terminal);
      expect(reused, same(firstDirty));
      expect(reused.toString(), 'r');
      expect(reused.isWrapped, isFalse);
      expect(reused.hasCombiningCharacters, isFalse);
      expect(reused.getUnderlineColor(0), 0);
      for (var i = 1; i < reused.length; i++) {
        expect(reused.getContent(i), 0, reason: 'cell $i');
        expect(reused.getForeground(i), 0, reason: 'cell $i');
        expect(reused.getBackground(i), 0, reason: 'cell $i');
        expect(reused.getAttributes(i), 0, reason: 'cell $i');
        expect(reused.getUnderlineColor(i), 0, reason: 'cell $i');
      }
      expect(reused.data.skip(4), everyElement(0));

      // The wrapped half is reused next, also as a plain unwrapped line.
      terminal.write('\r\ns');
      expect(last(terminal), same(wrapped));
      expect(wrapped.isWrapped, isFalse);
      expect(wrapped.toString(), 's');
    });

    test('a line still holding an anchor is left alone', () {
      final terminal = filled();
      final oldest = terminal.buffer.lines[0];
      final text = oldest.toString();
      final anchor = terminal.buffer.createAnchor(0, 0);

      terminal.write('\r\nnext');

      expect(anchor.attached, isFalse);
      expect(anchor.line, same(oldest));
      expect(oldest.toString(), text);
      expect(last(terminal), isNot(same(oldest)));
      expect(last(terminal).toString(), 'next');
    });

    test('a line sized for another width is not reused', () {
      final terminal = filled(cols: 300, reflow: false);
      terminal.resize(4, 3);
      final oldest = terminal.buffer.lines[0];

      terminal.write('\r\nnext');

      expect(last(terminal), isNot(same(oldest)));
      expect(last(terminal).length, 4);
      expect(last(terminal).toString(), 'next');
    });
  });

  group('moving lines down or up keeps them attached', () {
    // 12 行的屏，第 n 行写着 rn；滚动区（若设）是第 5..10 行。
    Terminal labelled({bool altBuffer = true}) {
      final terminal = Terminal(maxLines: 1000)..resize(20, 12);
      if (altBuffer) terminal.write('\x1b[?1049h');
      for (var row = 1; row <= 12; row++) {
        terminal.write('\x1b[$row;1Hr$row');
      }
      return terminal;
    }

    List<String> screen(Terminal terminal) {
      final lines = terminal.buffer.lines;
      final top = lines.length - terminal.viewHeight;
      return [for (var y = top; y < lines.length; y++) lines[y].toString()];
    }

    int rowY(Terminal terminal, int row) =>
        terminal.buffer.lines.length - terminal.viewHeight + row - 1;

    // 每个槽里的行都挂着、序号就是槽号、没有哪一行同时占着两个槽。
    void expectLinesIntact(Terminal terminal) {
      final lines = terminal.buffer.lines;
      final seen = Set<BufferLine>.identity();
      for (var y = 0; y < lines.length; y++) {
        final line = lines[y];
        expect(line.attached, isTrue, reason: 'line $y is detached');
        expect(line.index, y, reason: 'line $y thinks it is elsewhere');
        expect(seen.add(line), isTrue, reason: 'line $y sits in two slots');
      }
    }

    const untouchedTop = ['r1', 'r2', 'r3', 'r4'];
    const untouchedBottom = ['r11', 'r12'];

    test(
        'reverse index at the top margin, then a line feed at the bottom '
        'margin (htop)', () {
      final terminal = labelled();

      terminal.write('\x1b[5;10r\x1b[5;1H\x1bM');
      expect(screen(terminal), [
        ...untouchedTop,
        '', 'r5', 'r6', 'r7', 'r8', 'r9', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);

      // 修之前：debug 下这里断言 attached 失败，release 下 `_owner!` 空指针。
      terminal.write('\x1b[10;1H\n');
      expect(screen(terminal), [
        ...untouchedTop,
        'r5', 'r6', 'r7', 'r8', 'r9', '', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);
    });

    test('the same on the main buffer', () {
      final terminal = labelled(altBuffer: false);

      terminal.write('\x1b[5;10r\x1b[5;1H\x1bM\x1b[10;1H\n');

      expect(screen(terminal), [
        ...untouchedTop,
        'r5', 'r6', 'r7', 'r8', 'r9', '', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);
    });

    test('scroll down (SD) by two, then scroll up (SU) by two', () {
      final terminal = labelled();

      terminal.write('\x1b[5;10r\x1b[2T');
      expect(screen(terminal), [
        ...untouchedTop,
        '', '', 'r5', 'r6', 'r7', 'r8', //
        ...untouchedBottom,
      ]);

      terminal.write('\x1b[2S');
      expect(screen(terminal), [
        ...untouchedTop,
        'r5', 'r6', 'r7', 'r8', '', '', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);
    });

    test('scrolling down by more lines than the region holds blanks it', () {
      final terminal = labelled();

      terminal.write('\x1b[5;10r\x1b[9T\x1b[10;1H\n');

      expect(screen(terminal), [
        ...untouchedTop,
        '', '', '', '', '', '', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);
    });

    test('delete lines (DL), then a line feed at the bottom margin', () {
      final terminal = labelled();

      terminal.write('\x1b[5;10r\x1b[6;1H\x1b[2M');
      expect(screen(terminal), [
        ...untouchedTop,
        'r5', 'r8', 'r9', 'r10', '', '', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);

      terminal.write('\x1b[10;1H\n');
      expect(screen(terminal), [
        ...untouchedTop,
        'r8', 'r9', 'r10', '', '', '', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);
    });

    test(
        'no margins: reverse index at the top, then a line feed at the '
        'bottom (less: k then j)', () {
      final terminal = labelled();

      terminal.write('\x1b[1;1H\x1bM\x1b[12;1H\n');

      expect(screen(terminal), [
        for (var row = 1; row <= 11; row++) 'r$row',
        '',
      ]);
      expectLinesIntact(terminal);
    });

    test('insert lines (IL), then a line feed at the bottom margin', () {
      final terminal = labelled();

      terminal.write('\x1b[5;10r\x1b[5;1H\x1b[2L\x1b[10;1H\n');

      expect(screen(terminal), [
        ...untouchedTop,
        '', 'r5', 'r6', 'r7', 'r8', '', //
        ...untouchedBottom,
      ]);
      expectLinesIntact(terminal);
    });

    test('scrolling by zero lines leaves the region alone', () {
      final terminal = labelled();
      terminal.write('\x1b[5;10r');
      final before = screen(terminal);

      terminal.scrollDown(0);
      terminal.scrollUp(0);

      expect(screen(terminal), before);
      expectLinesIntact(terminal);
    });

    test('anchors move with the lines a scroll down moves', () {
      final terminal = labelled();
      final inRegion = terminal.buffer.createAnchor(0, rowY(terminal, 7));
      final scrolledOut = terminal.buffer.createAnchor(0, rowY(terminal, 10));
      final below = terminal.buffer.createAnchor(0, rowY(terminal, 11));

      terminal.write('\x1b[5;10r\x1b[5;1H\x1bM');

      expect(inRegion.attached, isTrue);
      expect(inRegion.y, rowY(terminal, 8));
      expect(terminal.buffer.lines[inRegion.y].toString(), 'r7');
      expect(scrolledOut.attached, isFalse);
      expect(below.y, rowY(terminal, 11));

      terminal.write('\x1b[10;1H\n');

      expect(inRegion.attached, isTrue);
      expect(inRegion.y, rowY(terminal, 7));
      expect(terminal.buffer.lines[inRegion.y].toString(), 'r7');
    });

    test('anchors move with the lines delete lines pulls up', () {
      final terminal = labelled();
      final pulledUp = terminal.buffer.createAnchor(0, rowY(terminal, 9));
      final deleted = terminal.buffer.createAnchor(0, rowY(terminal, 6));

      terminal.write('\x1b[5;10r\x1b[6;1H\x1b[2M');

      expect(pulledUp.attached, isTrue);
      expect(pulledUp.y, rowY(terminal, 7));
      expect(terminal.buffer.lines[pulledUp.y].toString(), 'r9');
      expect(deleted.attached, isFalse);
    });
  });
}
