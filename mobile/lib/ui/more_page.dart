import 'package:flutter/material.dart';
import 'backup_page.dart';
import 'contacts_page.dart';
import 'recurring_page.dart';
import 'sales_page.dart';

class MorePage extends StatelessWidget {
  final bool loggedIn;
  final bool syncing;
  final String syncMessage;
  final VoidCallback onAccount;
  final VoidCallback onSync;
  const MorePage({
    super.key,
    required this.loggedIn,
    required this.syncing,
    required this.syncMessage,
    required this.onAccount,
    required this.onSync,
  });

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.point_of_sale_outlined),
              title: const Text('Clientes e vendas'),
              subtitle: const Text('Vendas parceladas por cliente, parcela a parcela'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SalesClientsPage())),
            ),
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Clientes e fornecedores'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ContactsPage())),
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: const Text('Despesas e receitas fixas'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecurringPage())),
            ),
          ]),
        ),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('Backup e atualização'),
              subtitle: const Text('Backup automático, compartilhar e restaurar'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupPage())),
            ),
            ListTile(
              leading: Icon(loggedIn ? Icons.account_circle : Icons.login),
              title: Text(loggedIn ? 'Sair da conta' : 'Entrar ou criar conta'),
              subtitle: Text(loggedIn ? 'Seus dados continuam neste aparelho' : 'Para sincronizar entre aparelhos'),
              onTap: onAccount,
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sincronizar agora'),
              subtitle: Text(syncing ? 'Sincronizando...' : syncMessage),
              enabled: !syncing,
              onTap: onSync,
            ),
          ]),
        ),
      ]);
}
