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
