import 'package:test/test.dart';
import 'package:xterm2/src/core/input/keytab/keytab.dart';
import 'package:xterm2/xterm.dart';

void main() {
  group('defaultInputHandler', () {
    test('supports numpad enter', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);
      terminal.keyInput(TerminalKey.numpadEnter);
      expect(output, ['\r']);
    });

    // 依次按 Shift / Alt / Shift+Alt / Ctrl / Shift+Ctrl / Alt+Ctrl /
    // Shift+Alt+Ctrl 加回车。
    void pressModifiedEnters(Terminal terminal, TerminalKey key) {
      terminal.keyInput(key, shift: true);
      terminal.keyInput(key, alt: true);
      terminal.keyInput(key, shift: true, alt: true);
      terminal.keyInput(key, ctrl: true);
      terminal.keyInput(key, shift: true, ctrl: true);
      terminal.keyInput(key, alt: true, ctrl: true);
      terminal.keyInput(key, shift: true, alt: true, ctrl: true);
    }

    // 没开 modifyOtherKeys 也没开 kitty 协议时，shell 不认 `\e[27;2;13~`，会把
    // `;2;13~` 当字面文字插进命令行。xterm 默认、系统「终端」都只发回车。
    test('sends modified enter as a plain enter in the default mode', () {
      for (final key in [TerminalKey.enter, TerminalKey.returnKey]) {
        final output = <String>[];
        final terminal = Terminal(onOutput: output.add);

        pressModifiedEnters(terminal, key);

        expect(
            output,
            [
              '\r',
              '\x1b\r',
              '\x1b\r',
              '\r',
              '\r',
              '\x1b\r',
              '\x1b\r',
            ],
            reason: '$key');
      }
    });

    test('sends modified enter as a plain enter in line feed mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[20h');
      terminal.keyInput(TerminalKey.enter);
      terminal.keyInput(TerminalKey.enter, shift: true);
      terminal.keyInput(TerminalKey.enter, ctrl: true);

      expect(output, ['\r\n', '\r\n', '\r\n']);
    });

    test('encodes modified enter keys distinctly under modifyOtherKeys', () {
      // vim 开 2，Emacs 开 1；两种下带修饰键的回车都照 xterm 编成 CSI 27。
      for (final mode in ['\x1b[>4;2m', '\x1b[>4;1m']) {
        final output = <String>[];
        final terminal = Terminal(onOutput: output.add);

        terminal.write(mode);
        pressModifiedEnters(terminal, TerminalKey.enter);

        expect(
            output,
            [
              '\x1b[27;2;13~',
              '\x1b\r',
              '\x1b[27;4;13~',
              '\x1b[27;5;13~',
              '\x1b[27;6;13~',
              '\x1b[27;7;13~',
              '\x1b[27;8;13~',
            ],
            reason: mode);
      }
    });

    test('goes back to a plain enter once modifyOtherKeys is reset', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[>4;2m');
      terminal.keyInput(TerminalKey.enter, shift: true);
      terminal.write('\x1b[>4m');
      terminal.keyInput(TerminalKey.enter, shift: true);

      expect(output, ['\x1b[27;2;13~', '\r']);
    });

    test('encodes modified escape keys distinctly', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.escape, shift: true);
      terminal.keyInput(TerminalKey.escape, alt: true);
      terminal.keyInput(TerminalKey.escape, shift: true, alt: true);
      terminal.keyInput(TerminalKey.escape, ctrl: true);
      terminal.keyInput(TerminalKey.escape, shift: true, ctrl: true);
      terminal.keyInput(TerminalKey.escape, alt: true, ctrl: true);
      terminal.keyInput(
        TerminalKey.escape,
        shift: true,
        alt: true,
        ctrl: true,
      );

      expect(output, [
        '\x1b[27;2;27~',
        '\x1b\x1b',
        '\x1b[27;4;27~',
        '\x1b[27;5;27~',
        '\x1b[27;6;27~',
        '\x1b[27;7;27~',
        '\x1b[27;8;27~',
      ]);
    });

    test('supports DEC application keypad with NumLock compatibility mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b=');
      terminal.keyInput(TerminalKey.numpad1);
      terminal.write('\x1b[?1035l');
      terminal.keyInput(TerminalKey.numpad1);
      terminal.keyInput(TerminalKey.numpadAdd);
      terminal.keyInput(TerminalKey.numpadEnter);
      terminal.keyInput(TerminalKey.numpadEqual);
      terminal.keyInput(TerminalKey.numpadComma);
      terminal.write('\x1b[?1035h');
      terminal.keyInput(TerminalKey.numpad1);

      expect(output, ['\x1bOq', '\x1bOk', '\x1bOM', '\x1bOX', '\x1bOl']);
    });

    test('honors ANSI keyboard action mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[2h');
      expect(terminal.keyInput(TerminalKey.keyA), isFalse);
      terminal.charInput(0x61, ctrl: true);
      terminal.textInput('text');
      terminal.paste('paste');
      terminal.write('\x1b[2l');
      expect(terminal.keyInput(TerminalKey.numpadEnter), isTrue);

      expect(output, ['\r']);
    });

    test('encodes alt backspace as escape delete', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.backspace, alt: true);
      terminal.keyInput(TerminalKey.backspace, alt: true, ctrl: true);

      expect(output, ['\x1b\x7f', '\x1b\b']);
    });

    test('supports xterm alt escape prefix modes', () {
      final output = <String>[];
      final terminal = Terminal(
        onOutput: output.add,
        platform: TerminalTargetPlatform.linux,
      );

      terminal.keyInput(TerminalKey.keyA, alt: true);
      terminal.write('\x1b[?1036l');
      terminal.keyInput(TerminalKey.keyA, alt: true);
      terminal.write('\x1b[?1036h');
      terminal.keyInput(TerminalKey.keyA, alt: true);

      expect(output, ['\x1ba', '\x1ba']);
    });

    test('supports macOS alt sends escape mode', () {
      final output = <String>[];
      final terminal = Terminal(
        onOutput: output.add,
        platform: TerminalTargetPlatform.macos,
      );

      terminal.keyInput(TerminalKey.keyA, alt: true);
      terminal.write('\x1b[?1039h');
      terminal.keyInput(TerminalKey.keyA, alt: true);
      terminal.write('\x1b[?1039l');
      terminal.keyInput(TerminalKey.keyA, alt: true);

      expect(output, ['\x1ba']);
    });

    test('supports shifted, punctuated, and non-ASCII Alt text', () {
      final output = <String>[];
      final terminal = Terminal(
        onOutput: output.add,
        platform: TerminalTargetPlatform.linux,
      );

      terminal.keyInput(
        TerminalKey.keyA,
        alt: true,
        shift: true,
        text: 'A',
      );
      terminal.keyInput(TerminalKey.slash, alt: true, shift: true, text: '?');
      terminal.keyInput(TerminalKey.none, alt: true, text: 'ф');

      expect(output, ['\x1bA', '\x1b?', 'ф']);
    });

    test('supports DEC backarrow key mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.backspace);
      terminal.write('\x1b[?67h');
      terminal.keyInput(TerminalKey.backspace);
      terminal.keyInput(TerminalKey.backspace, alt: true);
      terminal.keyInput(TerminalKey.backspace, ctrl: true);
      terminal.keyInput(TerminalKey.backspace, alt: true, ctrl: true);
      terminal.write('\x1b[?67l');
      terminal.keyInput(TerminalKey.backspace);

      expect(output, [
        '\x7f',
        '\b',
        '\x1b\b',
        '\x7f',
        '\x1b\x7f',
        '\x7f',
      ]);
    });

    test('keeps cursor keys normal in application keypad mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b=');
      terminal.keyInput(TerminalKey.arrowUp);

      expect(output, ['\x1b[A']);
    });

    test('uses application cursor keys in DECCKM mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[?1h');
      terminal.keyInput(TerminalKey.arrowUp);

      expect(output, ['\x1bOA']);
    });

    test('emits xterm-compatible extended function keys', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.f13);
      terminal.keyInput(TerminalKey.f16);
      terminal.keyInput(TerminalKey.f17);
      terminal.keyInput(TerminalKey.f24);

      expect(output, [
        '\x1b[1;2P',
        '\x1b[1;2S',
        '\x1b[15;2~',
        '\x1b[24;2~',
      ]);
    });

    test('encodes modified F1 through F4 as CSI sequences', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.f1, shift: true);
      terminal.keyInput(TerminalKey.f2, alt: true);
      terminal.keyInput(TerminalKey.f3, ctrl: true);
      terminal.keyInput(
        TerminalKey.f4,
        shift: true,
        alt: true,
        ctrl: true,
      );

      expect(output, [
        '\x1b[1;2P',
        '\x1b[1;3Q',
        '\x1b[1;5R',
        '\x1b[1;8S',
      ]);
    });

    test('leaves modified extended function keys to Kitty mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      expect(terminal.keyInput(TerminalKey.f13, shift: true), isFalse);
      terminal.write('\x1b[=1u');
      terminal.keyInput(TerminalKey.f13, shift: true);

      expect(output, ['\x1b[57376;2u']);
    });

    test('keeps legacy control encoding when Kitty mode is disabled', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.keyA, ctrl: true);
      terminal.keyInput(TerminalKey.keyC, ctrl: true, alt: true);

      expect(output, ['\x01', '\x1b\x03']);
    });

    test('supports legacy control punctuation chords', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.space, ctrl: true);
      terminal.keyInput(TerminalKey.bracketLeft, ctrl: true);
      terminal.keyInput(TerminalKey.backslash, ctrl: true);
      terminal.keyInput(TerminalKey.bracketRight, ctrl: true);
      terminal.keyInput(TerminalKey.digit6, ctrl: true, shift: true, text: '^');
      terminal.keyInput(TerminalKey.slash, ctrl: true);
      terminal.keyInput(TerminalKey.minus, ctrl: true, shift: true, text: '_');

      expect(output, ['\x00', '\x1b', '\x1c', '\x1d', '\x1e', '\x1f', '\x1f']);
    });

    test('supports legacy control number row chords', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.digit0, ctrl: true);
      terminal.keyInput(TerminalKey.digit1, ctrl: true);
      terminal.keyInput(TerminalKey.digit2, ctrl: true);
      terminal.keyInput(TerminalKey.digit3, ctrl: true);
      terminal.keyInput(TerminalKey.digit4, ctrl: true);
      terminal.keyInput(TerminalKey.digit5, ctrl: true);
      terminal.keyInput(TerminalKey.digit6, ctrl: true);
      terminal.keyInput(TerminalKey.digit7, ctrl: true);
      terminal.keyInput(TerminalKey.digit8, ctrl: true);
      terminal.keyInput(TerminalKey.digit9, ctrl: true);

      expect(
        output,
        ['0', '1', '\x00', '\x1b', '\x1c', '\x1d', '\x1e', '\x1f', '\x7f', '9'],
      );
    });

    test('supports shifted control punctuation aliases', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(
        TerminalKey.digit2,
        ctrl: true,
        shift: true,
        text: '@',
      );
      terminal.keyInput(
        TerminalKey.slash,
        ctrl: true,
        shift: true,
        text: '?',
      );
      terminal.keyInput(
        TerminalKey.backquote,
        ctrl: true,
        shift: true,
        text: '~',
      );

      expect(output, ['\x00', '\x7f', '\x1e']);
    });

    test('preserves Ctrl+Shift letter chords with fixterms encoding', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.keyInput(TerminalKey.keyA, ctrl: true, shift: true);
      terminal.keyInput(
        TerminalKey.keyM,
        ctrl: true,
        shift: true,
        alt: true,
      );

      expect(output, ['\x1b[97;6u', '\x1b[109;8u']);
    });

    test('disambiguates modified textual keys in Kitty mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=1u');
      terminal.keyInput(TerminalKey.keyA, ctrl: true);
      terminal.keyInput(TerminalKey.escape);

      expect(output, ['\x1b[97;5u', '\x1b[27u']);
    });

    test('reports all textual keys as Kitty escape sequences', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=8u');
      terminal.keyInput(TerminalKey.keyA);
      terminal.keyInput(TerminalKey.digit0, shift: true);

      expect(output, ['\x1b[97u', '\x1b[48;2u']);
    });

    test('encodes escape when Kitty event reporting is enabled', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=2u');
      terminal.keyInput(TerminalKey.escape);

      expect(output, ['\x1b[27u']);
    });

    test('disambiguates shifted control keys in Kitty mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=1u');
      terminal.keyInput(TerminalKey.backspace, shift: true);
      terminal.keyInput(TerminalKey.enter, shift: true);
      terminal.keyInput(TerminalKey.tab, shift: true);

      expect(output, ['\x1b[127;2u', '\x1b[13;2u', '\x1b[9;2u']);
    });

    test('keeps unmodified Kitty control keys legacy', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=1u');
      terminal.keyInput(TerminalKey.enter);
      terminal.keyInput(TerminalKey.backspace);
      terminal.keyInput(TerminalKey.tab);
      terminal.write('\x1b[?67h');
      terminal.keyInput(TerminalKey.backspace);

      expect(output, ['\r', '\x7f', '\t', '\x7f']);
    });

    test('keeps unmodified Kitty control key releases silent', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=3u');
      terminal.keyInput(TerminalKey.enter, type: TerminalKeyEventType.release);
      terminal.keyInput(
        TerminalKey.backspace,
        type: TerminalKeyEventType.release,
      );
      terminal.keyInput(TerminalKey.tab, type: TerminalKeyEventType.release);

      expect(output, isEmpty);
    });

    test('reports unmodified Kitty control key releases in report-all mode',
        () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=11u');
      terminal.keyInput(TerminalKey.enter, type: TerminalKeyEventType.release);
      terminal.keyInput(
        TerminalKey.backspace,
        type: TerminalKeyEventType.release,
      );
      terminal.keyInput(TerminalKey.tab, type: TerminalKeyEventType.release);

      expect(output, ['\x1b[13;1:3u', '\x1b[127;1:3u', '\x1b[9;1:3u']);
    });

    test('reports Kitty alternate key codes', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=12u');
      terminal.keyInput(TerminalKey.keyA, shift: true);

      expect(output, ['\x1b[97:65;2u']);
    });

    test('uses Kitty functional and numpad key codes', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=1u');
      terminal.keyInput(TerminalKey.f13);
      terminal.keyInput(TerminalKey.numpad0, alt: true);
      terminal.keyInput(TerminalKey.numpadComma);

      expect(output, ['\x1b[57376u', '\x1b[57399;3u', '\x1b[57416u']);
    });

    test('reports Kitty super and keyboard lock modifiers', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=1u');
      terminal.keyInput(TerminalKey.keyA, superKey: true, text: 'a');
      terminal.keyInput(
        TerminalKey.f13,
        capsLock: true,
        numLock: true,
      );

      expect(output, ['\x1b[97;9u', '\x1b[57376;193u']);
    });

    test('reports Kitty repeat and release events', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=3u');
      terminal.keyInput(
        TerminalKey.keyA,
        ctrl: true,
        type: TerminalKeyEventType.repeat,
      );
      terminal.keyInput(
        TerminalKey.keyA,
        type: TerminalKeyEventType.release,
      );
      terminal.keyInput(
        TerminalKey.arrowUp,
        type: TerminalKeyEventType.release,
      );

      expect(output, ['\x1b[97;5:2u', '\x1b[97;1:3u', '\x1b[1;1:3A']);
    });

    // 没开报事件类型（0b10）时，抬起不能被当成第二次按下：Claude Code 推的是
    // flag 5，Shift+Enter 换出两行、Ctrl+C 一按就退出都是这么来的。
    test('does not report key releases without Kitty event types', () {
      for (final mode in ['\x1b[=1u', '\x1b[=5u', '\x1b[=9u']) {
        final output = <String>[];
        final handled = <bool>[];
        final terminal = Terminal(onOutput: output.add);
        terminal.write(mode);

        void release(
          TerminalKey key, {
          bool shift = false,
          bool ctrl = false,
          bool alt = false,
        }) {
          handled.add(terminal.keyInput(
            key,
            shift: shift,
            ctrl: ctrl,
            alt: alt,
            type: TerminalKeyEventType.release,
          ));
        }

        release(TerminalKey.enter, shift: true);
        release(TerminalKey.keyC, ctrl: true);
        release(TerminalKey.escape);
        release(TerminalKey.keyA);
        release(TerminalKey.keyB, alt: true);
        release(TerminalKey.backspace, alt: true);
        release(TerminalKey.arrowLeft, shift: true);
        release(TerminalKey.f5);
        release(TerminalKey.f13);
        release(TerminalKey.numpad1);

        expect(output, isEmpty, reason: mode);
        expect(handled, everyElement(isFalse), reason: mode);
      }
    });

    test('sends one sequence per key press without Kitty event types', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);
      terminal.write('\x1b[=5u');

      for (final (key, shift, ctrl) in [
        (TerminalKey.enter, true, false),
        (TerminalKey.keyC, false, true),
        (TerminalKey.escape, false, false),
      ]) {
        terminal.keyInput(key, shift: shift, ctrl: ctrl);
        terminal.keyInput(
          key,
          shift: shift,
          ctrl: ctrl,
          type: TerminalKeyEventType.release,
        );
      }
      // 连发照协议当按下报（不带 :2）。
      terminal.keyInput(
        TerminalKey.keyA,
        ctrl: true,
        type: TerminalKeyEventType.repeat,
      );

      expect(output, ['\x1b[13;2u', '\x1b[99;5u', '\x1b[27u', '\x1b[97;5u']);
    });

    test('reports key releases with Kitty event types', () {
      for (final mode in ['\x1b[=3u', '\x1b[=7u']) {
        final output = <String>[];
        final terminal = Terminal(onOutput: output.add);
        terminal.write(mode);

        terminal.keyInput(TerminalKey.enter, shift: true);
        terminal.keyInput(
          TerminalKey.enter,
          shift: true,
          type: TerminalKeyEventType.release,
        );
        terminal.keyInput(TerminalKey.keyC, ctrl: true);
        terminal.keyInput(
          TerminalKey.keyC,
          ctrl: true,
          type: TerminalKeyEventType.release,
        );
        terminal.keyInput(
          TerminalKey.escape,
          type: TerminalKeyEventType.release,
        );

        expect(
            output,
            [
              '\x1b[13;2u',
              '\x1b[13;2:3u',
              '\x1b[99;5u',
              '\x1b[99;5:3u',
              '\x1b[27;1:3u',
            ],
            reason: mode);
      }
    });

    // 单按修饰键与锁定键只在「所有键都报成转义码」（0b1000）下才报。
    const modifierKeys = [
      TerminalKey.shiftLeft,
      TerminalKey.shiftRight,
      TerminalKey.controlLeft,
      TerminalKey.controlRight,
      TerminalKey.altLeft,
      TerminalKey.altRight,
      TerminalKey.metaLeft,
      TerminalKey.metaRight,
      TerminalKey.capsLock,
      TerminalKey.numLock,
      TerminalKey.scrollLock,
    ];

    test('does not report lone modifier keys without report-all', () {
      for (final mode in ['\x1b[=1u', '\x1b[=3u', '\x1b[=7u', '\x1b[=23u']) {
        final output = <String>[];
        final terminal = Terminal(onOutput: output.add);
        terminal.write(mode);

        for (final key in modifierKeys) {
          final pressed = terminal.keyInput(
            key,
            shift: key == TerminalKey.shiftLeft,
            ctrl: key == TerminalKey.controlLeft,
          );
          final released = terminal.keyInput(
            key,
            type: TerminalKeyEventType.release,
          );
          expect(pressed, isFalse, reason: '$mode $key');
          expect(released, isFalse, reason: '$mode $key');
        }

        expect(output, isEmpty, reason: mode);
      }
    });

    test('reports lone modifier keys in report-all mode', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=8u');
      terminal.keyInput(TerminalKey.shiftLeft, shift: true);
      terminal.keyInput(TerminalKey.capsLock);
      terminal.write('\x1b[=10u');
      terminal.keyInput(TerminalKey.controlLeft, ctrl: true);
      terminal.keyInput(
        TerminalKey.controlLeft,
        type: TerminalKeyEventType.release,
      );

      expect(output, [
        '\x1b[57441;2u',
        '\x1b[57358u',
        '\x1b[57442;5u',
        '\x1b[57442;1:3u',
      ]);
    });

    test('still reports non-modifier special keys without report-all', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=1u');
      terminal.keyInput(TerminalKey.printScreen);
      terminal.keyInput(TerminalKey.mediaPlayPause);

      expect(output, ['\x1b[57361u', '\x1b[57430u']);
    });

    test('does not emit key releases outside Kitty event reporting', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      final handled = terminal.keyInput(
        TerminalKey.arrowUp,
        type: TerminalKeyEventType.release,
      );

      expect(handled, isFalse);
      expect(output, isEmpty);
    });

    test('reports associated text codepoints', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=24u');
      terminal.keyInput(TerminalKey.keyA, text: 'a');
      terminal.keyInput(TerminalKey.none, text: 'é');

      expect(output, ['\x1b[97;;97u', '\x1b[233;;233u']);
    });

    test('omits Kitty associated text for modified keys', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=24u');
      terminal.keyInput(TerminalKey.keyJ, ctrl: true, text: 'j');
      terminal.keyInput(TerminalKey.keyJ, alt: true, text: 'j');
      terminal.keyInput(TerminalKey.keyJ, shift: true, text: 'J');

      expect(output, ['\x1b[106;5u', '\x1b[106;3u', '\x1b[106;2;74u']);
    });

    test('omits Kitty control-character alternates', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[=12u');
      terminal.keyInput(TerminalKey.keyA, text: '\x01');

      expect(output, ['\x1b[97u']);
    });

    test('supports xterm modifyOtherKeys mode 2', () {
      final output = <String>[];
      final terminal = Terminal(onOutput: output.add);

      terminal.write('\x1b[>4;2m');
      terminal.keyInput(TerminalKey.keyH, ctrl: true, shift: true, text: 'H');
      terminal.keyInput(TerminalKey.digit8, alt: true, text: '8');
      terminal.write('\x1b[>4;0m');
      terminal.keyInput(TerminalKey.keyH, ctrl: true);

      expect(output, ['\x1b[27;6;72~', '\x1b[27;3;56~', '\x08']);
    });

    test('encodes every legacy arrow-key modifier combination', () {
      final output = <String>[];
      final terminal = Terminal(
        onOutput: output.add,
        platform: TerminalTargetPlatform.linux,
      );

      terminal.keyInput(TerminalKey.arrowUp, shift: true);
      terminal.keyInput(TerminalKey.arrowDown, alt: true);
      terminal.keyInput(TerminalKey.arrowRight, alt: true);
      terminal.keyInput(TerminalKey.arrowLeft, alt: true, ctrl: true);
      terminal.keyInput(
        TerminalKey.arrowRight,
        shift: true,
        alt: true,
        ctrl: true,
      );

      expect(output, [
        '\x1b[1;2A',
        '\x1b[1;3B',
        '\x1b[1;3C',
        '\x1b[1;7D',
        '\x1b[1;8C',
      ]);
    });

    test('preserves macOS Option word navigation', () {
      final output = <String>[];
      final terminal = Terminal(
        onOutput: output.add,
        platform: TerminalTargetPlatform.macos,
      );

      terminal.keyInput(TerminalKey.arrowRight, alt: true);
      terminal.keyInput(TerminalKey.arrowLeft, alt: true);
      terminal.keyInput(TerminalKey.arrowRight, alt: true, ctrl: true);
      terminal.keyInput(TerminalKey.arrowLeft, shift: true, alt: true);

      expect(output, [
        '\x1bf',
        '\x1bb',
        '\x1b[1;7C',
        '\x1b[1;4D',
      ]);
    });
  });

  group('KeytabInputHandler', () {
    test('can insert modifier code', () {
      final handler = KeytabInputHandler(
        Keytab.parse(r'key Home +AnyMod : "\E[1;*H"'),
      );

      final terminal = Terminal(inputHandler: handler);

      late String output;

      terminal.onOutput = (data) {
        output = data;
      };

      terminal.keyInput(TerminalKey.home, ctrl: true);

      expect(output, '\x1b[1;5H');

      terminal.keyInput(TerminalKey.home, shift: true);

      expect(output, '\x1b[1;2H');
    });

    test('does not emit keytab shortcut action names', () {
      final output = <String>[];
      final terminal = Terminal(
        inputHandler: KeytabInputHandler(
          Keytab.parse('key Home : scrollUpToTop'),
        ),
        onOutput: output.add,
      );

      expect(terminal.keyInput(TerminalKey.home), isFalse);
      expect(output, isEmpty);
    });
  });
}
