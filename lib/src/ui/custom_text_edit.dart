import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:xterm2/src/ui/key_order_gate.dart';
import 'package:xterm2/src/ui/text_input_tracker.dart';

class CustomTextEdit extends StatefulWidget {
  CustomTextEdit({
    super.key,
    required this.child,
    required this.onInsert,
    required this.onDelete,
    required this.onComposing,
    required this.onAction,
    required this.onKeyEvent,
    this.onSelector,
    required this.focusNode,
    this.autofocus = false,
    this.readOnly = false,
    // this.initEditingState = TextEditingValue.empty,
    this.viewId,
    this.inputType = TextInputType.text,
    this.inputAction = TextInputAction.newline,
    this.keyboardAppearance = Brightness.light,
    this.deleteDetection = false,
    this.enableSuggestions = false,
    this.keyOrder,
  });

  final Widget child;

  final void Function(String) onInsert;

  final void Function() onDelete;

  final void Function(String?) onComposing;

  final void Function(TextInputAction) onAction;

  final KeyEventResult Function(FocusNode, KeyEvent) onKeyEvent;

  /// A macOS editing command, such as `moveLeft:`: what a key still has to
  /// do after it ended a composition, as the key itself never arrives.
  final void Function(String selector)? onSelector;

  final FocusNode focusNode;

  final bool autofocus;

  final bool readOnly;

  final TextInputType inputType;

  final TextInputAction inputAction;

  final Brightness keyboardAppearance;

  /// Keeps two spaces before the cursor in the platform's text, so that the
  /// keyboard has something to delete when nothing has been typed yet and
  /// Backspace still reaches the terminal. What a soft keyboard types is then
  /// followed as deltas by a [TextInputTracker].
  final bool deleteDetection;

  /// Whether the input method may show suggestions; see
  /// `TerminalView.enableSuggestions`. Read when the input connection opens.
  final bool enableSuggestions;

  /// The view text input goes to; null for the one this widget is drawn
  /// in, which may be another window's than the app's first.
  final int? viewId;

  /// Where what the terminal sends for its own keys waits for the input
  /// method, on Linux: told when the input method answers, and when no
  /// answer will come. The editing text is not cleared while it waits, as
  /// the input method may still type into it.
  //
  // CloverTerm fork: keys in order behind the input method on Linux
  // (deps-upgrade#09).
  final KeyOrderGate? keyOrder;

  @override
  CustomTextEditState createState() => CustomTextEditState();
}

class CustomTextEditState extends State<CustomTextEdit> {
  TextInputConnection? _connection;

  _TerminalTextInputClient? _client;

  /// Whether the platform's changes are followed as deltas by [_tracker]:
  /// for a soft keyboard ([CustomTextEdit.deleteDetection]), whose
  /// suggestions replace the word being typed and whose Backspace comes as a
  /// change of the text. Elsewhere the deltas are put back together into the
  /// value the platform would otherwise send, which goes the usual way.
  //
  // CloverTerm fork: soft keyboard input as deltas (pain-points#22).
  bool get _followsDeltas => widget.deleteDetection;

  /// Follows the platform's editing value on the [_followsDeltas] path and
  /// works out what the terminal has to receive. [_currentEditingState] is
  /// kept equal to its value.
  late var _tracker = TextInputTracker(_initEditingState);

  /// A reset of [_tracker] that waits for the composition in progress to end.
  var _resetPending = false;

  /// What [CustomTextEdit.onComposing] was last told on the [_followsDeltas]
  /// path.
  String? _trackedComposingText;

  @override
  void initState() {
    widget.focusNode.addListener(_onFocusChange);
    super.initState();
  }

  /// The view the open connection was made for.
  int? _connectedViewId;

  int? get _viewId =>
      widget.viewId ??
      View.maybeOf(context)?.viewId ??
      PlatformDispatcher.instance.implicitView?.viewId;

