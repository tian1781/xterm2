import 'dart:async';

import 'package:flutter/foundation.dart';

/// Holds back what the terminal sends for the keys it handles itself until
/// the input method has answered the keys handed to it before them, so that
/// the program receives them in the order they were pressed.
///
/// Linux's engine sends each key to the framework as it comes and gives a
/// key the framework left unhandled to the input method only when that
/// answer gets back, while the next keys are already on their way: an Enter
/// pressed right after a letter is sent by the terminal before the letter
/// comes back from the input method as text. The engines of the other
/// platforms hand over one key at a time and wait for the input method, so
/// only Linux needs this.
///
/// Only the order of what is sent changes, never what a key sends or who
/// handles it.
//
// CloverTerm fork: keys in order behind the input method on Linux
// (deps-upgrade#09).
class KeyOrderGate {
  KeyOrderGate({this.timeout = defaultTimeout});

  /// How long the gate waits for the input method to answer before it
  /// stops waiting and sends everything it holds.
  ///
  /// The answer to a key takes two hops between the framework's thread and
  /// the platform's, plus a round trip to an input method running as its own
  /// process (IBus, Fcitx): a few milliseconds. Linux's engine runs the UI
  /// thread on the platform thread by default (`fl_engine.cc`; CloverTerm's
  /// runner keeps that), so any stall on the Dart side between a key and its
  /// answer, such as parsing a flood of output or a long frame, delays the
  /// answer as much. A stall longer than this sends what waits early, as
  /// without the gate, only far more rarely. An input method that swallows a
  /// key never answers it, and what waits behind it is sent this late; 50 ms
  /// is not felt on an Enter.
  ///
  /// The wait runs from the earliest key not answered yet. Handing over
  /// another key does not restart it, or keys handed over faster than this,
  /// behind a key that was swallowed, would hold everything back until they
  /// stop.
  static const defaultTimeout = Duration(milliseconds: 50);

  final Duration timeout;

  /// In order: null for a key handed to the input method and not answered
  /// yet, else what the terminal sends for a key it handled itself. Between
  /// calls, empty or starting with a key not answered yet.
  final _queue = <VoidCallback?>[];

  var _unanswered = 0;

  var _sending = false;

  Timer? _timer;

  /// Whether a key handed to the input method has not been answered yet.
  bool get isWaiting => _unanswered > 0;

  /// A key was left to the input method, which will answer it with a change
  /// to its text.
  void handOver() {
    _queue.add(null);
    _unanswered++;
    _timer ??= Timer(timeout, releaseAll);
  }

  /// Runs [send], which sends what a key the terminal handled itself sends:
  /// at once, or else once the keys handed to the input method before it
  /// have been answered.
  void send(VoidCallback send) {
    _queue.add(send);
    _sendUpToNextKey();
  }

  /// The input method changed its text, after that was sent: its answer to
  /// the earliest key still waiting. Sends what waited behind that key.
  void answered() {
    if (_unanswered == 0) {
      return;
    }
    _queue.removeAt(_queue.indexOf(null));
    _unanswered--;
    _timer?.cancel();
    _timer = switch (_unanswered) {
      0 => null,
      _ => Timer(timeout, releaseAll),
    };
    _sendUpToNextKey();
  }

  /// Stops waiting and sends everything held, in order: no answer will come
  /// (the keyboard left the terminal, the input connection closed, the
  /// terminal is going away), or what comes no longer answers keys (the
  /// input method started composing, and takes the keys itself).
  void releaseAll() {
    _timer?.cancel();
    _timer = null;
    _unanswered = 0;
    _queue.removeWhere((send) => send == null);
    _sendUpToNextKey();
  }

  void dispose() => releaseAll();

  void _sendUpToNextKey() {
    if (_sending) {
      return;
    }
    _sending = true;
    try {
      while (_queue.isNotEmpty && _queue.first != null) {
        _queue.removeAt(0)!();
      }
    } finally {
      _sending = false;
    }
  }
}
