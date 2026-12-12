import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/account_directory.dart';
import '../../core/auth/auth_repository.dart';
import '../../theme.dart';

/// Numeric PIN pad for the admin picked in [AccountPickerScreen]. Pops
/// nothing - on success it hands the [LoginResult] to [onLoginSuccess]
/// exactly like [LoginScreen] does, so `main.dart` wires it the same way
/// regardless of which path the admin came in through.
class PinEntryScreen extends StatefulWidget {
  const PinEntryScreen({
    super.key,
    required this.account,
    required this.authRepository,
    required this.onLoginSuccess,
    required this.onUseEmailInstead,
    required this.onBack,
  });

  final CachedAccount account;
  final AuthRepository authRepository;
  final void Function(LoginResult result) onLoginSuccess;
  final VoidCallback onUseEmailInstead;
  final VoidCallback onBack;

  @override
  State<PinEntryScreen> createState() => _PinEntryScreenState();
}

class _PinEntryScreenState extends State<PinEntryScreen> {
  String _pin = '';
  bool _loading = false;
  String? _error;
  final _focusNode = FocusNode(debugLabel: 'pin-pad');

  /// PINs are exactly 4 digits - the pad submits as soon as the 4th digit
  /// is entered, like a phone lock screen.
  static const pinLength = 4;

  static final _digitKeys = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.digit0: '0',
    LogicalKeyboardKey.digit1: '1',
    LogicalKeyboardKey.digit2: '2',
    LogicalKeyboardKey.digit3: '3',
    LogicalKeyboardKey.digit4: '4',
    LogicalKeyboardKey.digit5: '5',
    LogicalKeyboardKey.digit6: '6',
    LogicalKeyboardKey.digit7: '7',
    LogicalKeyboardKey.digit8: '8',
    LogicalKeyboardKey.digit9: '9',
    LogicalKeyboardKey.numpad0: '0',
    LogicalKeyboardKey.numpad1: '1',
    LogicalKeyboardKey.numpad2: '2',
    LogicalKeyboardKey.numpad3: '3',
    LogicalKeyboardKey.numpad4: '4',
    LogicalKeyboardKey.numpad5: '5',
    LogicalKeyboardKey.numpad6: '6',
    LogicalKeyboardKey.numpad7: '7',
    LogicalKeyboardKey.numpad8: '8',
    LogicalKeyboardKey.numpad9: '9',
  };

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  /// Physical keyboard: digits (top row or numpad, any layout), Backspace /
  /// Delete to erase, Escape to go back to the account list.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final digit = _digitKeys[key] ??
        (event.character != null && RegExp(r'^[0-9]$').hasMatch(event.character!) ? event.character : null);
    if (digit != null) {
      _onDigit(digit);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) {
      _onBackspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.onBack();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onDigit(String digit) {
    if (_pin.length >= pinLength || _loading) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
    if (_pin.length == pinLength) _submit();
  }

  void _onBackspace() {
    if (_pin.isEmpty || _loading) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (_pin.length != pinLength || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await widget.authRepository.pinLogin(widget.account.adminId, _pin);
    if (!mounted) return;
    if (result.success) {
      widget.onLoginSuccess(result);
    } else {
      setState(() {
        _loading = false;
        _error = result.error ?? (result.offline ? 'Неверный PIN (проверено офлайн)' : 'Неверный PIN');
        _pin = '';
      });
      _focusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  alignment: Alignment.centerLeft,
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back),
                ),
                CircleAvatar(
                  radius: 36,
                  backgroundColor: primaryColor.withValues(alpha: 0.12),
                  child: Text(
                    widget.account.name.isNotEmpty ? widget.account.name[0].toUpperCase() : '?',
                    style: const TextStyle(fontSize: 28, color: primaryColor, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 12),
                Text(widget.account.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < pinLength; i++)
                      Container(
                        width: 16,
                        height: 16,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length ? primaryColor : Colors.transparent,
                          border: Border.all(color: primaryColor.withValues(alpha: 0.4)),
                        ),
                      ),
                  ],
                ),
                if (_loading) const Padding(padding: EdgeInsets.only(top: 16), child: CircularProgressIndicator()),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(_error!, style: const TextStyle(color: Colors.red)),
                  ),
                const SizedBox(height: 24),
                _buildKeypad(),
                const SizedBox(height: 12),
                Text('PIN из 4 цифр — можно вводить с клавиатуры',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: widget.onUseEmailInstead,
                  child: const Text('Войти по email и паролю'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    ),
    );
  }

  Widget _buildKeypad() {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', '⌫'],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final key in row)
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: SizedBox(
                    width: 72,
                    height: 56,
                    child: key.isEmpty
                        ? null
                        : OutlinedButton(
                            onPressed: () {
                              key == '⌫' ? _onBackspace() : _onDigit(key);
                              _focusNode.requestFocus();
                            },
                            style: OutlinedButton.styleFrom(shape: const CircleBorder()),
                            child: Text(key, style: const TextStyle(fontSize: 20)),
                          ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
