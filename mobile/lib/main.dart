import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data/auth_service.dart';
import 'data/backup_service.dart';
import 'data/update_service.dart';
import 'data/local_db.dart';
import 'data/notifications.dart';
import 'data/repo.dart';
import 'data/sync_service.dart';
import 'ui/all_sales_page.dart';
import 'ui/cash_page.dart';
import 'ui/home_page.dart';
import 'ui/login_page.dart';
import 'ui/more_page.dart';
import 'ui/products_page.dart';
import 'ui/sales_page.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  Intl.defaultLocale = 'pt_BR';
  runApp(const CaixaFacilApp());
}

class CaixaFacilApp extends StatelessWidget {
  const CaixaFacilApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Caixa Fácil',
    debugShowCheckedModeBanner: false,
    locale: const Locale('pt', 'BR'),
    supportedLocales: const [Locale('pt', 'BR')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF168A57)),
    ),
    home: const HomeShell(),
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _titles = ['Início', 'Clientes', 'Vendas', 'Produtos', 'Caixa'];
  static const _subtitles = [
    'visão geral do negócio',
    'fichas e parcelamentos',
    'todas as vendas registradas',
    'estoque e preços',
    'entradas e saídas',
  ];
  int index = 0;
  bool loggedIn = false;
  String? accountLabel;
  bool syncing = false;
  String syncMessage = 'Seus dados ficam salvos neste aparelho.';

  Timer? _notifDebounce;

  @override
  void initState() {
    super.initState();
    // Qualquer gravação (criar/editar/quitar/excluir conta, gerar fixas,
    // sincronizar) reagenda os lembretes de vencimento, agrupando rajadas.
    Repo.instance.changes.addListener(_scheduleNotifications);
    Repo.instance.changes.addListener(
      BackupService.instance.scheduleAutoBackup,
    );
    _start();
  }

  @override
  void dispose() {
    Repo.instance.changes.removeListener(_scheduleNotifications);
    Repo.instance.changes.removeListener(
      BackupService.instance.scheduleAutoBackup,
    );
    _notifDebounce?.cancel();
    super.dispose();
  }

  void _scheduleNotifications() {
    _notifDebounce?.cancel();
    _notifDebounce = Timer(
      const Duration(milliseconds: 600),
      () => NotificationsService.instance.rescheduleAll(),
    );
  }

  Future<void> _start() async {
    await NotificationsService.instance.init();
    await _checkLogin();
    // Gera as contas das despesas fixas (funciona offline).
    await Repo.instance.generateRecurringBills();
    // Lembretes de contas vencendo (funcionam offline, sem servidor).
    await NotificationsService.instance.rescheduleAll();
    if (loggedIn) await _sync(quiet: true);
    // Backup automático (se o último tiver mais de um dia) e aviso de
    // atualização nova no GitHub — nenhum dos dois trava o app offline.
    await BackupService.instance.maybeAutoBackupOnStart();
    await _maybeAskNotificationPermission();
    await _checkForUpdate();
  }

  /// Na primeira abertura, explica e pede a permissão de notificação
  /// (Android 13+). Se a pessoa recusar, não pergunta de novo.
  Future<void> _maybeAskNotificationPermission() async {
    final service = NotificationsService.instance;
    if (await service.isEnabled() || await service.permissionAlreadyAsked()) {
      return;
    }
    if (!mounted) return;
    final accept = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lembretes de vencimento'),
        content: const Text(
          'Quer que o Caixa Fácil te avise quando uma conta estiver '
          'vencendo? O aviso chega um dia antes e no dia do vencimento, '
          'de manhã, mesmo com o app fechado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Agora não'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ativar lembretes'),
          ),
        ],
      ),
    );
    if (accept == true) {
      final granted = await service.requestPermission();
      if (granted) await service.rescheduleAll();
    } else {
      await service.markPermissionAsked();
    }
  }

  /// Se houver versão nova no GitHub, avisa com botão para baixar o APK.
  /// Não baixa nem instala sozinho; sem internet, fica em silêncio.
  Future<void> _checkForUpdate() async {
    final update = await UpdateService.checkForUpdate();
    if (update == null || !mounted) return;
    final download = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Atualização disponível'),
        content: Text(
          'Saiu a versão ${update.version} do Caixa Fácil. '
          'Seus dados ficam salvos neste aparelho ao atualizar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Depois'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Baixar atualização'),
          ),
        ],
      ),
    );
    if (download == true) {
      await launchUrl(
        Uri.parse(update.downloadUrl),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  Future<void> _checkLogin() async {
    final value = await AuthService.instance.isLoggedIn();
    String? label;
    if (value) {
      label = (await AuthService.instance.refreshAccountInfo()).label;
    }
    if (mounted) {
      setState(() {
        loggedIn = value;
        accountLabel = label;
      });
    }
  }

  Future<void> _sync({bool quiet = false}) async {
    if (syncing) return;
    setState(() => syncing = true);
    final message = await SyncService().syncAll();
    // Dados novos de outro aparelho podem trazer despesas fixas: gera as contas delas.
    await Repo.instance.generateRecurringBills();
    Repo.instance.notify();
    await _checkLogin();
    if (!mounted) return;
    setState(() {
      syncMessage = message;
      syncing = false;
    });
    if (!quiet) showMessage(context, message);
  }

  Future<void> _account() async {
    if (!loggedIn) {
      final ok = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
      if (ok == true) {
        await _checkLogin();
        await _sync();
      }
      return;
    }
    if (!await confirm(
      context,
      'Sair da conta?',
      'Os dados continuam salvos neste aparelho.',
      action: 'Sair',
    )) {
      return;
    }
    await AuthService.instance.logout();
    await LocalDb.instance.resetPullCursors();
    if (mounted)
      setState(() {
        loggedIn = false;
        accountLabel = null;
        syncMessage = 'Você saiu da conta.';
      });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _titles[index],
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          Text(
            _subtitles[index],
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
          ),
        ],
      ),
      actions: [
        IconButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Mais')),
                body: MorePage(
                  loggedIn: loggedIn,
                  accountLabel: accountLabel,
                  syncing: syncing,
                  syncMessage: syncMessage,
                  onAccount: _account,
                  onSync: _sync,
                ),
              ),
            ),
          ),
          tooltip: 'Mais opções',
          icon: const Icon(Icons.more_horiz),
        ),
        IconButton(
          onPressed: _account,
          tooltip: loggedIn ? 'Sair da conta' : 'Entrar',
          icon: Icon(loggedIn ? Icons.account_circle : Icons.login),
        ),
        IconButton(
          onPressed: syncing ? null : _sync,
          tooltip: 'Sincronizar',
          icon: syncing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.sync),
        ),
      ],
    ),
    body: IndexedStack(
      index: index,
      children: [
        HomePage(
          onNavigate: (i) => setState(() => index = i),
          syncMessage: syncing ? 'Sincronizando...' : syncMessage,
        ),
        const SalesClientsPage(embedded: true),
        const AllSalesPage(embedded: true),
        const ProductsPage(embedded: true),
        const CashPage(embedded: true),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (i) => setState(() => index = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Início',
        ),
        NavigationDestination(
          icon: Icon(Icons.people_outline),
          selectedIcon: Icon(Icons.people),
          label: 'Clientes',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          selectedIcon: Icon(Icons.receipt_long),
          label: 'Vendas',
        ),
        NavigationDestination(
          icon: Icon(Icons.inventory_2_outlined),
          selectedIcon: Icon(Icons.inventory_2),
          label: 'Produtos',
        ),
        NavigationDestination(
          icon: Icon(Icons.account_balance_wallet_outlined),
          selectedIcon: Icon(Icons.account_balance_wallet),
          label: 'Caixa',
        ),
      ],
    ),
  );
}
