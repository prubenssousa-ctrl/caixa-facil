import 'package:caixa_facil/data/auth_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('label mostra usuário e e-mail quando conhecidos', () {
    const info = AccountInfo(username: 'loja', email: 'loja@exemplo.com');
    expect(info.label, 'Conta: loja · loja@exemplo.com');
  });

  test('sessão antiga sem dados: label honesto, sem inventar', () {
    expect(const AccountInfo().label,
        'Conta logada (entre novamente para identificar)');
  });

  test('logout limpa usuário e e-mail guardados', () async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'a',
      'refresh_token': 'r',
      'account_username': 'loja',
      'account_email': 'loja@exemplo.com',
    });
    final auth = AuthService.instance;
    expect((await auth.accountInfo()).label, 'Conta: loja · loja@exemplo.com');
    await auth.logout();
    expect((await auth.accountInfo()).isKnown, isFalse);
    expect(await auth.isLoggedIn(), isFalse);
  });
}
