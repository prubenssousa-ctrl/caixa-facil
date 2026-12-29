import 'package:flutter/material.dart';
import 'all_sales_page.dart';
import 'backup_page.dart';
import 'bills_page.dart';
import 'cash_page.dart';
import 'collection_page.dart';
import 'contacts_page.dart';
import 'note_scans.dart';
import 'products_page.dart';
import 'recurring_page.dart';
import 'reports_page.dart';
import 'sales_page.dart';
import 'transactions_page.dart';

Widget _titled(String title, Widget body) => Scaffold(
  appBar: AppBar(title: Text(title)),
  body: body,
);

class MorePage extends StatelessWidget {
  final bool loggedIn;
  final String? accountLabel;
  final bool syncing;
  final String syncMessage;
  final VoidCallback onAccount;
  final VoidCallback onSync;
  const MorePage({
    super.key,
    required this.loggedIn,
    this.accountLabel,
    required this.syncing,
    required this.syncMessage,
    required this.onAccount,
    required this.onSync,
  });

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('Digitalizar nota de venda'),
              subtitle: const Text(
                'Lê a nota do cliente e lança cliente, venda e parcelas',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => startNoteScan(context),
            ),
            ListTile(
              leading: const Icon(Icons.schedule),
              title: const Text('Fila de cobrança do dia'),
              subtitle: const Text(
                'Parcelas vencidas e vencendo hoje, com WhatsApp',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CollectionPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.point_of_sale_outlined),
              title: const Text('Clientes e vendas'),
              subtitle: const Text(
                'Vendas parceladas por cliente, parcela a parcela',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SalesClientsPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('Todas as vendas'),
              subtitle: const Text('Pendentes, atrasadas e quitadas'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AllSalesPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('Produtos e estoque'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProductsPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: const Text('Caixa'),
              subtitle: const Text('Entradas, saídas e movimentações'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CashPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.event_note_outlined),
              title: const Text('Contas a pagar e receber'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => _titled('Contas', const BillsPage()),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.swap_vert),
              title: const Text('Lançamentos'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      _titled('Lançamentos', const TransactionsPage()),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bar_chart),
              title: const Text('Relatórios'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => _titled('Relatórios', const ReportsPage()),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Clientes e fornecedores'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ContactsPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: const Text('Despesas e receitas fixas'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const RecurringPage()),
              ),
            ),
          ],
        ),
      ),
      Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('Backup e atualização'),
              subtitle: const Text(
                'Backup automático, compartilhar e restaurar',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const BackupPage()),
              ),
            ),
            ListTile(
              leading: Icon(loggedIn ? Icons.account_circle : Icons.login),
              title: Text(loggedIn ? 'Sair da conta' : 'Entrar ou criar conta'),
              subtitle: Text(
                loggedIn
                    ? '${accountLabel ?? 'Conta logada'}\nConfira se os dois aparelhos estão na mesma conta'
                    : 'Para sincronizar entre aparelhos',
              ),
              isThreeLine: loggedIn,
              onTap: onAccount,
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sincronizar agora'),
              subtitle: Text(syncing ? 'Sincronizando...' : syncMessage),
              enabled: !syncing,
              onTap: onSync,
            ),
          ],
        ),
      ),
    ],
  );
}
