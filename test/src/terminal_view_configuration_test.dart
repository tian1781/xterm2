import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm2/xterm.dart';

void main() {
  test('font weight remains configurable and bold adds emphasis', () {
    const style = TerminalStyle(fontWeight: 500);
    expect(style.toTextStyle().fontWeight, FontWeight.w500);
    expect(style.toTextStyle(bold: true).fontWeight, FontWeight.w700);
    expect(style.copyWith(fontWeight: 900).toTextStyle(bold: true).fontWeight,
        FontWeight.w900);
  });

  testWidgets('copy and paste use injected callbacks', (tester) async {
    final terminal = Terminal()..write('copy me');
    final controller = TerminalController()
      ..setSelection(terminal.buffer.createAnchor(0, 0),
          terminal.buffer.createAnchor(4, 0));
    String? copied;
    var pasted = false;
    await tester.pumpWidget(MaterialApp(
      home: TerminalView(
        terminal,
        controller: controller,
        autofocus: true,
        onCopy: (text) async => copied = text,
        onPaste: () async => pasted = true,
      ),
    ));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(copied, 'copy');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(pasted, isTrue);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    terminal.dispose();
  });

  group('TerminalView input configuration', () {
    Future<Map> inputConfiguration(WidgetTester tester, Widget view) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
      await tester.pump();
      final setClient = tester.testTextInput.log.lastWhere(
        (call) => call.method == 'TextInput.setClient',
      );
      return (setClient.arguments as List)[1] as Map;
    }

    testWidgets('turns suggestions off by default', (tester) async {
      final config = await inputConfiguration(
        tester,
        TerminalView(Terminal(), autofocus: true),
      );

      expect(config['enableSuggestions'], isFalse);
      expect(config['autocorrect'], isFalse);
      expect(config['enableIMEPersonalizedLearning'], isFalse);
      expect(
          (config['inputType'] as Map)['name'], 'TextInputType.emailAddress');
      // Changes come as deltas, and with a soft keyboard's text kept while a
      // word is typed iOS must not turn `--` or quotes into typography.
      expect(config['enableDeltaModel'], isTrue);
      expect(config['smartDashesType'], '0');
      expect(config['smartQuotesType'], '0');
    });

    testWidgets('passes enableSuggestions and keyboardType on', (
      tester,
    ) async {
      final config = await inputConfiguration(
        tester,
        TerminalView(
          Terminal(),
          autofocus: true,
          keyboardType: TextInputType.url,
          enableSuggestions: true,
        ),
      );

      expect(config['enableSuggestions'], isTrue);
      expect((config['inputType'] as Map)['name'], 'TextInputType.url');
      // Suggestions do not bring autocorrect or learning back.
      expect(config['autocorrect'], isFalse);
      expect(config['enableIMEPersonalizedLearning'], isFalse);
    });
  });

  testWidgets('explicit blink overrides the application mode', (tester) async {
    final terminal = Terminal();
    await tester.pumpWidget(MaterialApp(
      home: TerminalView(terminal, autofocus: true, cursorBlink: true),
    ));
    await tester.pump();
    final render = tester
        .state<TerminalViewState>(find.byType(TerminalView))
        .renderTerminal;
    expect(terminal.cursorBlinkMode, isFalse);
    await tester.pump(const Duration(milliseconds: 750));
    expect(render.isCursorBlinkVisible, isFalse);
    await tester.pumpWidget(MaterialApp(
      home: TerminalView(terminal, autofocus: true, cursorBlink: false),
    ));
    terminal.write('\x1b[?12h');
    await tester.pump(const Duration(milliseconds: 750));
    expect(render.isCursorBlinkVisible, isTrue);
    await tester.pumpWidget(const SizedBox());
    terminal.dispose();
  });
}