  /// Moved into another view, such as another window, with the keyboard:
  /// text input follows it there.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (hasInputConnection && _connectedViewId != _viewId) {
      _closeInputConnectionIfNeeded();
      _openInputConnection();
    }
  }

  @override
  void didUpdateWidget(CustomTextEdit oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.focusNode != oldWidget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }

    if (!_shouldCreateInputConnection) {
      _closeInputConnectionIfNeeded();
    } else {
      if (oldWidget.readOnly && widget.focusNode.hasFocus) {
        _openInputConnection();
      }
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    _closeInputConnectionIfNeeded();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onKeyEvent: _onKeyEvent,
      child: widget.child,
    );
  }

  bool get hasInputConnection => _connection != null && _connection!.attached;

  void requestKeyboard() {
    if (widget.focusNode.hasFocus) {
      _openInputConnection();
    } else {
      widget.focusNode.requestFocus();
    }
  }

  void closeKeyboard() {
    if (hasInputConnection) {
      _connection?.close();
    }
  }

  /// Sets the platform's editing value. On the [_followsDeltas] path its
  /// text counts as already received by the terminal.
  void setEditingState(TextEditingValue value) {
    if (_followsDeltas) {
      _resetPending = false;
      _tracker.reset(value);
    }
    _currentEditingState = value;
    _connection?.setEditingState(value);
  }

  /// Tells that the terminal received input that did not come from the input
  /// method (a key on the screen, a paste).
  ///
  /// What a soft keyboard has typed so far may no longer be what the
  /// terminal shows, so it must not be offered for replacement: the
  /// platform's text goes back to the initial value, after the composition in
  /// progress (if any) has ended. Only the [_followsDeltas] path keeps such
  /// text; elsewhere this does nothing.
  void resetEditingState() {
    if (_followsDeltas) {
      _resetWhenPossible();
    }
  }

  Rect? _lastCaretRect;

  void setEditableRect(Rect rect, Rect caretRect) {
    _lastCaretRect = caretRect;
    if (!hasInputConnection) {
      return;
    }

    _connection?.setEditableSizeAndTransform(
      rect.size,
      Matrix4.translationValues(0, 0, 0),
    );

    _connection?.setCaretRect(caretRect);

    // CloverTerm fork: the Linux embedder places the input method's candidate
    // window from the composing rect only; it ignores the caret rect. Without
    // it fcitx5 / ibus candidates open away from the cursor, at the edge of
    // the window (CloverTerm deps-upgrade#38). The other platforms place
    // theirs from the caret rect and stay as they were.
    if (defaultTargetPlatform == TargetPlatform.linux) {
      _connection?.setComposingRect(caretRect);
    }
  }

  /// CloverTerm fork: the Linux embedder takes a new cursor location only
  /// while it is composing (`update_im_cursor_position` returns early
  /// otherwise), and the terminal reports its rects when the cursor moves,
  /// which is before a composition starts. So the rects are sent again each
  /// time the input method reports a composition in progress.
  void _resendEditableRectWhileComposing(TextEditingValue value) {
    if (defaultTargetPlatform != TargetPlatform.linux) return;
    final composing = value.composing;
    if (!composing.isValid || composing.isCollapsed) return;
    final caretRect = _lastCaretRect;
    if (caretRect == null || !hasInputConnection) return;
    // Straight to the channel: TextInputConnection.setComposingRect drops a
    // rect equal to the one it sent last, and this one is.
    SystemChannels.textInput.invokeMethod<void>(
      'TextInput.setMarkedTextRect',
      <String, dynamic>{
        'width': caretRect.width,
        'height': caretRect.height,
        'x': caretRect.left,
        'y': caretRect.top,
      },
    );
  }

  void _onFocusChange() {
    if (!widget.focusNode.hasFocus) {
      widget.keyOrder?.releaseAll();
      _discardComposing();
    }
    _openOrCloseInputConnectionIfNeeded();
  }

  KeyEventResult _onKeyEvent(FocusNode focusNode, KeyEvent event) {
    if (!_currentEditingState.composing.isCollapsed) {
      return KeyEventResult.skipRemainingHandlers;
    }

    final result = widget.onKeyEvent(focusNode, event);
    if (result == KeyEventResult.handled) {
      _resetEditingState();
    }
    return result;
  }

  void _openOrCloseInputConnectionIfNeeded() {
    if (widget.focusNode.hasFocus && widget.focusNode.consumeKeyboardToken()) {
      _openInputConnection();
    } else if (!widget.focusNode.hasFocus) {
      _closeInputConnectionIfNeeded();
    }
  }

  bool get _shouldCreateInputConnection => kIsWeb || !widget.readOnly;

  void _openInputConnection() {
    if (!_shouldCreateInputConnection) {
      return;
    }

    if (hasInputConnection) {
      _connection!.show();
    } else {
      final viewId = _viewId;
      if (viewId == null) {
        return;
      }

      _connectedViewId = viewId;
      final config = TextInputConfiguration(
        viewId: viewId,
        inputType: widget.inputType,
        inputAction: widget.inputAction,
        keyboardAppearance: widget.keyboardAppearance,
        autocorrect: false,
        enableSuggestions: widget.enableSuggestions,
        enableIMEPersonalizedLearning: false,
        // Changes come as deltas: in a whole new value a replacement (a
        // suggestion, a committed composition) cannot be told from typing.
        enableDeltaModel: true,
        // A soft keyboard's text is kept while a word is typed, so iOS would
        // see `--` and straight quotes and turn them into a dash and curly
        // quotes.
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
      );

      final client = _TerminalTextInputClient(this);
      _client = client;
      _connection = TextInput.attach(client, config);

      _connection!.show();

      // setEditableRect(Rect.zero, Rect.zero);

      _currentEditingState = _initEditingState;
      _sent = '';
      _tracker = TextInputTracker(_initEditingState);
      _resetPending = false;
      _connection!.setEditingState(_initEditingState);
      if (_followsDeltas) {
        _updateTrackedComposingText();
      }
    }
  }

  void _closeInputConnectionIfNeeded() {
    if (_connection != null && _connection!.attached) {
      _connection!.close();
      _connection = null;
    }
    _releaseClient();
    widget.keyOrder?.releaseAll();
  }

  /// Cuts the client from this state: Flutter's [TextInput] keeps the last
  /// client after its connection closes, and it must not keep the
  /// terminal, its buffer and what's around it alive.
  void _releaseClient() {
    _client?.detach();
    _client = null;
  }

  TextEditingValue get _initEditingState => widget.deleteDetection
      ? const TextEditingValue(
          text: '  ',
          selection: TextSelection.collapsed(offset: 2),
        )
      : const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
        );

  late var _currentEditingState = _initEditingState.copyWith();

  /// The committed text sent to the terminal since the editing text was
  /// last cleared.
  ///
  /// An input method that commits one syllable as it starts the next, as
  /// Korean does, keeps composing: what it committed is sent at once
  /// instead of waiting for the whole word. Tracked by content, so text an
  /// input method rewrote after committing it is sent again.
  String _sent = '';

  /// The editing text is cleared past this length, when nothing is being
  /// composed, so it doesn't grow without end between keys the terminal
  /// handles itself.
  static const _maximumEditingLength = 4096;

  /// Whether the editing text is kept until the input method is idle,
  /// instead of cleared after each commit: on desktop systems, whose input
  /// methods compose from the keys the terminal leaves them.
  ///
  /// Clearing after each commit races such an input method: a Korean one
  /// commits a syllable and starts the next as two updates from one key,
  /// and a clear arriving between them sends the syllable twice and drops
  /// the next one's first letter. Phones' keyboards and [deleteDetection]
  /// rely on the clear, so they keep it.
  bool get _keepsEditingText {
    if (kIsWeb || widget.deleteDetection) {
      return false;
    }

    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux =>
        true,
      _ => false,
    };
  }

  void _updateEditingValue(TextEditingValue value) {
    _resendEditableRectWhileComposing(value);
    if (_followsDeltas) {
      // A platform that does not report deltas.
      _sendTracked(_tracker.applyValue(value));
      _inputMethodAnswered();
      return;
    }

    _currentEditingState = value;

    if (!_keepsEditingText) {
      _updateClearingEachCommit(value);
      _inputMethodAnswered();
      return;
    }

    final text = value.text;
    final composing = value.composing;
    final isComposing = composing.isValid && !composing.isCollapsed;
    final committedEnd = switch (isComposing) {
      true => composing.start,
      false => text.length,
    };
    final initLength = _initEditingState.text.length;
    final committed = switch (committedEnd < initLength) {
      true => '',
      false => text.substring(initLength, committedEnd),
    };

    _sendCommitted(committed);
    widget.onComposing(switch (isComposing) {
      true => composing.textInside(text),
      false => null,
    });
    _inputMethodAnswered();

    if (!isComposing && text.length > _maximumEditingLength) {
      _resetEditingState();
    }
  }

  void _updateClearingEachCommit(TextEditingValue value) {
    if (!value.composing.isCollapsed) {
      widget.onComposing(value.composing.textInside(value.text));
      return;
    }

    widget.onComposing(null);

    if (value.text.length < _initEditingState.text.length) {
      widget.onDelete();
    } else {
      final inserted = value.text.substring(_initEditingState.text.length);
      if (inserted.isNotEmpty) {
        widget.onInsert(inserted);
      }
    }

    if (value.text != _initEditingState.text) {
      _resetEditingState();
    }
  }

  void _updateEditingValueWithDeltas(List<TextEditingDelta> deltas) {
    if (_followsDeltas) {
      _sendTracked(_tracker.applyDeltas(deltas));
      _inputMethodAnswered();
      return;
    }

    // The deltas stand in for the whole value the platform would send
    // without the delta model, and that value goes the way it always did.
    if (deltas.isEmpty) {
      return;
    }
    var value = _currentEditingState;
    for (final delta in deltas) {
      value = delta.apply(value);
    }
    _updateEditingValue(value);
  }

  /// Sends what [_tracker] worked out, then puts the platform's text back
  /// if a word or line was finished.
  void _sendTracked(List<TextInputEdit> edits) {
    _currentEditingState = _tracker.value;
    for (final edit in edits) {
      for (var i = 0; i < edit.backspaces; i++) {
        widget.onDelete();
      }
      if (edit.text.isNotEmpty) {
        widget.onInsert(edit.text);
      }
    }
    _updateTrackedComposingText();
    if (_resetPending || _tracker.wantsReset) {
      _resetWhenPossible();
    }
  }

  void _resetWhenPossible() {
    if (_tracker.isComposing) {
      _resetPending = true;
      return;
    }
    _resetPending = false;
    if (_tracker.value == _tracker.initialValue) {
      return;
    }
    _tracker.reset();
    _currentEditingState = _tracker.value;
    if (hasInputConnection) {
      _connection!.setEditingState(_tracker.value);
    }
  }

  void _updateTrackedComposingText() {
    final text = _tracker.composingText;
    if (text == _trackedComposingText) {
      return;
    }
    _trackedComposingText = text;
    widget.onComposing(text);
  }

  /// Sends what [committed] adds to the text sent already, after a delete
  /// for each character of that text it no longer has.
  void _sendCommitted(String committed) {
    if (committed == _sent) {
      return;
    }

    final sentRunes = _sent.runes.toList();
    final committedRunes = committed.runes.toList();
    var kept = 0;
    while (kept < sentRunes.length &&
        kept < committedRunes.length &&
        sentRunes[kept] == committedRunes[kept]) {
      kept++;
    }

    _sent = committed;
    for (var removed = kept; removed < sentRunes.length; removed++) {
      widget.onDelete();
    }
    if (kept < committedRunes.length) {
      widget.onInsert(String.fromCharCodes(committedRunes.sublist(kept)));
    }
  }

  void _resetEditingState() {
    // Keys handed to the input method are still to be typed into its text.
    // The platform may type them into the text it has before it hears that
    // it was cleared, and that text would be sent again. The next key the
    // terminal handles clears it instead.
    if (widget.keyOrder?.isWaiting ?? false) {
      return;
    }

    if (_followsDeltas) {
      _resetWhenPossible();
      return;
    }

    _sent = '';
    if (_currentEditingState.text == _initEditingState.text) {
      return;
    }

    _currentEditingState = _initEditingState;
    _connection?.setEditingState(_initEditingState);
  }

  /// Drops what the input method was composing, unsent, as the terminal
  /// loses the keyboard.
  void _discardComposing() {
    if (_followsDeltas) {
      _tracker = TextInputTracker(_initEditingState);
      _resetPending = false;
      _sent = '';
      _currentEditingState = _initEditingState;
      if (mounted) {
        _updateTrackedComposingText();
      }
      return;
    }

    final composing = _currentEditingState.composing;
    if (composing.isValid && !composing.isCollapsed) {
      widget.onComposing(null);
    }

    _sent = '';
    _currentEditingState = _initEditingState;
  }

  void _performSelector(String selectorName) {
    // A key pressed while composing is the input method's.
    if (!_currentEditingState.composing.isCollapsed) {
      return;
    }

    widget.onSelector?.call(selectorName);
    _resetEditingState();
  }

  void _performAction(TextInputAction action) {
    widget.onAction(action);
    if (_followsDeltas) {
      if (action == TextInputAction.newline) {
        _tracker.expectNewlineEcho();
      }
      // The line is done.
      _resetWhenPossible();
      return;
    }
    if (_keepsEditingText) {
      _resetEditingState();
    }
  }

  void _connectionClosed() {
    widget.keyOrder?.releaseAll();
    _discardComposing();
    _connection = null;
    _releaseClient();
  }

  /// Tells [CustomTextEdit.keyOrder] that the input method changed its text,
  /// once what that typed has been sent.
  void _inputMethodAnswered() {
    final keyOrder = widget.keyOrder;
    if (keyOrder == null) {
      return;
    }

    if (_currentEditingState.composing.isCollapsed) {
      keyOrder.answered();
    } else {
      // It composes, and takes the keys itself until it is done.
      keyOrder.releaseAll();
    }
  }
}

/// Hands what the platform's text input does to a [CustomTextEditState],
/// until [detach]: after that every call does nothing and it holds
/// nothing of the terminal.
class _TerminalTextInputClient with TextInputClient, DeltaTextInputClient {
  _TerminalTextInputClient(this._state);

  CustomTextEditState? _state;

  void detach() {
    _state = null;
  }

  @override
  TextEditingValue? get currentTextEditingValue =>
      _state?._currentEditingState ?? TextEditingValue.empty;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    _state?._updateEditingValue(value);
  }

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> textEditingDeltas) {
    _state?._updateEditingValueWithDeltas(textEditingDeltas);
  }

  @override
  void performSelector(String selectorName) {
    _state?._performSelector(selectorName);
  }

  @override
  void performAction(TextInputAction action) {
    _state?._performAction(action);
  }

  @override
  void connectionClosed() {
    _state?._connectionClosed();
  }

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void insertTextPlaceholder(Size size) {}

  @override
  void removeTextPlaceholder() {}

  @override
  void showToolbar() {}
}
