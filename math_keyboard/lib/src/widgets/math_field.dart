import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_expressions/math_expressions.dart' hide Stack;
import 'package:math_keyboard/src/foundation/keyboard_button.dart';
import 'package:math_keyboard/src/foundation/math2tex.dart';
import 'package:math_keyboard/src/foundation/math_keyboard_semantics.dart';
import 'package:math_keyboard/src/foundation/node.dart';
import 'package:math_keyboard/src/foundation/decimal_separator.dart';
import 'package:math_keyboard/src/widgets/math_keyboard.dart';
import 'package:math_keyboard/src/widgets/math_keyboard_theme.dart';
import 'package:math_keyboard/src/widgets/view_insets.dart';

/// Widget that is like a [TextField] for math expressions.
///
/// Instead of launching a software keyboard, it will launch a custom keyboard
/// UI in an [OverlayEntry].
class MathField extends StatefulWidget {
  /// Constructs a [MathField] widget.
  const MathField({
    super.key,
    this.autofocus = false,
    this.focusNode,
    this.controller,
    this.keyboardType = MathKeyboardType.expression,
    this.variables = const ['x'],
    this.decoration = const InputDecoration(),
    this.onChanged,
    this.onSubmitted,
    this.opensKeyboard = true,
    this.isShowMultiplyValueAsDot = true,
    this.style,
    this.semantics,
    this.semanticsValue,
    this.decimalSeparator,
  });

  /// The controller for the math field.
  ///
  /// This can be optionally passed in order to control a math field from the
  /// outside (defaults to `null`).
  /// If no controller is supplied, the math field state creates its own
  /// controller.
  ///
  /// If you pass a controller, you need to make sure that you also take care
  /// of disposing it.
  final MathFieldEditingController? controller;

  /// The keyboard type.
  ///
  /// This only controls the layout of the keyboard that will pop up to fill in
  /// the math field.
  final MathKeyboardType keyboardType;

  /// The additional variables a user can use.
  ///
  /// Note that these are ignored for [MathKeyboardType.numberOnly].
  ///
  /// Defaults to including "x".
  final List<String> variables;

  /// The decoration to show around the math field.
  final InputDecoration decoration;

  /// Function that is called when the expression inside of the math field
  /// changes,
  ///
  /// The passed [value] is the TeX representation of the expression. You can
  /// make use of the provided [TeXParser] to convert it into a math expression.
  final void Function(String value)? onChanged;

  /// Whether this math field should focus itself if nothing else is already
  /// focused.
  ///
  /// If `true`, the keyboard will open as soon as this math field obtains
  /// focus. Otherwise, the keyboard is only shown after the user taps the math
  /// field.
  ///
  /// Defaults to `false`. Cannot be `null`.
  final bool autofocus;

  /// Defines the keyboard focus for this widget.
  ///
  /// The [focusNode] is a long-lived object that's typically managed by a
  /// [StatefulWidget] parent. See [FocusNode] for more information.
  ///
  /// To give the keyboard focus to this widget, provide a [focusNode] and then
  /// use the current [FocusScope] to request the focus:
  ///
  /// ```dart
  /// FocusScope.of(context).requestFocus(myFocusNode);
  /// ```
  ///
  /// This happens automatically when the widget is tapped.
  ///
  /// To be notified when the widget gains or loses the focus, add a listener
  /// to the [focusNode]:
  ///
  /// ```dart
  /// focusNode.addListener(() { print(myFocusNode.hasFocus); });
  /// ```
  ///
  /// If null, this widget will create its own [FocusNode].
  final FocusNode? focusNode;

  /// Called when the user indicates that they are done with editing the math
  /// field.
  ///
  /// This happens e.g. when the enter key is pressed.
  ///
  /// Note that the math field is unfocused (the [focusNode] is unfocused)
  /// **before** [onSubmitted] is called.
  ///
  /// Can be `null`.
  final ValueChanged<String>? onSubmitted;

  /// Whether the field should open a keyboard on focus by itself or not.
  ///
  /// Set this to false if you want to provide input via an external source by
  /// using [controller].
  ///
  /// Defaults to `true`.
  final bool opensKeyboard;

  /// If true, the multiply value will be shown as dot else it will be shown as x.
  final bool isShowMultiplyValueAsDot;

  /// The visual styling of the on-screen math keyboard.
  ///
  /// If `null`, the style is resolved from the nearest [MathKeyboardTheme], or
  /// [MathKeyboardStyle.fallback] if there is none.
  final MathKeyboardStyle? style;

  /// The screen-reader strings of the math field and its on-screen keyboard.
  ///
  /// If `null`, the semantics are resolved from the nearest [MathKeyboardTheme],
  /// or [MathKeyboardSemantics.fallback] if there is none.
  final MathKeyboardSemantics? semantics;

  /// The decimal separator to display in this field and on its keyboard.
  ///
  /// If `null`, it is resolved from the nearest [MathKeyboardTheme], or from
  /// the current locale if there is none.
  ///
  /// This only affects what the field displays and announces. The TeX reported
  /// by [onChanged] and [onSubmitted] always uses the canonical `.`, so that
  /// the value can be stored and parsed independently of the locale. Render it
  /// with [DecimalSeparator.applyTo] to show the same number the field shows.
  final DecimalSeparator? decimalSeparator;

  /// The spoken value the screen reader announces for the field's content.
  ///
  /// When provided, this overrides the built-in linearization of the expression
  /// — letting a consumer supply a richer rendering from a dedicated TeX-to-
  /// speech engine. When `null` (the default), the field falls back to its own
  /// [MathFieldEditingController.readableExpression], so the package needs no
  /// extra dependency to remain accessible on its own.
  final String? semanticsValue;
  @override
  _MathFieldState createState() => _MathFieldState();
}

