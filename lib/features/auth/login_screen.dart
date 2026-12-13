import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_repository.dart';
import '../../core/config/app_config.dart';

/// Email/password login gate. On success hands the [LoginResult] to
/// [onLoginSuccess] so `main.dart` can wire the access token and start the
/// sync engine before navigating to `NavShell`. [onCancel], when set, shows
/// a back button to return to the account picker instead (there's nothing
/// to cancel back to on a true cold start, so `main.dart` leaves it null
/// there).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.authRepository, required this.onLoginSuccess, this.onCancel});

  final AuthRepository authRepository;
  final void Function(LoginResult result) onLoginSuccess;
  final VoidCallback? onCancel;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await widget.authRepository.login(
        _emailController.text,
        _passwordController.text,
      );
      if (!mounted) return;
      if (result.success) {
        widget.onLoginSuccess(result);
      } else {
        setState(() => _errorMessage = 'Неверная почта или пароль');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось войти');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            if (widget.onCancel != null)
              Positioned(
                top: 8,
                left: 8,
                child: IconButton(onPressed: widget.onCancel, icon: const Icon(Icons.arrow_back)),
              ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: Image.asset('assets/logo.png', width: 64)),
                      const SizedBox(height: 4),
                      Center(
                        child: Text(appVersionLabel, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _emailController,
                        decoration: const InputDecoration(
                          labelText: 'Почта',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordController,
                        decoration: const InputDecoration(
                          labelText: 'Пароль',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                        obscureText: true,
                        onSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 16),
                      if (_isLoading) const LinearProgressIndicator(),
                      if (_errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
                        ),
                      ElevatedButton(
                        onPressed: _isLoading ? null : _submit,
                        child: const Text('Войти'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
