import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../money.dart';
import 'local_db.dart';
import 'repo.dart';

/// Lembretes locais de contas vencendo (sem servidor: funcionam offline).
///
/// Para cada conta em aberto (a pagar ou a receber) são agendados até dois
/// avisos, sempre às 9h da manhã:
///   * 1 dia antes do vencimento — "vence amanhã";
///   * no dia do vencimento — "vence hoje".
/// Conta já vencida e ainda em aberto ganha um aviso de "vencida" para a
/// manhã seguinte (reagendado a cada abertura/alteração, ou seja, cobra uma
/// vez por dia até quitar — sem encher a tela de notificação).
///
/// O reagendamento é total ([rescheduleAll]): cancela tudo e agenda de novo a
/// partir do banco. Assim, criar/editar/quitar/excluir conta, gerar contas de
/// despesas fixas e sincronizar ficam sempre consistentes, sem precisar
/// rastrear qual lembrete pertence a qual conta.
///
/// Horário "por volta das 9h": usa alarme inexato
/// ([AndroidScheduleMode.inexactAllowWhileIdle]), que não exige a permissão
/// especial de alarme exato do Android 12+ e pode atrasar alguns minutos com
/// o aparelho em repouso — suficiente para lembrete de conta.
/// Um lembrete calculado: (slot, quando avisar, título, corpo).
/// Slot distingue os avisos da mesma conta: 0 = véspera, 1 = dia, 2 = vencida.
typedef BillReminder = (int, DateTime, String, String);

/// Calcula os lembretes futuros de uma conta em aberto (função pura, testável).
List<BillReminder> billReminders(DbRow bill, DateTime now) {
  final today = dateOnly(now);
  final dueDay = dateOnly(DateTime.parse(bill['due_date'] as String));
  final payable = bill['kind'] == 'payable';
  final description = bill['description'] as String;
  final amount = formatCents(bill['amount_cents'] as int);
  final verb = payable ? 'pagar' : 'receber';
  final dateFmt = DateFormat('dd/MM/yyyy');

  final reminders = <BillReminder>[];
  if (dueDay.isBefore(today)) {
    final days = today.difference(dueDay).inDays;
    reminders.add((
      2,
      DateTime(today.year, today.month, today.day + 1, 9),
      'Conta vencida: $description',
      'Venceu em ${dateFmt.format(dueDay)} '
          '(${days == 1 ? 'ontem' : 'há $days dias'}). '
          'Valor a $verb: $amount.',
    ));
  } else {
    reminders.add((
      0,
      DateTime(dueDay.year, dueDay.month, dueDay.day - 1, 9),
      payable ? 'Conta vence amanhã' : 'Recebimento amanhã',
      '$description — $amount a $verb, '
          'vencimento em ${dateFmt.format(dueDay)}.',
    ));
    reminders.add((
      1,
      DateTime(dueDay.year, dueDay.month, dueDay.day, 9),
      payable ? 'Conta vence hoje' : 'Recebimento hoje',
      '$description — $amount a $verb hoje (${dateFmt.format(dueDay)}).',
    ));
  }
  return reminders.where((r) => r.$2.isAfter(now)).toList();
}

class NotificationsService {
  NotificationsService._();
  static final NotificationsService instance = NotificationsService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static const _storage = FlutterSecureStorage();
  static const _askedKey = 'notif_permission_asked';

  bool _initialized = false;
  bool _rescheduling = false;
  bool _rescheduleAgain = false;

  static const _channelId = 'contas_vencendo';
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Contas vencendo',
      channelDescription: 'Lembretes de contas a pagar e a receber vencendo',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    ),
  );

  /// Prepara o plugin e o fuso. Chamar uma vez, na abertura do app.
  Future<void> init() async {
    if (_initialized) return;
    tzdata.initializeTimeZones();
    // O Brasil não tem mais horário de verão; America/Sao_Paulo cobre o
    // horário de Brasília/Fortaleza (-03) o ano todo.
    tz.setLocalLocation(tz.getLocation('America/Sao_Paulo'));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _initialized = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  /// As notificações estão liberadas no aparelho? (Android 13+ pede permissão.)
  Future<bool> isEnabled() async {
    try {
      return await _android?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Já mostramos o convite amigável de permissão alguma vez?
  Future<bool> permissionAlreadyAsked() async =>
      (await _storage.read(key: _askedKey)) != null;

  /// Pede a permissão do sistema (Android 13+) e lembra que já pedimos,
  /// para o convite não aparecer toda vez que o app abre.
  Future<bool> requestPermission() async {
    await _storage.write(key: _askedKey, value: '1');
    try {
      return await _android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Marca o convite como visto sem pedir a permissão (usuário disse "agora não").
  Future<void> markPermissionAsked() =>
      _storage.write(key: _askedKey, value: '1');

  /// ID estável por conta+tipo de aviso (o Android exige int de 32 bits).
  int _idFor(String billId, int slot) {
    var hash = 0x811c9dc5; // FNV-1a
    final s = '$billId:$slot';
    for (final c in s.codeUnits) {
      hash = ((hash ^ c) * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  /// Cancela todos os lembretes e agenda de novo a partir das contas em aberto.
  /// Seguro chamar muitas vezes seguidas: chamadas simultâneas são agrupadas.
  Future<void> rescheduleAll({DateTime? now}) async {
    if (!_initialized) await init();
    if (_rescheduling) {
      _rescheduleAgain = true;
      return;
    }
    _rescheduling = true;
    try {
      do {
        _rescheduleAgain = false;
        await _rescheduleOnce(now ?? DateTime.now());
      } while (_rescheduleAgain);
    } catch (e) {
      // Lembrete é acessório: nunca pode travar o app.
      debugPrint('Notificações: falha ao reagendar ($e)');
    } finally {
      _rescheduling = false;
    }
  }

  Future<void> _rescheduleOnce(DateTime now) async {
    await _plugin.cancelAllPendingNotifications();

    final db = await LocalDb.instance.database;
    // Limite de segurança: o Android aceita ~500 alarmes pendentes por app.
    // Agenda as 100 contas abertas mais próximas do vencimento (até 2 avisos
    // cada); as demais entram quando as primeiras forem quitadas.
    final bills = await db.query(
      LocalDb.bills,
      where: "deleted = 0 AND status = 'open'",
      orderBy: 'due_date ASC',
      limit: 100,
    );

    for (final bill in bills) {
      for (final (slot, scheduledFor, title, body) in billReminders(bill, now)) {
        await _plugin.zonedSchedule(
          id: _idFor(bill['client_id'] as String, slot),
          title: title,
          body: body,
          scheduledDate: tz.TZDateTime.from(scheduledFor, tz.local),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: bill['client_id'] as String,
        );
      }
    }
  }
}
