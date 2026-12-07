import 'dart:collection';

import 'package:xterm2_core/src/utils/unicode_v11.dart';

class ByteConsumer {
  final _queue = ListQueue<_StringBlock>();

  final _consumed = ListQueue<_StringBlock>();

  var _currentOffset = 0;

  var _remainingCodeUnits = 0;

  var _totalConsumed = 0;

  var _rollbackAvailable = 0;

  void add(String data) {
    if (data.isEmpty) return;
    _queue.addLast(_StringBlock(data));
    _remainingCodeUnits += data.length;
  }

  int peek() {
    final result = consume();
    rollback();
    return result;
  }

  int consume() {
    _advancePastConsumedBlocks();
    final data = _queue.first.data;
    final first = data.codeUnitAt(_currentOffset);
    final codePoint = _decodeCodePoint(data, _currentOffset, first);
    final codeUnitLength = _codePointCodeUnitLength(
      data,
      _currentOffset,
      first,
    );
    _currentOffset += codeUnitLength;
    _remainingCodeUnits -= codeUnitLength;
    _totalConsumed++;
    _rollbackAvailable++;
    return codePoint;
  }

  /// Rolls back the last [n] calls to [consume].
  void rollback([int n = 1]) {
    if (n < 0 || n > _rollbackAvailable) {
      throw RangeError.range(n, 0, _rollbackAvailable, 'n');
    }

    var remaining = n;
    while (remaining > 0) {
      if (_currentOffset == 0) {
        final block = _consumed.removeLast();
        _queue.addFirst(block);
        _currentOffset = block.data.length;
      }

      final previousOffset = _previousRuneOffset(
        _queue.first.data,
        _currentOffset,
      );
      _remainingCodeUnits += _currentOffset - previousOffset;
      _currentOffset = previousOffset;
      remaining--;
    }
    _totalConsumed -= n;
    _rollbackAvailable -= n;
  }

  /// Rolls back to the state when this consumer had [length] runes.
  void rollbackTo(int length) {
    rollback(length - this.length);
  }

  int get length {
    var count = 0;
    var isFirst = true;
    for (final block in _queue) {
      final start = switch (isFirst) {
        true => _currentOffset,
        false => 0,
      };
      count += _countRunes(block.data, start);
      isFirst = false;
    }
    return count;
  }

  int get totalConsumed => _totalConsumed;

  bool get isEmpty => _remainingCodeUnits == 0;

  bool get isNotEmpty => _remainingCodeUnits != 0;

  String get currentBlock {
    _advancePastConsumedBlocks();
    return _queue.first.data;
  }

  int get currentCodeUnitOffset {
    _advancePastConsumedBlocks();
    return _currentOffset;
  }

  int get printableAsciiRunLength {
    _advancePastConsumedBlocks();
    final data = _queue.first.data;
    var offset = _currentOffset;
    while (offset < data.length) {
      final codeUnit = data.codeUnitAt(offset);
      if (codeUnit < 0x20 || codeUnit > 0x7e) break;
      offset++;
    }
    return offset - _currentOffset;
  }

  /// Whether the run [printableRunLength] last measured starts outside ASCII.
  bool get runStartsOutsideAscii => _runStartsOutsideAscii;

  var _runStartsOutsideAscii = false;

  /// The length of the printable run at the current offset, so that
  /// [consumeAsciiCodeUnits] can take it: printable ASCII, as
  /// [printableAsciiRunLength] counts it, or, with [narrow] and a run that
  /// starts outside ASCII, every character one cell wide, ASCII or not, each a
  /// whole UTF-16 code unit.
  int printableRunLength({required bool narrow}) {
    _advancePastConsumedBlocks();
    return printableRunLengthAt(
      _queue.first.data,
      _currentOffset,
      narrow: narrow,
    );
  }

  /// [printableRunLength] for [data] from [begin], as read with
  /// [currentBlock] and [offsetInCurrentBlock]: the same scan, without first
  /// stepping past finished blocks.
  int printableRunLengthAt(String data, int begin, {required bool narrow}) {
    var offset = begin;
    while (offset < data.length) {
      final codeUnit = data.codeUnitAt(offset);
      if (codeUnit < 0x20 || codeUnit > 0x7e) break;
      offset++;
    }
    _runStartsOutsideAscii = false;
    if (offset > begin ||
        !narrow ||
        offset == data.length ||
        data.codeUnitAt(offset) < 0xa0) {
      return offset - begin;
    }
    final length = narrowRunLengthAt(data, begin);
    _runStartsOutsideAscii = length > 0;
    return length;
  }

  /// The length of the run in [data] from [begin], which starts at or above
  /// U+00A0, of characters one cell wide, ASCII or not, each a whole UTF-16
  /// code unit: the part of [printableRunLength] past its ASCII scan, for a
  /// caller that scans the ASCII itself.
  static int narrowRunLengthAt(String data, int begin) {
    var offset = begin;
    while (offset < data.length) {
      final codeUnit = data.codeUnitAt(offset);
      if (codeUnit >= 0x20 && codeUnit <= 0x7e) {
        offset++;
        continue;
      }
      if (codeUnit < 0xa0 ||
          codeUnit >= 0xd800 && codeUnit <= 0xdfff ||
          unicodeV11.wcwidth(codeUnit) != 1) {
        break;
      }
      offset++;
    }
    return offset - begin;
  }