class _MathFieldState extends State<MathField> with TickerProviderStateMixin {
  late final _scrollController = ScrollController();
  late final _keyboardSlideController = AnimationController(
    duration: const Duration(milliseconds: 250),
    vsync: this,
  );
  late final _cursorBlinkController = AnimationController(
    duration: const Duration(seconds: 1),
    vsync: this,
    // We start the controller at 1/2 so that immediately when the controller
    // is forwarded the cursor appears. The cursor is visible when the value
    // is greater than 1/2.
    value: 1 / 2,
  );
  late var _cursorOpacity = 0.0;

  OverlayEntry? _overlayEntry;

  /// The separator in effect, resolved from the widget argument, the nearest
  /// [MathKeyboardTheme], or the locale.
  ///
  /// Cached because the value is needed outside of [build], when opening the
  /// keyboard overlay.
  late DecimalSeparator _decimalSeparator;
  late var _focusNode =
      widget.focusNode ??
      FocusNode(
        debugLabel: 'math_keyboard_$hashCode',
        descendantsAreFocusable: false,
      );

  /// Owns the on-screen keys so focus can move between the field and the
  /// keyboard without the keyboard closing (its visibility tracks whether
  /// *either* this scope or [_focusNode] holds focus).
  final _keyboardFocusScopeNode = FocusScopeNode(
    debugLabel: 'math_keyboard_keys',
  );

  /// Suppresses the focus-driven keyboard reopen once, so escape can close the
  /// keyboard while returning focus to the field.
  var _suppressReopen = false;
  late var _controller = widget.controller ?? MathFieldEditingController();

  List<String> get _variables => [r'\pi', 'e', ...widget.variables];

  /// Whether the keyboard overlay is currently inserted in the tree.
  ///
  /// Stays true throughout the slide-out until the animation is fully dismissed
  /// (when the status listener removes the overlay).
  bool get _keyboardMounted => _overlayEntry != null;

  /// Whether the keyboard is opening or fully open (as opposed to closed or
  /// sliding out).
  bool get _keyboardOpen =>
      _keyboardMounted &&
      (_keyboardSlideController.status == AnimationStatus.forward ||
          _keyboardSlideController.status == AnimationStatus.completed);

