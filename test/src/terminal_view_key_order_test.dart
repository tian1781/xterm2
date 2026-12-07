// CloverTerm fork: keys in order behind the input method on Linux
// (deps-upgrade#09).
//
// Linux's engine hands a key to the input method only once the framework has
// answered that it left it, while the next keys are already on their way. So
// these tests send what that engine can send: a letter's key, then Enter's
// key, and only then the letter, as text from the input method.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm2/xterm.dart';

void main() {
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);

  /// Engines that hand the input method one key at a time and wait for it.
  final inOrder = TargetPlatformVariant({
    TargetPlatform.macOS,
    TargetPlatform.windows,
  });

  Widget app(Terminal terminal, {FocusNode? focusNode, FocusNode? other}) {
    return MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            Expanded(
              child: TerminalView(
                terminal,
                autofocus: true,
                focusNode: focusNode,
              ),
            ),
            if (other != null)
              Focus(focusNode: other, child: const SizedBox(height: 10)),
          ],
        ),
      ),
    );
  }

  Future<List<String>> pumpTerminal(
    WidgetTester tester, {
    String setup = '',
    FocusNode? other,
  }) async {
    final output = <String>[];
    final terminal = Terminal(onOutput: output.add)..write(setup);
    await tester.pumpWidget(app(terminal, other: other));
    await tester.tap(find.byType(TerminalView));
    await tester.pump(const Duration(seconds: 1));
    return output;
  }

  /// What the input method sends back: [oldText] with [start]..[end]
  /// replaced by [text], which is still being composed if [composing].
  Future<void> imeEdit(
    WidgetTester tester, {
    required String oldText,
    required int start,
    required int end,
    required String text,
    bool composing = false,
  }) async {
    final caret = start + text.length;
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall('TextInputClient.updateEditingStateWithDeltas', [
          -1,
          {
            'deltas': [
              {
                'oldText': oldText,
                'deltaText': text,
                'deltaStart': start,
                'deltaEnd': end,
                'selectionBase': caret,
                'selectionExtent': caret,
                'selectionAffinity': 'TextAffinity.downstream',
                'selectionIsDirectional': false,
                'composingBase': composing ? start : -1,
                'composingExtent': composing ? caret : -1,
              },
            ],
          },
        ]),
      ),
      (_) {},
    );
    await tester.pump();
  }

  /// The input method types [text] after [before], the text it has.
  Future<void> imeTypes(
    WidgetTester tester,
    String text, {
    String before = '',
    bool composing = false,
  }) {
    return imeEdit(
      tester,
      oldText: before,
      start: before.length,
      end: before.length,
      text: text,
      composing: composing,
    );
  }

  /// A key that types [character]: the terminal leaves it to the input
  /// method.
  Future<void> typeKey(
    WidgetTester tester,
    LogicalKeyboardKey key,
    String character,
  ) async {
    expect(
      await tester.sendKeyEvent(key, character: character),
      isFalse,
      reason: '$character is left to the input method',
    );
  }

  /// Whether the terminal told the platform to clear its text since the
  /// log was last cleared.
  bool clearedText(WidgetTester tester) {
    return tester.testTextInput.log.any(
      (call) =>
          call.method == 'TextInput.setEditingState' &&
          (call.arguments as Map)['text'] == '',
    );
  }

  Future<bool> pressKey(WidgetTester tester, LogicalKeyboardKey key) {
    return tester.sendKeyEvent(key);
  }

  Future<void> pressWithControl(
    WidgetTester tester,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  Future<void> pressWithShift(
    WidgetTester tester,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }

  group('a key the terminal handles waits for the letter before it', () {
    final keys = <String, (Future<void> Function(WidgetTester), String)>{
      'Enter': ((t) => pressKey(t, LogicalKeyboardKey.enter), '\r'),
      'Tab': ((t) => pressKey(t, LogicalKeyboardKey.tab), '\t'),
      'Backspace': ((t) => pressKey(t, LogicalKeyboardKey.backspace), '\x7f'),
      'Ctrl+C': ((t) => pressWithControl(t, LogicalKeyboardKey.keyC), '\x03'),
      'Up': ((t) => pressKey(t, LogicalKeyboardKey.arrowUp), '\x1b[A'),
    };

    for (final MapEntry(key: name, value: (press, sends)) in keys.entries) {
      testWidgets(name, (tester) async {
        final output = await pumpTerminal(tester);

        await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
        await press(tester);
        expect(output, isEmpty);

        await imeTypes(tester, 'a');

        expect(output, ['a', sends]);
      }, variant: linux);
    }
  });

  testWidgets('several letters, then Enter', (tester) async {
    final output = await pumpTerminal(tester);

    await typeKey(tester, LogicalKeyboardKey.keyL, 'l');
    await typeKey(tester, LogicalKeyboardKey.keyS, 's');
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(output, isEmpty);

    await imeTypes(tester, 'l');
    expect(output, ['l']);

    await imeTypes(tester, 's', before: 'l');
    expect(output, ['l', 's', '\r']);
  }, variant: linux);

  testWidgets('a letter, Enter, a letter, Enter', (tester) async {
    final output = await pumpTerminal(tester);

    await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
    await pressKey(tester, LogicalKeyboardKey.enter);
    await typeKey(tester, LogicalKeyboardKey.keyB, 'b');
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(output, isEmpty);

    // The first Enter goes with its letter, not behind the second one.
    await imeTypes(tester, 'a');
    expect(output, ['a', '\r']);

    await imeTypes(tester, 'b', before: 'a');
    expect(output, ['a', '\r', 'b', '\r']);
  }, variant: linux);

  testWidgets(
    'the text the input method had is kept while it still owes a letter',
    (tester) async {
      final output = await pumpTerminal(tester);
      await typeKey(tester, LogicalKeyboardKey.keyL, 'l');
      await imeTypes(tester, 'l');
      tester.testTextInput.log.clear();

      await typeKey(tester, LogicalKeyboardKey.keyS, 's');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(clearedText(tester), isFalse);

      // Typed into the text it had: had it been cleared, the `l` would go
      // again.
      await imeTypes(tester, 's', before: 'l');
      expect(output, ['l', 's', '\r']);
      expect(clearedText(tester), isFalse);

      // Nothing owed, a key the terminal handles clears it as always.
      await pressKey(tester, LogicalKeyboardKey.arrowLeft);
      expect(output, ['l', 's', '\r', '\x1b[D']);
      expect(clearedText(tester), isTrue);
    },
    variant: linux,
  );

  testWidgets('a held key repeats in order', (tester) async {
    final output = await pumpTerminal(tester);

    await typeKey(tester, LogicalKeyboardKey.keyB, 'b');
    // An ASCII letter held down: the press is the input method's, its
    // repeats the terminal's.
    expect(
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA, character: 'a'),
      isFalse,
    );
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyA, character: 'a');
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.backspace);
    expect(output, isEmpty);

    await imeTypes(tester, 'b');
    expect(output, ['b']);

    await imeTypes(tester, 'a', before: 'b');
    expect(output, ['b', 'a', 'a', 'a', '\x7f', '\x7f']);
  }, variant: linux);

  group('what a key sends is the same when it waits', () {
    final cases = <String, (String, Future<void> Function(WidgetTester))>{
      'cursor keys in application mode': (
        '\x1b[?1h',
        (t) => pressKey(t, LogicalKeyboardKey.arrowUp),
      ),
      'Shift+Enter, nothing negotiated': (
        '',
        (t) => pressWithShift(t, LogicalKeyboardKey.enter),
      ),
      'Shift+Enter with modifyOtherKeys': (
        '\x1b[>4;2m',
        (t) => pressWithShift(t, LogicalKeyboardKey.enter),
      ),
      'Ctrl+Enter with modifyOtherKeys': (
        '\x1b[>4;2m',
        (t) => pressWithControl(t, LogicalKeyboardKey.enter),
      ),
      'Ctrl+Enter with the kitty protocol': (
        '\x1b[>1u',
        (t) => pressWithControl(t, LogicalKeyboardKey.enter),
      ),
      'Escape with the kitty protocol': (
        '\x1b[>1u',
        (t) => pressKey(t, LogicalKeyboardKey.escape),
      ),
    };

    for (final MapEntry(key: name, value: (setup, press)) in cases.entries) {
      testWidgets(name, (tester) async {
        final output = await pumpTerminal(tester, setup: setup);
        await press(tester);
        final sends = output.join();
        expect(sends, isNotEmpty);
        output.clear();

        await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
        await press(tester);
        expect(output, isEmpty);
        await imeTypes(tester, 'a');

        expect(output.join(), 'a$sends');
      }, variant: linux);
    }
  });

  group('the input method never answers', () {
    testWidgets('Enter goes after the timeout, once', (tester) async {
      final output = await pumpTerminal(tester);

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 49));
      expect(output, isEmpty);

      await tester.pump(const Duration(milliseconds: 1));
      expect(output, ['\r']);

      await tester.pump(const Duration(seconds: 1));
      expect(output, ['\r']);

      // Nothing owed any more: the next key goes at once.
      await pressKey(tester, LogicalKeyboardKey.tab);
      expect(output, ['\r', '\t']);
    }, variant: linux);

    testWidgets('each answer gives the next key the whole wait', (
      tester,
    ) async {
      final output = await pumpTerminal(tester);

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await typeKey(tester, LogicalKeyboardKey.keyB, 'b');
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 40));
      await imeTypes(tester, 'a');
      expect(output, ['a']);

      await tester.pump(const Duration(milliseconds: 40));
      expect(output, ['a']);
      await tester.pump(const Duration(milliseconds: 10));
      expect(output, ['a', '\r']);
    }, variant: linux);

    testWidgets('another key handed over does not put the wait off', (
      tester,
    ) async {
      final output = await pumpTerminal(tester);

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 40));
      // Keys handed over this fast, behind one swallowed, would otherwise
      // hold the Enter back for as long as they keep coming.
      await typeKey(tester, LogicalKeyboardKey.keyB, 'b');
      await tester.pump(const Duration(milliseconds: 15));

      expect(output, ['\r']);
    }, variant: linux);
  });

  group('what waits goes at once', () {
    testWidgets('when the keyboard leaves the terminal', (tester) async {
      final other = FocusNode();
      addTearDown(other.dispose);
      final output = await pumpTerminal(tester, other: other);

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(output, isEmpty);

      other.requestFocus();
      await tester.pump();
      expect(output, ['\r']);

      await tester.pump(const Duration(seconds: 1));
      expect(output, ['\r']);
    }, variant: linux);

    testWidgets('before the report that the keyboard left', (tester) async {
      final other = FocusNode();
      addTearDown(other.dispose);
      final output = await pumpTerminal(
        tester,
        setup: '\x1b[?1004h',
        other: other,
      );

      output.clear();

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await pressKey(tester, LogicalKeyboardKey.enter);
      other.requestFocus();
      await tester.pump();

      expect(output, ['\r', '\x1b[O']);
    }, variant: linux);

    testWidgets('when the input connection closes', (tester) async {
      final output = await pumpTerminal(tester);

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(output, isEmpty);

      tester.testTextInput.closeConnection();
      await tester.pump();
      expect(output, ['\r']);

      await tester.pump(const Duration(seconds: 1));
      expect(output, ['\r']);
    }, variant: linux);

    testWidgets('to the old terminal, when another takes its place', (
      tester,
    ) async {
      final output = await pumpTerminal(tester);

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(output, isEmpty);

      final next = <String>[];
      await tester.pumpWidget(app(Terminal(onOutput: next.add)));
      expect(output, ['\r']);
      expect(next, isEmpty);

      await tester.pump(const Duration(seconds: 1));
      expect(output, ['\r']);
      expect(next, isEmpty);
    }, variant: linux);

    testWidgets('when the terminal goes away', (tester) async {
      final output = await pumpTerminal(tester);

      await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(output, isEmpty);

      await tester.pumpWidget(const SizedBox());
      expect(output, ['\r']);

      await tester.pump(const Duration(seconds: 1));
      expect(output, ['\r']);
    }, variant: linux);

    testWidgets(
      'a letter handed over meanwhile keeps its place behind the Enter',
      (tester) async {
        final output = await pumpTerminal(tester);

        await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
        await pressKey(tester, LogicalKeyboardKey.enter);
        await typeKey(tester, LogicalKeyboardKey.keyB, 'b');
        expect(output, isEmpty);

        // The Enter does not wait for the `b`, which comes after it.
        await imeTypes(tester, 'a');
        expect(output, ['a', '\r']);

        await imeTypes(tester, 'b', before: 'a');
        expect(output, ['a', '\r', 'b']);
      },
      variant: linux,
    );

    testWidgets('when the input method starts composing', (tester) async {
      final output = await pumpTerminal(tester);

      await typeKey(tester, LogicalKeyboardKey.keyN, 'n');
      await typeKey(tester, LogicalKeyboardKey.keyI, 'i');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(output, isEmpty);

      await imeTypes(tester, 'n', composing: true);
      expect(output, ['\r']);

      // The keys are the input method's while it composes; nothing waits
      // for the rest of what it does.
      await imeEdit(tester,
          oldText: 'n', start: 0, end: 1, text: 'ni', composing: true);
      await imeEdit(tester, oldText: 'ni', start: 0, end: 2, text: '你');
      expect(output, ['\r', '你']);
    }, variant: linux);
  });

  testWidgets('keys pressed while composing stay the input method\'s', (
    tester,
  ) async {
    final output = await pumpTerminal(tester);
    await typeKey(tester, LogicalKeyboardKey.keyN, 'n');
    await imeTypes(tester, 'n', composing: true);

    for (final key in [
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.escape,
    ]) {
      expect(await pressKey(tester, key), isFalse);
    }
    await tester.pump(const Duration(seconds: 1));
    expect(output, isEmpty);

    // Escape took the composition back.
    await imeEdit(tester, oldText: 'n', start: 0, end: 1, text: '');
    expect(output, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(output, isEmpty);
  }, variant: linux);

  testWidgets('only what keys send waits', (tester) async {
    final output = <String>[];
    final terminal = Terminal(onOutput: output.add);
    await tester.pumpWidget(app(terminal));
    await tester.tap(find.byType(TerminalView));
    await tester.pump(const Duration(seconds: 1));

    await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
    await pressKey(tester, LogicalKeyboardKey.enter);

    // A paste, and an answer to the program, are not keys.
    terminal.paste('p');
    terminal.write('\x1b[5n');
    expect(output, ['p', '\x1b[0n']);

    await imeTypes(tester, 'a');
    expect(output, ['p', '\x1b[0n', 'a', '\r']);
  }, variant: linux);

  testWidgets('engines that wait for the input method go without the gate', (
    tester,
  ) async {
    final output = await pumpTerminal(tester);

    // Not something these engines send; here it shows nothing waits.
    await typeKey(tester, LogicalKeyboardKey.keyA, 'a');
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(output, ['\r']);

    await imeTypes(tester, 'a');
    expect(output, ['\r', 'a']);
  }, variant: inOrder);
}
