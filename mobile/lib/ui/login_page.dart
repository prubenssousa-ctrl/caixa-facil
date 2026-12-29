import 'package:flutter/material.dart';
import '../data/auth_service.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final formKey = GlobalKey<FormState>();
  final username = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final server = TextEditingController();
  bool creating = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    username.dispose();
    email.dispose();
    password.dispose();
    server.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    AuthService.instance.serverUrl().then((url) {
      if (mounted) server.text = url;
    });
  }

  Future<void> _submit() async {
    if (!formKey.currentState!.validate()) return;
    await AuthService.instance.setServerUrl(server.text);
    setState(() { busy = true; error = null; });
    try {
      if (creating) {
        await AuthService.instance.register(username.text.trim(), email.text.trim(), password.text);
      }
      await AuthService.instance.login(username.text.trim(), password.text);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Não foi possível conectar ao servidor.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(creating ? 'Criar conta' : 'Entrar')),
        body: Form(
          key: formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
                controller: username,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Usuário', border: OutlineInputBorder()),
                validator: (v) => v == null || v.trim().isEmpty ? 'Informe o usuário' : null),
            if (creating) ...[
              const SizedBox(height: 12),
              TextFormField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'E-mail', border: OutlineInputBorder()),
                  validator: (v) => v == null || !v.contains('@') ? 'Informe um e-mail válido' : null),
            ],
            const SizedBox(height: 12),
            TextFormField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha', border: OutlineInputBorder()),
                validator: (v) => v == null || v.length < 8 ? 'Mínimo de 8 caracteres' : null),
            if (error != null)
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            const SizedBox(height: 20),
            FilledButton(
                onPressed: busy ? null : _submit,
                child: Text(busy ? 'Aguarde...' : (creating ? 'Criar conta e entrar' : 'Entrar'))),
            TextButton(
                onPressed: busy ? null : () => setState(() { creating = !creating; error = null; }),
                child: Text(creating ? 'Já tenho conta' : 'Criar uma conta')),
            const SizedBox(height: 24),
            const Text('Os dois aparelhos entram com o mesmo usuário e senha '
                'para enxergar os mesmos dados da loja.'),
            const SizedBox(height: 12),
            TextFormField(
                controller: server,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                    labelText: 'Servidor (https://...)',
                    helperText: 'Endereço do servidor de sincronização',
                    border: OutlineInputBorder()),
                validator: (v) {
                  final url = (v ?? '').trim();
                  if (url.isEmpty) return 'Informe o endereço do servidor';
                  final uri = Uri.tryParse(url);
                  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
                    return 'Endereço inválido (ex.: https://caixa.exemplo.com)';
                  }
                  return null;
                }),
          ]),
        ),
      );
}
