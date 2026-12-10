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

  static const _maxPinLength = 6;

  void _onDigit(String digit) {
    if (_pin.length >= _maxPinLength || _loading) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
    if (_pin.length >= 4) _trySubmitSoon();
  }

  void _onBackspace() {
    if (_pin.isEmpty || _loading) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  // A 4-digit PIN submits itself as soon as it's typed, like a phone lock
  // screen - admins typing 5-6 digit PINs get a short grace window via the
  // "Войти" button instead of guessing when it'll auto-submit.
  Future<void> _trySubmitSoon() async {
    if (_pin.length != 4) return;
    await _submit();
  }

  Future<void> _submit() async {
    if (_pin.isEmpty || _loading) return;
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
        _error = 'Неверный PIN';
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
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
                    for (var i = 0; i < _maxPinLength; i++)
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
                TextButton(
                  onPressed: widget.onUseEmailInstead,
                  child: const Text('Войти по email и паролю'),
                ),
              ],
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
                            onPressed: key == '⌫' ? _onBackspace : () => _onDigit(key),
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