  @override
  void initState() {
    super.initState();

    _keyboardSlideController.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) {
        _overlayEntry?.remove();
        _overlayEntry = null;
      } else if (status == AnimationStatus.completed) {
        _showFieldOnScreen();
      }
    });
    _cursorBlinkController.addListener(_handleBlinkUpdate);
    _controller.addListener(_handleControllerUpdate);
    _keyboardFocusScopeNode.addListener(_handleKeyboardFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _decimalSeparator =
        widget.decimalSeparator ??
        MathKeyboardTheme.decimalSeparatorOf(context);
  }

  @override
  void didUpdateWidget(MathField oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.decimalSeparator != widget.decimalSeparator) {
      _decimalSeparator =
          widget.decimalSeparator ??
          MathKeyboardTheme.decimalSeparatorOf(context);
    }

    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller != null) {
        // We should only detach our listener and not dispose an outside
        // controller if provided.
        _controller.removeListener(_handleControllerUpdate);
      } else {
        _controller.dispose();
      }

      _controller = widget.controller ?? MathFieldEditingController();
      _controller.addListener(_handleControllerUpdate);
    }

    if (oldWidget.focusNode != widget.focusNode) {
      if (oldWidget.focusNode == null) {
        assert(widget.focusNode != null);
        // Dispose the focus node created by our state instance.
        _focusNode.dispose();
        // Assign the new outside focus node.
        _focusNode = widget.focusNode!;
      } else if (widget.focusNode == null) {
        assert(oldWidget.focusNode != null);
        // Instantiate new local focus node.
        _focusNode = FocusNode(
          debugLabel: 'math_keyboard_$hashCode',
          descendantsAreFocusable: false,
        );
      } else {
        // Switch the outside focus node.
        _focusNode = widget.focusNode!;
      }
    }
  }

  @override
  void dispose() {
    _overlayEntry?.remove();
    _scrollController.dispose();
    _keyboardSlideController.dispose();
    _cursorBlinkController.dispose();

    if (widget.controller != null) {
      // We should only detach our listener and not dispose an outside
      // controller if provided.
      _controller.removeListener(_handleControllerUpdate);
    } else {
      _controller.dispose();
    }

    if (widget.focusNode == null) {
      // Dispose the local focus node.
      _focusNode.dispose();
    }

    _keyboardFocusScopeNode.removeListener(_handleKeyboardFocusChanged);
    _keyboardFocusScopeNode.dispose();

    super.dispose();
  }

  void _handleBlinkUpdate() {
    if (_cursorBlinkController.value > 1 / 2) {
      if (_cursorOpacity == 1) return;
      // Set the cursor opacity to 1 when the blink controller value is greater
      // than 1/2, i.e. roughly half of the time.
      setState(() {
        _cursorOpacity = 1;
      });
      return;
    }

    if (_cursorOpacity == 0) return;
    // Set the cursor opacity to 0 when the blink controller value is smaller
    // than *or equal to* 1/2. Note that we always start at 1/2 in order to
    // immediately make the cursor visible once the controller advances.
    setState(() {
      _cursorOpacity = 0;
    });
  }

  void _handleControllerUpdate() {
    // We want to automatically scroll the math field to the right when the
    // cursor is all the way to the right.
    if (_controller.root.cursorAtTheEnd()) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        // The scroll view may not be attached yet (e.g. the field just
        // rebuilt); skip rather than dereferencing a detached controller.
        if (!_scrollController.hasClients) return;
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 100),
          curve: Curves.fastOutSlowIn,
        );
      });
    }

    final expression = _controller.currentEditingValue(
      placeholderWhenEmpty: false,
    );
    // We want to make sure to execute the callback after we have
    // executed all of our logic that we know has to be executed.
    // This is because the callback might throw an exception, in which
    // case we would lose the cursor.
    widget.onChanged?.call(expression);
  }

  /// Handles any focus changes of the math field, i.e. essentially when
  /// the math keyboard should be opened and when it should be closed.
  ///
  /// When [open] is true, the keyboard should be opened and vice versa.
  void _handleFocusChanged(BuildContext context, {required bool open}) {
    if (open) {
      // Escape returns focus to the field but must leave the keyboard closed,
      // so honor a one-shot suppression instead of reopening.
      if (_suppressReopen) {
        _suppressReopen = false;
        // The field keeps focus (the keyboard just closed), so the caret must
        // keep blinking to show the field is still active.
        _cursorBlinkController.repeat();
        setState(() {});
        return;
      }
      // Insert the overlay only if it is not already mounted (re-inserting
      // would drop key focus), and drive the slide forward only if it is not
      // already opening/open. Using `forward()` without `from: 0` resumes an
      // in-progress slide-out, so refocusing mid-close reopens smoothly instead
      // of leaving no keyboard.
      if (!_keyboardMounted) {
        _openKeyboard(context);
      }
      if (!_keyboardOpen) {
        _keyboardSlideController.forward();
      }
      _cursorBlinkController.repeat();
      _showFieldOnScreen();
    } else {
      _cursorBlinkController.value = 1 / 2;
      _maybeCloseKeyboard();
    }

    setState(() {
      // Mark as dirty in order to respond to the focus node update.
    });
  }

  void _handleKeyboardFocusChanged() {
    if (!mounted) return;
    // A key losing focus might mean focus is leaving the whole keyboard; the
    // deferred check decides whether to actually close.
    if (!_keyboardFocusScopeNode.hasFocus) {
      _maybeCloseKeyboard();
    }
    setState(() {
      // The field's own focus outline depends on where focus currently sits.
    });
  }

  /// Closes the keyboard, but only once focus has settled outside both the
  /// field and the keys.
  ///
  /// Focus moving from the field to a key (or back) blurs one node in the same
  /// frame the other gains focus, so the decision is deferred to the next frame
  /// to read the settled state.
  void _maybeCloseKeyboard() {
    // With a screen reader active, focus routinely leaves the field as the user
    // explores the keys through the accessibility cursor, and the keys sit in a
    // separate overlay at the end of the semantics tree. Closing on blur would
    // make the keyboard vanish before it can be reached, so keep it open and let
    // submit or the back gesture dismiss it instead.
    if (MediaQuery.maybeOf(context)?.accessibleNavigation ?? false) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      if (_focusNode.hasFocus || _keyboardFocusScopeNode.hasFocus) return;
      _closeKeyboard();
    });
  }

  /// Hands focus from the field onto the first key so keyboard and switch-access
  /// users move onto the on-screen keyboard; from there tab traverses the keys
  /// as ordinary buttons (and eventually out to the next control).
  void _enterKeyboard() {
    // The scope only has a context while the keyboard overlay is mounted;
    // guard against acting on it otherwise (nextFocus would deref a null
    // context).
    if (_keyboardFocusScopeNode.context == null) return;
    _keyboardFocusScopeNode.requestFocus();
    // Move off the bare scope onto the first focusable key.
    _keyboardFocusScopeNode.nextFocus();
  }

  /// Opens the keyboard in response to a tap or an accessibility activation of
  /// the field.
  void _handleTap() {
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    } else if (!_keyboardOpen) {
      // The field can be focused while the keyboard is closed (e.g. after
      // escape); reopen it.
      _handleFocusChanged(context, open: true);
    }
  }

  /// Returns focus to the field when tab moves past the first key (shift+tab).
  void _returnFocusToField() {
    _focusNode.requestFocus();
  }

  /// Leaves the keyboard for the control after the field when tab moves past
  /// the last key, so focus is never trapped inside the keys (WCAG 2.1.2).
  void _exitKeyboardForward() {
    _closeKeyboard();
    _focusNode.nextFocus();
  }

  /// Dismisses the keyboard, used by the escape key both from a focused key and
  /// from the field itself.
  ///
  /// If focus is on a key (not the field), it is returned to the field, and
  /// that return must not reopen the keyboard. If the field already holds focus
  /// (escape pressed on the field), closing is enough — setting the suppression
  /// flag there would leave it stuck and swallow the next legitimate reopen.
  void _dismissKeyboard() {
    if (!_focusNode.hasFocus) {
      _suppressReopen = true;
      _focusNode.requestFocus();
    }
    _closeKeyboard();
  }

  bool _showFieldOnScreenScheduled = false;

  /// Shows the math field on screen by e.g. auto scrolling in list views.
  void _showFieldOnScreen() {
    if (_showFieldOnScreenScheduled) {
      return;
    }
    _showFieldOnScreenScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _showFieldOnScreenScheduled = false;
      if (!mounted) return;

      context.findRenderObject()!.showOnScreen(
        duration: const Duration(milliseconds: 100),
        curve: Curves.fastOutSlowIn,
      );
    });
  }

  void _openKeyboard(BuildContext context) {
    if (!widget.opensKeyboard) return;

    _overlayEntry?.remove();
    _overlayEntry = OverlayEntry(
      builder: (context) {
        return Localizations.override(
          // Make sure to inject the same locale the math field uses in order
          // to match the decimal separators.
          context: this.context,
          locale: Localizations.localeOf(this.context),
          child: MathKeyboard(
            isShowMultiplyValueAsDot: widget.isShowMultiplyValueAsDot,
            controller: _controller,
            type: widget.keyboardType,
            variables: _variables,
            onSubmit: _submit,
            // Note that we need to pass the insets state, style, and semantics
            // like this because the overlay context does not have the ancestor
            // state.
            insetsState: MathKeyboardViewInsetsState.of(this.context),
            slideAnimation: _keyboardSlideController,
            style: widget.style ?? MathKeyboardTheme.styleOf(this.context),
            semantics:
                widget.semantics ?? MathKeyboardTheme.semanticsOf(this.context),
            decimalSeparator: _decimalSeparator,
            focusScopeNode: _keyboardFocusScopeNode,
            onExitToField: _returnFocusToField,
            onExitToNext: _exitKeyboardForward,
            onClose: _dismissKeyboard,
          ),
        );
      },
    );

    Overlay.of(context).insert(_overlayEntry!);
  }

  /// Launches keyboard slide animation in reversed direction.
  /// By the end of it the [_overlayEntry] will be removed
  /// by the [_keyboardSlideController] listener callback.
  ///
  /// Keep in mind: it does not remove the focus from the field.
  void _closeKeyboard() {
    _keyboardSlideController.reverse();
  }

  void _submit() {
    _focusNode.unfocus();
    // Dismiss explicitly: under a screen reader the focus-driven close is
    // suppressed, so submitting must close the keyboard itself.
    _closeKeyboard();
    widget.onSubmitted?.call(
      _controller.currentEditingValue(placeholderWhenEmpty: false),
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent keyEvent) {
    if (keyEvent is! KeyDownEvent) {
      // We do not want to handle key up events in order to prevent double
      // detection of logical key events (pressing backspace would be triggered
      // twice - once for key down and once for key up). Characters already
      // handle this by default (keyEvent.character is null for key up) but
      // we can still cancel early :)
      return KeyEventResult.ignored;
    }

    // Tab moves focus from the field into the keys (shift+tab keeps the normal
    // reverse traversal that leaves the field). Only when the keyboard is
    // actually shown — otherwise leave Tab to the default traversal so it moves
    // to the next control instead of being swallowed (or entering a keyboard
    // whose keys are not in the tree).
    if (keyEvent.logicalKey == LogicalKeyboardKey.tab &&
        !HardwareKeyboard.instance.isShiftPressed &&
        _keyboardOpen) {
      _enterKeyboard();
      return KeyEventResult.handled;
    }

    // Escape dismisses the keyboard while the field holds focus. (When a key
    // holds focus, the keyboard's own escape shortcut handles it instead.)
    if (keyEvent.logicalKey == LogicalKeyboardKey.escape && _keyboardOpen) {
      _dismissKeyboard();
      return KeyEventResult.handled;
    }

    final configs =
        <List<KeyboardButtonConfig>>[
          if (widget.keyboardType ==
              MathKeyboardType.expression) ...<List<KeyboardButtonConfig>>[
            ...standardKeyboard(
              isShowMultiplyValueAsDot: widget.isShowMultiplyValueAsDot,
            ),
            ...functionKeyboard,
          ] else if (widget.keyboardType == MathKeyboardType.numberOnly) ...[
            ...numberKeyboard,
          ],
        ].fold<List<KeyboardButtonConfig>>([], (previousValue, element) {
          return previousValue..addAll(element);
        });

    final characterResult = _handleCharacter(keyEvent.character, configs);
    if (characterResult != null) {
      return characterResult;
    }
    final logicalKeyResult = _handleLogicalKey(keyEvent.logicalKey, configs);
    if (logicalKeyResult != null) {
      return logicalKeyResult;
    }

    return KeyEventResult.ignored;
  }

  /// Handles the given [KeyEvent.character].
  ///
  /// Returns `null` if not handled (indecisive) and a [KeyEventResult] if we
  /// can conclude about the complete key handling from the action taken.
  KeyEventResult? _handleCharacter(
    String? character,
    List<KeyboardButtonConfig> configs,
  ) {
    if (character == null) return null;
    final lowerCaseCharacter = character.toLowerCase();

    // The button configs take precedence over any variables.
    for (final config in configs) {
      if (config is! BasicKeyboardButtonConfig) continue;
      if (config.keyboardCharacters.isEmpty) continue;

      if (config.keyboardCharacters.any(
        (element) => element.toLowerCase() == lowerCaseCharacter,
      )) {
        final basicConfig = config;
        if (basicConfig.args != null) {
          _controller.addFunction(basicConfig.value, basicConfig.args!);
        } else {
          _controller.addLeaf(basicConfig.value);
        }
        return KeyEventResult.handled;
      }
    }

    if (widget.keyboardType == MathKeyboardType.numberOnly) {
      // Return early in number-only mode because the handlers below are only
      // for variables/constants.
      return null;
    }

    // Handle generally specified constants.
    if (lowerCaseCharacter == 'p') {
      _controller.addLeaf(r'{\pi}');
      return KeyEventResult.handled;
    }
    if (lowerCaseCharacter == 'e') {
      _controller.addLeaf('{e}');
      return KeyEventResult.handled;
    }

    // Handle user-specified variables.
    for (final variable in widget.variables) {
      final startingCharacter = variable.substring(0, 1).toLowerCase();
      if (startingCharacter == lowerCaseCharacter) {
        _controller.addLeaf('{$variable}');
        return KeyEventResult.handled;
      }
    }
    return null;
  }

  /// Handles the given [KeyEvent.logicalKey].
  ///
  /// Returns `null` if not handled (indecisive) and a [KeyEventResult] if we
  /// can conclude about the complete key handling from the action taken.
  KeyEventResult? _handleLogicalKey(
    LogicalKeyboardKey logicalKey,
    List<KeyboardButtonConfig> configs,
  ) {
    // Check logical, fixed keyboard bindings (like backspace and arrow keys).
    if (logicalKey == LogicalKeyboardKey.backspace &&
        configs.any((element) => element is DeleteButtonConfig)) {
      _controller.goBack(deleteMode: true);
      return KeyEventResult.handled;
    }
    if ((logicalKey == LogicalKeyboardKey.arrowRight ||
            logicalKey == LogicalKeyboardKey.arrowDown) &&
        configs.any((element) => element is NextButtonConfig)) {
      _controller.goNext();
      return KeyEventResult.handled;
    }
    if ((logicalKey == LogicalKeyboardKey.arrowLeft ||
            logicalKey == LogicalKeyboardKey.arrowUp) &&
        configs.any((element) => element is PreviousButtonConfig)) {
      _controller.goBack();
      return KeyEventResult.handled;
    }
    if ((logicalKey == LogicalKeyboardKey.enter ||
            logicalKey == LogicalKeyboardKey.numpadEnter) &&
        configs.any((element) => element is SubmitButtonConfig)) {
      _submit();
      return KeyEventResult.handled;
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_keyboardMounted,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) {
          _closeKeyboard();
        }
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: Focus(
          focusNode: _focusNode,
          autofocus: widget.autofocus,
          // On devices with software keyboards, we *cannot* (properly) prevent the
          // software keyboard from showing when a key on the physical keyboard
          // is pressed. See https://github.com/flutter/flutter/issues/44681.
          // todo: fix the problem once we have an update on flutter/flutter#44681.
          onFocusChange: (primary) =>
              _handleFocusChanged(context, open: primary),
          onKeyEvent: _handleKey,
          child: GestureDetector(
            onTap: _handleTap,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return _FieldPreview(
                  controller: _controller,
                  scrollController: _scrollController,
                  cursorOpacity: _cursorOpacity,
                  hasFocus: _focusNode.hasFocus,
                  // Route the accessibility activation (screen-reader
                  // double-tap) through the same open logic as a pointer tap,
                  // so the keyboard can be opened without a pointer.
                  onTap: _handleTap,
                  semantics:
                      widget.semantics ??
                      MathKeyboardTheme.semanticsOf(context),
                  semanticsValue: widget.semanticsValue,
                  decimalSeparator: _decimalSeparator,
                  decoration: widget.decoration.applyDefaults(
                    Theme.of(context).inputDecorationTheme,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Widget for previewing the user's input.
class _FieldPreview extends StatelessWidget {
  /// Constructs a [_FieldPreview].
  const _FieldPreview({
    Key? key,
    required this.controller,
    required this.cursorOpacity,
    required this.hasFocus,
    required this.decoration,
    required this.scrollController,
    required this.semantics,
    required this.semanticsValue,
    required this.decimalSeparator,
    required this.onTap,
  }) : super(key: key);

  /// The controller for the math field.
  final MathFieldEditingController controller;

  /// Called when the field is activated (tap or accessibility action), so the
  /// keyboard opens without needing a pointer.
  final VoidCallback onTap;

  /// The screen-reader strings of the math field.
  final MathKeyboardSemantics semantics;

  /// An externally supplied spoken value that overrides the built-in
  /// linearization, or `null` to fall back to [readableExpression].
  final String? semanticsValue;

  /// The resolved decimal separator shown in the preview.
  final DecimalSeparator decimalSeparator;

  /// The scroll controller handling the horizontal positioning inside of the
  /// preview viewport.
  final ScrollController scrollController;

  /// The opacity that the cursor should have in the preview.
  final double cursorOpacity;

  /// Whether this input field has focus right now.
  final bool hasFocus;

  /// The decoration to show around the text field.
  final InputDecoration decoration;

  // Adapted from InputDecorator._getFillColor.
  Color _getDisabledCursorColor(ThemeData themeData) {
    if (!(decoration.filled ?? false)) {
      return themeData.colorScheme.surface;
    }

    if (decoration.fillColor != null) {
      return Color.alphaBlend(
        decoration.fillColor!,
        themeData.colorScheme.surface,
      );
    }

    // dark theme: 10% white (enabled), 5% white (disabled)
    // light theme: 4% black (enabled), 2% black (disabled)
    const darkEnabled = Color(0x1AFFFFFF);
    const darkDisabled = Color(0x0DFFFFFF);
    const lightEnabled = Color(0x0A000000);
    const lightDisabled = Color(0x05000000);

    final Color foregroundColor;
    switch (themeData.brightness) {
      case Brightness.dark:
        foregroundColor = decoration.enabled ? darkEnabled : darkDisabled;
        break;
      case Brightness.light:
        foregroundColor = decoration.enabled ? lightEnabled : lightDisabled;
        break;
    }
    return Color.alphaBlend(foregroundColor, themeData.colorScheme.surface);
  }

  // Adapted from InputDecorator._getInlineStyle.
  TextStyle _getHintStyle(ThemeData themeData) {
    return themeData.textTheme.titleMedium!
        .copyWith(
          color: decoration.enabled
              ? themeData.hintColor
              : themeData.disabledColor,
        )
        .merge(decoration.hintStyle);
  }

  @override
  Widget build(BuildContext context) {
    final tex = decimalSeparator.applyTo(
      controller.root.buildTeXString(
        cursorColor: Color.lerp(
          _getDisabledCursorColor(Theme.of(context)),
          Theme.of(context).textSelectionTheme.cursorColor ??
              Theme.of(context).colorScheme.secondary,
          cursorOpacity,
        ),
      ),
    );

    final Widget field = ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: double.infinity,
        minHeight: 48,
      ),
      child: InputDecorator(
        textAlignVertical: TextAlignVertical.center,
        // TODO: replace once the decorator handles the hint.
        // isEmpty: controller.isEmpty,
        isEmpty: false,
        isFocused: hasFocus,
        decoration: decoration,
        child: SingleChildScrollView(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          child: Stack(
            children: [
              Transform.translate(
                offset: !controller.isEmpty
                    ? Offset.zero
                    // This is a workaround for aligning the cursor properly
                    // when the math field is empty. This way it matches the
                    // TextField behavior.
                    : Offset(-1, 0),
                child: Math.tex(
                  tex,
                  options: MathOptions(
                    fontSize: MathOptions.defaultFontSize,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              // todo: let InputDecorator take care of the hint text (as soon as
              // todo| we figure out how to deal with the baseline problem).
              if (controller.isEmpty)
                Text(
                  decoration.hintText ?? '',
                  style: _getHintStyle(Theme.of(context)),
                ),
            ],
          ),
        ),
      ),
    );

    // Expose the field as a proper editable text field so the screen reader
    // treats it like one (reading its value and the platform's own, localized
    // caret announcements such as "insertion point at end"). The inner
    // rendering is a typeset image, so its raw semantics are excluded in favor
    // of the plain-text value provided here.
    // Announced as a (non-obscured) text field so screen readers read it as an
    // input and give their native, localized caret narration. The [onTap]
    // action lets a screen-reader activation (e.g. VoiceOver double-tap) open
    // the keyboard, since the ancestor gesture detector's tap is not on this
    // node. Editing actions are intentionally not declared: input comes from
    // the custom math keyboard, not from `onSetText`/`onSetSelection`.
    // Prefer an externally supplied spoken value (e.g. from a dedicated
    // TeX-to-speech engine); fall back to the built-in linearization otherwise.
    final readableExpression =
        semanticsValue ??
        controller.readableExpression(
          semantics,
          decimalSeparator: decimalSeparator,
        );
    return Semantics(
      textField: true,
      // The field is not editable via the OS keyboard (input comes from the
      // custom math keyboard); marking it read-only is accurate.
      readOnly: true,
      // Native screen readers read the `value` of a text field node, but
      // Flutter web does not surface the value of a synthetic (non-EditableText)
      // text field — it only ever reads the accessible *name*. So on web fold
      // the expression into the name (which is the channel that demonstrably
      // works — the hint is read the same way), mirroring the placeholder →
      // value behaviour: the hint when empty, the expression once there is one.
      label: kIsWeb && readableExpression.isNotEmpty
          ? readableExpression
          : _semanticsLabel,
      value: kIsWeb ? null : readableExpression,
      // The decorator subtree (which renders the validation error) is excluded,
      // so a `MathFormField` error would otherwise be silent to screen readers.
      // Surface it on this node instead.
      hint: decoration.errorText,
      onTap: onTap,
      // Drop the descendants' raw semantics (typeset glyphs + the decorator's
      // own label/hint/error nodes) in favour of the curated node above.
      excludeSemantics: true,
      child: field,
    );
  }

  /// The accessibility label describing the field itself.
  String get _semanticsLabel =>
      decoration.labelText ?? decoration.hintText ?? semantics.mathFieldLabel;
}

/// A controller for an editable math field.
class MathFieldEditingController extends ChangeNotifier {
  /// Constructs a [MathKeyboardViewModel].
  MathFieldEditingController() {
    currentNode = root;
    currentNode.setCursor();
  }

  /// Type of the Keyboard.
  bool secondPage = false;

  /// The root node of the expression.
  TeXNode root = TeXNode(null);

  /// The block the user is currently in.
  late TeXNode currentNode;

  /// Returns the current editing value (expression), which requires temporarily
  /// removing the cursor. When [placeholderWhenEmpty] is true, a TeX \Box
  /// is returned as a placeholder.
  String currentEditingValue({bool placeholderWhenEmpty = true}) {
    currentNode.removeCursor();
    // Store the expression as a TeX string.
    final expression = root.buildTeXString(
      // By passing null as the cursor color here, we are asserting
      // that the cursor is not part of the tree in a way.
      cursorColor: null,
      placeholderWhenEmpty: placeholderWhenEmpty,
    );
    currentNode.setCursor();

    return expression;
  }

  /// Clears the current value and sets it to the [expression] equivalent.
  void updateValue(Expression expression) {
    try {
      root = convertMathExpressionToTeXNode(expression);
    } catch (e) {
      throw Exception('Unsupported input expression $expression ($e)');
    }
    currentNode = root;
    currentNode.courserPosition = currentNode.children.length;
    currentNode.setCursor();
    notifyListeners();
  }

  /// Navigate to the previous node.
  void goBack({bool deleteMode = false}) {
    final state = deleteMode
        ? currentNode.remove()
        : currentNode.shiftCursorLeft();
    switch (state) {
      // CASE 1: Courser was moved 1 position to the left in the current node.
      case NavigationState.success:
        notifyListeners();
        return;
      // CASE 2: The upcoming tex is a function.
      // We want to step in this function rather than skipping/deleting it.
      case NavigationState.func:
        final pos = currentNode.courserPosition;
        currentNode = (currentNode.children[pos] as TeXFunction).argNodes.last;
        currentNode.courserPosition = currentNode.children.length;
        currentNode.setCursor();
        notifyListeners();
        return;
      // CASE 3: The courser is already at the beginning of this node.
      case NavigationState.end:
        // If the current node is the root, we can't navigate further.
        if (currentNode.parent == null) {
          return;
        }
        // Otherwise, the current node must be a function argument.
        currentNode.removeCursor();
        final parent = currentNode.parent!;
        final nextArg = parent.argNodes.indexOf(currentNode) - 1;
        // If the parent function has another argument before this one,
        // we jump into that, otherwise we position the courser right
        // before the function.
        if (nextArg < 0) {
          currentNode = parent.parent;
          currentNode.courserPosition = currentNode.children.indexOf(parent);
          if (deleteMode) {
            currentNode.children.remove(parent);
          }
          currentNode.setCursor();
        } else {
          currentNode = currentNode.parent!.argNodes[nextArg];
          currentNode.courserPosition = currentNode.children.length;
          currentNode.setCursor();
        }
        notifyListeners();
    }
  }

  /// Navigate to the next node.
  void goNext() {
    final state = currentNode.shiftCursorRight();
    switch (state) {
      // CASE 1: Courser was moved 1 position to the right in the current node.
      case NavigationState.success:
        notifyListeners();
        return;
      // CASE 2: The upcoming tex is a function.
      // We want to step in this function rather than skipping it.
      case NavigationState.func:
        final pos = currentNode.courserPosition - 1;
        currentNode = (currentNode.children[pos] as TeXFunction).argNodes.first;
        currentNode.courserPosition = 0;
        currentNode.setCursor();
        notifyListeners();
        return;
      // CASE 3: The courser is already at the end of this node.
      case NavigationState.end:
        // If the current node is the root, we can't navigate further.
        if (currentNode.parent == null) {
          return;
        }
        // Otherwise, the current node must be a function argument.
        currentNode.removeCursor();
        final parent = currentNode.parent!;
        final nextArg = parent.argNodes.indexOf(currentNode) + 1;
        // If the parent function has another argument after this one,
        // we jump into that, otherwise we position the courser right
        // after the function.
        if (nextArg >= parent.argNodes.length) {
          currentNode = parent.parent;
          currentNode.courserPosition =
              currentNode.children.indexOf(parent) + 1;
          currentNode.setCursor();
        } else {
          currentNode = currentNode.parent!.argNodes[nextArg];
          currentNode.courserPosition = 0;
          currentNode.setCursor();
        }
        notifyListeners();
    }
  }

  /// Returns a plain-text, screen-reader friendly rendering of the whole
  /// expression, used as the accessible value of the text field.
  ///
  /// The [semantics] provide the spoken words for tokens and functions.
  ///
  /// The [decimalSeparator] is spoken in place of the canonical `.`, so that a
  /// screen reader announces the same separator the field displays and the
  /// decimal key announces.
  String readableExpression(
    MathKeyboardSemantics semantics, {
    DecimalSeparator decimalSeparator = DecimalSeparator.dot,
  }) => _readNode(root, semantics, decimalSeparator);

  String _readNode(
    TeXNode node,
    MathKeyboardSemantics semantics,
    DecimalSeparator decimalSeparator,
  ) {
    final parts = <String>[];
    // The digits and the decimal separator of one number are spoken as a single
    // token ("1,5", "23"), because screen readers spell space separated digits
    // out one by one and drop a lone separator entirely, turning "1 , 5" into
    // "one five". The cursor may sit inside a number, so it does not break the
    // run.
    final number = StringBuffer();
    void flushNumber() {
      if (number.isEmpty) return;
      parts.add(number.toString());
      number.clear();
    }

    for (final tex in node.children) {
      if (tex is TeXLeaf && _isNumberPart(tex.expression)) {
        number.write(
          tex.expression == '.' ? decimalSeparator.symbol : tex.expression,
        );
        continue;
      }
      final part = switch (tex) {
        TeXLeaf() => semantics.tokenLabel(tex.expression),
        TeXFunction() => [
          semantics.functionLabel(tex.expression),
          for (final argument in tex.argNodes)
            _readNode(argument, semantics, decimalSeparator),
        ].where((read) => read.isNotEmpty).join(' '),
        // The cursor and anything else contribute nothing.
        _ => '',
      };
      if (tex is! Cursor) flushNumber();
      if (part.isNotEmpty) parts.add(part);
    }
    flushNumber();
    return parts.join(' ');
  }

  /// Whether [tex] is a digit or the canonical decimal separator, i.e. a leaf
  /// that is read as part of the number it belongs to.
  static bool _isNumberPart(String tex) =>
      tex.length == 1 &&
      (tex == '.' || (tex.codeUnitAt(0) >= 0x30 && tex.codeUnitAt(0) <= 0x39));

  /// Returns a screen-reader friendly description of the cursor's location.
  ///
  /// Combines the structural context (for example "numerator" or "exponent")
  /// with the token adjacent to the cursor (for example "before 2", or, at a
  /// boundary, "start of expression" / "end of expression" / "empty"). The
  /// [semantics] provide the words used.
  String describeCursorContext(MathKeyboardSemantics semantics) {
    final node = currentNode;
    final structural = _cursorStructuralLabel(node, semantics);
    final container = structural.isEmpty
        ? semantics.expressionContainerLabel
        : structural;
    final right = _spokenTeXAt(node, node.courserPosition + 1, semantics);
    final left = _spokenTeXAt(node, node.courserPosition - 1, semantics);
    final atStart = left == null;
    final atEnd = right == null;

    // At the boundaries, report start/end (like a text field's "insertion point
    // at start/end") rather than the adjacent token.
    if (atStart && atEnd) {
      return [
        if (structural.isNotEmpty) structural,
        semantics.emptyLabel,
      ].join(', ');
    }
    if (atStart) return semantics.startOfContainer(container);
    if (atEnd) return semantics.endOfContainer(container);

    return [
      if (structural.isNotEmpty) structural,
      semantics.beforeToken(right),
    ].join(', ');
  }

  /// Returns the structural role of [node] within its parent function, such as
  /// "numerator" or "exponent", or an empty string at the expression root.
  String _cursorStructuralLabel(TeXNode node, MathKeyboardSemantics semantics) {
    final parent = node.parent;
    if (parent == null) return '';
    final index = parent.argNodes.indexOf(node);
    final expression = parent.expression;
    if (expression.startsWith(r'\frac')) {
      return index == 0 ? semantics.numeratorLabel : semantics.denominatorLabel;
    }
    if (expression.startsWith('^')) {
      return semantics.exponentLabel;
    }
    if (expression.startsWith(r'\sqrt')) {
      if (parent.args.length == 2) {
        return index == 0 ? semantics.rootIndexLabel : semantics.underRootLabel;
      }
      return semantics.underSquareRootLabel;
    }
    if (expression.startsWith(r'\log')) {
      return index == 0 ? semantics.logBaseLabel : semantics.logArgumentLabel;
    }
    return semantics.insideParenthesesLabel;
  }

  /// Returns the spoken description of the child at [index] within [node], or
  /// `null` when there is none (or it is the cursor).
  String? _spokenTeXAt(
    TeXNode node,
    int index,
    MathKeyboardSemantics semantics,
  ) {
    if (index < 0 || index >= node.children.length) {
      return null;
    }
    final tex = node.children[index];
    return switch (tex) {
      Cursor() => null,
      TeXFunction() => semantics.functionLabel(tex.expression),
      TeXLeaf() => semantics.tokenLabel(tex.expression),
      _ => null,
    };
  }

  /// Add leaf to the current node.
  void addLeaf(String tex) {
    currentNode.addTeX(TeXLeaf(tex));
    notifyListeners();
  }

  /// Add function to the current node.
  void addFunction(String tex, List<TeXArg> args) {
    currentNode.removeCursor();
    final func = TeXFunction(tex, currentNode, args);

    /// Adding a pow requires further action, that's why we handle it in it's
    /// own function.
    if (tex.startsWith('^')) {
      addPow(func);
    }
    // The same applies for fractions.
    else if (tex == r'\frac') {
      addFrac(func);
    } else {
      currentNode.addTeX(func);
      currentNode = func.argNodes.first;
    }
    currentNode.setCursor();
    notifyListeners();
  }

  /// Adds a pow to the current node
  ///
  /// If the expression is ^2 instead of ^, we want to set 2 as the argument
  /// of the pow function directly.
  void addPow(TeXFunction pow) {
    final posBefore = currentNode.courserPosition - 1;

    /// We don't allow having to pow's next to each other (x^2^2), since this
    /// is not supported by TeX.
    if (currentNode.children.isEmpty ||
        currentNode.courserPosition == 0 ||
        currentNode.children[posBefore].expression == '^' ||
        currentNode.courserPosition < currentNode.children.length &&
            currentNode.children[posBefore + 1].expression == '^') {
      return;
    }
    if (pow.expression.endsWith('2')) {
      final powCopy = TeXFunction('^', pow.parent, pow.args, pow.argNodes);
      powCopy.argNodes.first.addTeX(const TeXLeaf('2'));
      currentNode.addTeX(powCopy);
    } else {
      currentNode.addTeX(pow);
      currentNode = pow.argNodes.first;
    }
  }

  /// Adds a fraction to the current node.
  ///
  /// There are two options: Either we divide the previous term, or we add an
  /// empty frac.
  void addFrac(TeXFunction frac) {
    // We first want to divide the list with children at the current courser
    // position. This way, we can always look at the last element in the list,
    // when taking the numerator, and don't need to keep track of the index.
    final tail = currentNode.children.sublist(currentNode.courserPosition);
    currentNode.children.removeRange(
      currentNode.courserPosition,
      currentNode.children.length,
    );
    // Expressions that indicate operators.
    final operators = ['+', '-', r'\cdot', r'\div'];
    // We need to determine whether we want to append an empty fraction or
    // divide the last expression, therefore keep it as the numerator.
    var keepNumerator = true;
    // There are 3 cases where we want to append a clean fraction, and therefore
    // don't keep a numerator.
    // CASE 1: The current node is empty.
    if (currentNode.children.isEmpty) {
      keepNumerator = false;
    }
    // CASE 2: The tex symbol before is a opening parenthesis.
    else if (currentNode.children.last.expression.endsWith('(')) {
      keepNumerator = false;
    }
    // CASE 3: The tex symbol before is an operator.
    else if (operators.contains(currentNode.children.last.expression)) {
      keepNumerator = false;
    }
    // If the goal is to divide the previous expression, we want to remove this
    // part from the current node and use it as the first argument of the frac.
    if (keepNumerator) {
      _takeNumerator(frac);
      // We then need to set the courserPosition to the new length of the
      // current node's children list.
      currentNode.courserPosition = currentNode.children.length;
    }
    currentNode.addTeX(frac);
    // We know want to add all elements that we saved earlier to the end of
    // the list.
    currentNode.children.addAll(tail);
    // If we took the numerator, we want to jump straight into the second
    // argument.
    currentNode = frac.argNodes[keepNumerator ? 1 : 0];
  }

  /// Takes a numerator off the current node and inserts it in a frac's first
  /// argument.
  void _takeNumerator(TeXFunction frac) {
    // We remove the last TeX-object from the current node and insert it in the
    // frac's first argument.
    var lastTeX = currentNode.children.removeLast();
    frac.argNodes.first.children.insert(0, lastTeX);
    // If we move a TeXFunction, we need to update it's parent!
    if (lastTeX is TeXFunction) {
      lastTeX.parent = frac.argNodes.first;
    }
    // It is probably not enough to just take the last TeX-object. In the
    // following base cases we need to move further TeX-objects.

    // CASE 1: Number (consisting of more than one digit)
    // If the last expression was a number, we need to make sure that we take
    // the whole number, since the digits are in fact single TeX objects.
    final numbers = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '.'];
    if (numbers.contains(lastTeX.expression)) {
      while (currentNode.children.isNotEmpty &&
          numbers.contains(currentNode.children.last.expression)) {
        lastTeX = currentNode.children.removeLast();
        frac.argNodes.first.children.insert(0, lastTeX);
      }
    }
    // CASE 2: Parentheses
    // If the last expression was an closing parenthesis, we need to repeat
    // this with every TeX object (going backwards) until we reach the
    // counter part of this parenthesis.
    else if (lastTeX.expression == ')') {
      // This was an exercise in my first semester at university LOL.
      final stack = [')'];
      while (currentNode.children.isNotEmpty && stack.isNotEmpty) {
        lastTeX = currentNode.children.removeLast();
        // If we move a TeXFunction, we need to update it's parent!
        if (lastTeX is TeXFunction) {
          lastTeX.parent = frac.argNodes.first;
        }
        if (lastTeX.expression.contains(')')) {
          stack.add(')');
        }
        if (lastTeX.expression.contains('(')) {
          stack.removeLast();
        }
        frac.argNodes.first.children.insert(0, lastTeX);
      }
    }
    // CASE 3: Power
    // There's one more case where we need to take more off the current node
    // then the last expression. The power has it's first argument (the base)
    // in front of itself. Therefore we need to determine the base and insert
    // it in the fractions first argument. We can use a recursive call for
    // that.
    else if (lastTeX.expression.startsWith('^')) {
      _takeNumerator(frac);
    }
  }

  /// Clears all by resetting the controller.
  ///
  /// This will discard the old [root].
  void clear() {
    root = TeXNode(null);
    currentNode = root;
    currentNode.courserPosition = 0;
    currentNode.setCursor();
    notifyListeners();
  }

  /// Switches between Page 1 and 2.
  void togglePage() {
    secondPage = !secondPage;
    notifyListeners();
  }

  /// Whether the controller is empty or not.
  bool get isEmpty {
    // Consider that there's always the courser as a child.
    if (root == currentNode) {
      return root.children.length < 2;
    } else {
      return root.children.isEmpty;
    }
  }

  var _disposed = false;

  @override
  void dispose() {
    assert(!_disposed);
    _disposed = true;
    super.dispose();
  }

  @override
  void removeListener(VoidCallback listener) {
    // Workaround for the fact that the AnimatedBuilder's in the math keyboard
    // overlay might be disposed after the math field is disposed.
    if (_disposed) return;
    super.removeListener(listener);
  }
}