  /// The length of the run in [data] from [begin] of characters two cells
  /// wide, each a whole UTF-16 code unit and none of them Hangul, whose jamo
  /// compose into syllables: a line of Chinese or Japanese, for
  /// `Buffer.writeWide`.
  static int wideRunLengthAt(String data, int begin) {
    var offset = begin;
    while (offset < data.length) {
      final codeUnit = data.codeUnitAt(offset);
      // Nothing below U+1100 is wide; U+1100-U+11FF, U+A960-U+A97F and
      // U+AC00-U+D7FF are Hangul, then come the surrogates.
      if (codeUnit <= 0x11ff ||
          codeUnit >= 0xa960 && codeUnit <= 0xa97f ||
          codeUnit >= 0xac00 && codeUnit <= 0xdfff ||
          unicodeV11.wcwidth(codeUnit) != 2) {
        break;
      }
      offset++;
    }
    return offset - begin;
  }

  /// [currentCodeUnitOffset] without first stepping past finished blocks. Only
  /// valid right after [currentBlock], before anything else is consumed.
  int get offsetInCurrentBlock => _currentOffset;

  /// [consumeAsciiCodeUnits] for [count] code units the caller has already
  /// read from [currentBlock] at [offsetInCurrentBlock]: no bounds check, no
  /// stepping past blocks. The parser's hot path for text and CR / LF.
  void skipCodeUnitsInCurrentBlock(int count) {
    _currentOffset += count;
    _remainingCodeUnits -= count;
    _totalConsumed += count;
    _rollbackAvailable += count;
  }

  void consumeAsciiCodeUnits(int count) {
    _advancePastConsumedBlocks();
    final available = _queue.first.data.length - _currentOffset;
    if (count < 0 || count > available) {
      throw RangeError.range(count, 0, available, 'count');
    }
    _currentOffset += count;
    _remainingCodeUnits -= count;
    _totalConsumed += count;
    _rollbackAvailable += count;
  }

  /// Unreferences blocks consumed before the current parsing transaction.
  void unrefConsumedBlocks() {
    _consumed.clear();
    while (_queue.isNotEmpty && _currentOffset >= _queue.first.data.length) {
      _currentOffset -= _queue.removeFirst().data.length;
    }
    if (_queue.isNotEmpty && _currentOffset > 0) {
      final remainingData = _queue.removeFirst().data.substring(_currentOffset);
      _queue.addFirst(_StringBlock(remainingData));
      _currentOffset = 0;
    }
    _rollbackAvailable = 0;
  }

  /// Resets the consumer to its initial state.
  void reset() {
    _queue.clear();
    _consumed.clear();
    _currentOffset = 0;
    _totalConsumed = 0;
    _rollbackAvailable = 0;
    _remainingCodeUnits = 0;
  }

  void _advancePastConsumedBlocks() {
    while (_currentOffset >= _queue.first.data.length) {
      final block = _queue.removeFirst();
      _consumed.addLast(block);
      _currentOffset -= block.data.length;
    }
  }
}

class _StringBlock {
  const _StringBlock(this.data);

  final String data;
}

int _countRunes(String data, int start) {
  var count = 0;
  var offset = start;
  while (offset < data.length) {
    final first = data.codeUnitAt(offset);
    offset += _codePointCodeUnitLength(data, offset, first);
    count++;
  }
  return count;
}

int _decodeCodePoint(String data, int offset, int first) {
  if (!_isHighSurrogate(first) || offset + 1 >= data.length) {
    return first;
  }

  final second = data.codeUnitAt(offset + 1);
  if (!_isLowSurrogate(second)) return first;
  return 0x10000 + ((first - 0xd800) << 10) + (second - 0xdc00);
}

int _codePointCodeUnitLength(String data, int offset, int first) {
  if (!_isHighSurrogate(first) || offset + 1 >= data.length) return 1;
  return switch (_isLowSurrogate(data.codeUnitAt(offset + 1))) {
    true => 2,
    false => 1,
  };
}

int _previousRuneOffset(String data, int offset) {
  final previous = offset - 1;
  if (previous <= 0 || !_isLowSurrogate(data.codeUnitAt(previous))) {
    return previous;
  }
  return switch (_isHighSurrogate(data.codeUnitAt(previous - 1))) {
    true => previous - 1,
    false => previous,
  };
}

bool _isHighSurrogate(int codeUnit) {
  return codeUnit >= 0xd800 && codeUnit <= 0xdbff;
}

bool _isLowSurrogate(int codeUnit) {
  return codeUnit >= 0xdc00 && codeUnit <= 0xdfff;
}
