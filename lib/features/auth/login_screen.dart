import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_repository.dart';

/// Minimal login gate: email/password, submit, error message. On success
/// hands the [LoginResult] to [onLoginSuccess] so `main.dart` can wire the
/// access token and start the sync engine before navigating to `NavShell`.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.authRepository, required this.onLoginSuccess});

  final AuthRepository authRepository;
  final void Function(LoginResult result) onLoginSuccess;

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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _emailController,
                  decoration: const InputDecoration(labelText: 'Почта'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordController,
                  decoration: const InputDecoration(labelText: 'Пароль'),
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
    );
  }
}
