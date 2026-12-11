// CloverTerm fork (deps-upgrade#38): on Linux the candidate window of the
// input method is placed from the composing rect, so the terminal has to send
// one there, at the cursor. Other platforms keep sending the caret rect only.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm2/xterm.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpFocusedTerminal(WidgetTester tester) async {
    final terminal = Terminal();
    await tester.pumpWidget(
      MaterialApp(home: TerminalView(terminal, autofocus: true)),
    );
    await tester.tap(find.byType(TerminalView));
    await tester.pump();
    terminal.write('hello');
    await tester.pump();
    expect(binding.testTextInput.hasAnyClients, isTrue);
  }

  Map<String, dynamic>? lastRect(String method) {
    final calls = binding.testTextInput.log.where((c) => c.method == method);
    if (calls.isEmpty) return null;
    return Map<String, dynamic>.from(calls.last.arguments as Map);
  }

  testWidgets('Linux: sends the composing rect, equal to the caret rect', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await pumpFocusedTerminal(tester);
      final caret = lastRect('TextInput.setCaretRect');
      final composing = lastRect('TextInput.setMarkedTextRect');
      expect(caret, isNotNull);
      expect(composing, isNotNull);
      expect(composing, caret);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'Linux: sends the rects again when a composition is reported, since the '
    'embedder takes a cursor location only while composing',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await pumpFocusedTerminal(tester);
        final before = lastRect('TextInput.setMarkedTextRect');
        binding.testTextInput.log.clear();

        binding.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'ni',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        );
        await tester.pump();

        expect(lastRect('TextInput.setMarkedTextRect'), before);
        // A value without a composition sends nothing more.
        binding.testTextInput.log.clear();
        binding.testTextInput.updateEditingValue(TextEditingValue.empty);
        await tester.pump();
        expect(lastRect('TextInput.setMarkedTextRect'), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'after output that scrolls the view, the caret rect reported is inside it',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        final terminal = Terminal();
        await tester.pumpWidget(
          MaterialApp(home: TerminalView(terminal, autofocus: true)),
        );
        await tester.tap(find.byType(TerminalView));
        await tester.pump();
        for (var i = 0; i < 200; i++) {
          terminal.write('line $i\r\n');
        }
        await tester.pump();
        await tester.pump();

        final view = tester.getRect(find.byType(TerminalView));
        final caret = lastRect('TextInput.setCaretRect')!;
        final y = (caret['y'] as num).toDouble();
        expect(y, greaterThanOrEqualTo(view.top));
        expect(y, lessThan(view.bottom));
        expect(lastRect('TextInput.setMarkedTextRect'), caret);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('a composition started while scrolled back goes to the cursor', (
    tester,
  ) async {
    final terminal = Terminal();
    final scroll = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: TerminalView(terminal, autofocus: true, scrollController: scroll),
      ),
    );
    await tester.tap(find.byType(TerminalView));
    await tester.pump();
    for (var i = 0; i < 200; i++) {
      terminal.write('line $i\r\n');
    }
    await tester.pump();
    final end = scroll.position.maxScrollExtent;
    expect(scroll.offset, end);
    scroll.jumpTo(end / 2);
    await tester.pump();
    expect(scroll.offset, lessThan(end));

    binding.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ni',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(scroll.offset, scroll.position.maxScrollExtent);
  });

  testWidgets('macOS / Windows: caret rect only, as before', (tester) async {
    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      debugDefaultTargetPlatformOverride = platform;
      try {
        binding.testTextInput.log.clear();
        await pumpFocusedTerminal(tester);
        expect(lastRect('TextInput.setCaretRect'), isNotNull);
        expect(lastRect('TextInput.setMarkedTextRect'), isNull);
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });
}
