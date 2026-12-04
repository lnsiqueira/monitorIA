import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'firebase_options.dart';
import 'fotos.dart';
import 'login.dart';
import 'auditoria.dart';
import 'estoque3d/estoques_page.dart';
import 'alertas.dart';
import 'logo.dart';
import 'tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(MonitorApp(store: MonitorStore()));
}

class MonitorApp extends StatelessWidget {
  final MonitorStore store;
  const MonitorApp({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MonitorIA',
      debugShowCheckedModeBanner: false,
      theme: temaClaro(),
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          if (snap.data == null) {
            store.parar();
            return const LoginPage();
          }
          return Shell(key: ValueKey(snap.data!.uid), store: store);
        },
      ),
    );
  }
}

class Shell extends StatefulWidget {
  final MonitorStore store;
  const Shell({super.key, required this.store});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _aba = 0;
  StreamSubscription<Evento>? _sub;

  MonitorStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    store.addListener(_aoMudar);
    _sub = store.novosEventos.listen(_notificar);
    store.iniciar();
  }

  @override
  void dispose() {
    store.removeListener(_aoMudar);
    _sub?.cancel();
    store.parar();
    super.dispose();
  }

  void _aoMudar() {
    final n = store.naoLidos;
    SystemChrome.setApplicationSwitcherDescription(
      ApplicationSwitcherDescription(label: n > 0 ? '($n) MonitorIA' : 'MonitorIA', primaryColor: 0xFF008069),
    );
  }

  void _notificar(Evento e) {
    if (!mounted) return;
    final cor = e.conhecido ? Cores.verde : Cores.alerta;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: ehCelular(context) ? null : 420,
          duration: const Duration(seconds: 6),
          backgroundColor: Colors.white,
          content: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: FotoFirestore.evento(e.id, largura: 64, altura: 48),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      e.conhecido ? 'Entrada: ${e.pessoaNome}' : 'Pessoa desconhecida!',
                      style: TextStyle(color: cor, fontWeight: FontWeight.bold),
                    ),
                    Text('${e.local} · ${e.camera}', style: const TextStyle(color: Colors.black87)),
                  ],
                ),
              ),
            ],
          ),
          action: SnackBarAction(label: 'VER', textColor: Cores.verde, onPressed: () => setState(() => _aba = 0)),
        ),
      );
  }

  Widget _menuUsuario() => PopupMenuButton<String>(
    tooltip: store.operador,
    onSelected: (_) => FirebaseAuth.instance.signOut(),
    itemBuilder: (_) => [
      PopupMenuItem(enabled: false, child: Text(store.operador)),
      const PopupMenuItem(
        value: 'sair',
        child: Row(children: [Icon(Icons.logout, size: 18), SizedBox(width: 8), Text('Sair')]),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        enabled: false,
        height: 32,
        child: FutureBuilder<String>(
          future: versaoApp,
          builder: (_, s) =>
              Text('MonitorIA ${s.data ?? ''}', style: const TextStyle(fontSize: 12, color: Cores.textoSec)),
        ),
      ),
    ],
    child: CircleAvatar(
      backgroundColor: Cores.verde,
      child: Text(
        store.operador.isEmpty ? '?' : store.operador[0].toUpperCase(),
        style: const TextStyle(color: Colors.white),
      ),
    ),
  );

  Widget _badgeAlertas(Widget icone) => Badge(
    isLabelVisible: store.naoLidos > 0,
    label: Text('${store.naoLidos}'),
    backgroundColor: Cores.verdeClaro,
    child: icone,
  );

  Widget _paginas() => IndexedStack(
    index: _aba,
    children: [
      AlertasPage(store: store),
      _aba == 1 ? EstoquesPage(store: store) : const SizedBox(), // 3D só anima quando visível
      AuditoriaPage(store: store, ativa: _aba == 2),
    ],
  );

  /// Celular: barra superior com o usuário e navegação embaixo.
  Widget _layoutCelular() => Scaffold(
    backgroundColor: Cores.fundo,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Container(
            color: Cores.verde,
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            child: Row(
              children: [
                const Logo(tamanho: 28),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'MonitorIA',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
                _menuUsuario(),
              ],
            ),
          ),
          Expanded(child: _paginas()),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      height: 64,
      selectedIndex: _aba,
      onDestinationSelected: (i) => setState(() => _aba = i),
      destinations: [
        NavigationDestination(
          icon: _badgeAlertas(const Icon(Icons.chat_outlined)),
          selectedIcon: _badgeAlertas(const Icon(Icons.chat)),
          label: 'Alertas',
        ),
        const NavigationDestination(
          icon: Icon(Icons.view_in_ar_outlined),
          selectedIcon: Icon(Icons.view_in_ar),
          label: 'Estoques 3D',
        ),
        const NavigationDestination(
          icon: Icon(Icons.fact_check_outlined),
          selectedIcon: Icon(Icons.fact_check),
          label: 'Auditoria',
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => ehCelular(context)
          ? _layoutCelular()
          : Scaffold(
              backgroundColor: Cores.fundo,
              body: Column(
                children: [
                  Container(height: 6, color: Cores.verde),
                  Expanded(
                    child: Row(
                      children: [
                        NavigationRail(
                          backgroundColor: Cores.lateral,
                          selectedIndex: _aba,
                          onDestinationSelected: (i) => setState(() => _aba = i),
                          labelType: NavigationRailLabelType.all,
                          leading: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: const Logo(tamanho: 40),
                          ),
                          trailing: Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(padding: const EdgeInsets.only(bottom: 16), child: _menuUsuario()),
                            ),
                          ),
                          destinations: [
                            NavigationRailDestination(
                              icon: _badgeAlertas(const Icon(Icons.chat_outlined)),
                              selectedIcon: const Icon(Icons.chat),
                              label: const Text('Alertas'),
                            ),
                            const NavigationRailDestination(
                              icon: Icon(Icons.view_in_ar_outlined),
                              selectedIcon: Icon(Icons.view_in_ar),
                              label: Text('Estoques 3D'),
                            ),
                            const NavigationRailDestination(
                              icon: Icon(Icons.fact_check_outlined),
                              selectedIcon: Icon(Icons.fact_check),
                              label: Text('Auditoria'),
                            ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: _paginas()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
