import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'tema.dart';

/// Login com e-mail e senha (Firebase Authentication). Usuários são criados no console do Firebase.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _senha = TextEditingController();
  bool _entrando = false;
  bool _verSenha = false;
  String? _erro;

  Future<void> _entrar() async {
    setState(() {
      _entrando = true;
      _erro = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: _email.text.trim(), password: _senha.text);
    } on FirebaseAuthException catch (e) {
      setState(() => _erro = switch (e.code) {
            'invalid-credential' || 'wrong-password' || 'user-not-found' => 'E-mail ou senha incorretos.',
            'invalid-email' => 'E-mail inválido.',
            'too-many-requests' => 'Muitas tentativas. Aguarde um pouco e tente de novo.',
            'network-request-failed' => 'Sem conexão com a internet.',
            _ => 'Não foi possível entrar (${e.code}).',
          });
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  Future<void> _esqueci() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _erro = 'Digite seu e-mail para receber o link de nova senha.');
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _email.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Enviamos um link de redefinição para o seu e-mail.')));
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _erro = 'Não foi possível enviar (${e.code}).');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF00463A), Cores.verde, Color(0xFF0B1220)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Card(
                elevation: 12,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: AutofillGroup(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Icon(Icons.shield_moon_outlined, color: Cores.verde, size: 48),
                      const SizedBox(height: 12),
                      const Text('MonitorIA',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                      const Text('Monitoramento de estoques com reconhecimento facial',
                          textAlign: TextAlign.center, style: TextStyle(color: Cores.textoSec)),
                      const SizedBox(height: 28),
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                            labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline), border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _senha,
                        obscureText: !_verSenha,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _entrar(),
                        decoration: InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _verSenha = !_verSenha),
                            icon: Icon(_verSenha ? Icons.visibility_off : Icons.visibility),
                          ),
                        ),
                      ),
                      if (_erro != null) ...[
                        const SizedBox(height: 12),
                        Text(_erro!, style: const TextStyle(color: Cores.alerta)),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: Cores.verde, padding: const EdgeInsets.symmetric(vertical: 16)),
                        onPressed: _entrando ? null : _entrar,
                        child: _entrando
                            ? const SizedBox(
                                width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('Entrar', style: TextStyle(fontSize: 16)),
                      ),
                      TextButton(onPressed: _esqueci, child: const Text('Esqueci minha senha')),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
