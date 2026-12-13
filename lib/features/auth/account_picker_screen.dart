import 'package:material_ui/material_ui.dart';

import '../../core/auth/account_directory.dart';
import '../../core/config/app_config.dart';
import '../../theme.dart';

/// Startup/shift-change screen: pick who you are from everyone who has ever
/// logged in on this terminal, or add a new admin via full email/password
/// login. Also the only place with an "exit the app" button - leaving this
/// screen (or the PIN pad behind it) is the sole way out besides ending a
/// shift, per the kiosk requirement.
class AccountPickerScreen extends StatelessWidget {
  const AccountPickerScreen({
    super.key,
    required this.accounts,
    required this.onPickAccount,
    required this.onAddAccount,
    required this.onExitApp,
  });

  final List<CachedAccount> accounts;
  final void Function(CachedAccount account) onPickAccount;
  final VoidCallback onAddAccount;
  final VoidCallback onExitApp;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/logo.png', width: 72),
                const SizedBox(height: 4),
                Text(appVersionLabel, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                const SizedBox(height: 12),
                const Text('Кто работает?', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
                const SizedBox(height: 32),
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final account in accounts)
                      _AccountTile(
                        account: account,
                        onTap: () => onPickAccount(account),
                      ),
                    _AddAccountTile(onTap: onAddAccount),
                  ],
                ),
                const SizedBox(height: 48),
                OutlinedButton.icon(
                  onPressed: onExitApp,
                  icon: const Icon(Icons.exit_to_app),
                  label: const Text('Выйти из приложения'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account, required this.onTap});

  final CachedAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radiusDefault),
      child: Container(
        width: 140,
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radiusDefault),
          border: Border.all(color: primaryColor.withValues(alpha: 0.15)),
        ),
        child: Column(
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: primaryColor.withValues(alpha: 0.12),
              child: Text(
                account.name.isNotEmpty ? account.name[0].toUpperCase() : '?',
                style: const TextStyle(fontSize: 24, color: primaryColor, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 12),
            Text(account.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _AddAccountTile extends StatelessWidget {
  const _AddAccountTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radiusDefault),
      child: Container(
        width: 140,
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radiusDefault),
          border: Border.all(color: primaryColor.withValues(alpha: 0.3), style: BorderStyle.solid),
        ),
        child: Column(
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: Colors.transparent,
              child: Icon(Icons.add, size: 32, color: primaryColor),
            ),
            const SizedBox(height: 12),
            const Text('Другой сотрудник', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
