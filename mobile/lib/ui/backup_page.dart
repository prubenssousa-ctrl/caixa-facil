import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../data/backup.dart';
import '../data/backup_service.dart';
import '../data/update_service.dart';
import 'widgets.dart';

/// Tela de backup: último backup, fazer agora, compartilhar e restaurar.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  DateTime? _lastAt;
  File? _lastFile;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = BackupService.instance;
    final lastAt = await service.lastBackupAt();
    final lastFile = await service.lastBackupFile();
    if (!mounted) return;
    setState(() {
      _lastAt = lastAt;
      _lastFile = lastFile;
    });
  }

  Future<void> _createNow() async {
    setState(() => _busy = true);
    try {
      await BackupService.instance.createBackup();
      await _load();
      if (mounted) showMessage(context, 'Backup feito. Seus dados estão salvos.');
    } catch (_) {
      if (mounted) showMessage(context, 'Não foi possível fazer o backup agora.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    var file = _lastFile;
    file ??= await BackupService.instance.createBackup();
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'application/json')],
      subject: 'Backup do Caixa Fácil',
      text: 'Backup do Caixa Fácil (clientes, vendas, parcelas e caixa). '
          'Guarde este arquivo em lugar seguro.',
    ));
    await _load();
  }

  Future<void> _restore() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Escolha o arquivo de backup',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked.isEmpty) return;
    final path = picked.first.path;
    if (path == null) return;

    BackupData backup;
    try {
      final text = await File(path).readAsString(encoding: utf8);
      backup = BackupData.decode(text);
    } on FormatException catch (e) {
      if (mounted) showMessage(context, e.message);
      return;
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Não foi possível ler esse arquivo de backup.');
      }
      return;
    }

    if (!mounted) return;
    final date = DateFormat('dd/MM/yyyy HH:mm').format(backup.createdAt);
    final ok = await confirm(
      context,
      'Restaurar este backup?',
      'Backup de $date, com ${backup.totalRecords} registros '
          '(clientes, vendas, parcelas, contas e lançamentos).\n\n'
          'Os dados atuais deste aparelho serão substituídos pelos do '
          'backup. Antes, o app guarda um backup de segurança do estado '
          'atual, para dar para voltar atrás.',
      action: 'Restaurar',
    );
    if (!ok) return;

    setState(() => _busy = true);
    try {
      await BackupService.instance.restore(backup);
      await _load();
      if (mounted) {
        showMessage(context, 'Backup restaurado. Confira clientes e vendas.');
      }
    } catch (_) {
      if (mounted) {
        showMessage(context,
            'Não foi possível restaurar. Seus dados atuais não foram alterados.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lastAt = _lastAt;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup e atualização')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.backup_outlined),
                const SizedBox(width: 10),
                Text('Backup dos dados',
                    style: Theme.of(context).textTheme.titleMedium),
              ]),
              const SizedBox(height: 10),
              Text(lastAt == null
                  ? 'Nenhum backup ainda. Toque em "Fazer backup agora".'
                  : 'Último backup: '
                      '${DateFormat('dd/MM/yyyy HH:mm').format(lastAt)}'),
              const SizedBox(height: 6),
              const Text(
                'O backup é automático: ao abrir o app (se o último tiver '
                'mais de um dia) e depois de alterações nos dados. Ele '
                'guarda clientes, vendas, parcelas, contas, lançamentos e '
                'fixas num arquivo no aparelho.',
              ),
              if (_lastFile != null) ...[
                const SizedBox(height: 6),
                Text(_lastFile!.path,
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : _createNow,
          icon: const Icon(Icons.backup),
          label: const Text('Fazer backup agora'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _share,
          icon: const Icon(Icons.share_outlined),
          label: const Text('Compartilhar backup (WhatsApp, Drive...)'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _restore,
          icon: const Icon(Icons.restore_outlined),
          label: const Text('Restaurar backup de um arquivo'),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.system_update_outlined),
            title: const Text('Atualização do app'),
            subtitle: Text(
                'Versão atual: ${UpdateService.currentVersion}. Ao abrir, o '
                'app confere se há versão nova e avisa aqui na tela inicial.'),
          ),
        ),
      ]),
    );
  }
}
