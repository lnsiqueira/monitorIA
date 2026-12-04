import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'fotos.dart';
import 'tema.dart';

const _todos = '__todos__';

/// Tela de alertas no estilo WhatsApp Web: conversas à esquerda, mensagens (entradas) à direita.
class AlertasPage extends StatefulWidget {
  final MonitorStore store;
  const AlertasPage({super.key, required this.store});

  @override
  State<AlertasPage> createState() => _AlertasPageState();
}

class _Conversa {
  final String chave;
  final String titulo;
  final int? pessoaId;
  final List<Evento> eventos;
  _Conversa(this.chave, this.titulo, this.pessoaId, this.eventos);
  Evento? get ultimo => eventos.isEmpty ? null : eventos.first;
  int get naoLidos => eventos.where((e) => !e.visto).length;
  bool get desconhecido => chave == 'Desconhecido';
}

class _AlertasPageState extends State<AlertasPage> {
  String _selecionada = _todos;
  String _busca = '';
  bool _abriu = false; // no celular: lista de conversas ou o chat aberto

  MonitorStore get store => widget.store;

  List<_Conversa> _conversas() {
    final porPessoa = <String, List<Evento>>{};
    for (final e in store.eventos) {
      porPessoa.putIfAbsent(e.pessoaNome, () => []).add(e);
    }
    final lista =
        porPessoa.entries
            .map(
              (kv) => _Conversa(
                kv.key,
                kv.key,
                kv.value.firstWhere((e) => e.pessoaId != null, orElse: () => kv.value.first).pessoaId,
                kv.value,
              ),
            )
            .where((c) => _busca.isEmpty || c.titulo.toLowerCase().contains(_busca.toLowerCase()))
            .toList()
          ..sort((a, b) => b.ultimo!.dataHora.compareTo(a.ultimo!.dataHora));
    return [_Conversa(_todos, 'Todas as entradas', null, store.eventos), ...lista];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final conversas = _conversas();
        final atual = conversas.firstWhere((c) => c.chave == _selecionada, orElse: () => conversas.first);
        if (ehCelular(context)) {
          if (!_abriu) return _listaConversas(conversas);
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (pop, _) {
              if (!pop) setState(() => _abriu = false);
            },
            child: _Chat(
              key: ValueKey(atual.chave),
              conversa: atual,
              store: store,
              aoVoltar: () => setState(() => _abriu = false),
            ),
          );
        }
        return Row(
          children: [
            SizedBox(width: 380, child: _listaConversas(conversas)),
            const VerticalDivider(width: 1),
            Expanded(
              child: _Chat(key: ValueKey(atual.chave), conversa: atual, store: store),
            ),
          ],
        );
      },
    );
  }

  Widget _listaConversas(List<_Conversa> conversas) {
    return Container(
      color: Colors.white,
      child: Column(
        children: [
          _StatusBar(store: store),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: TextField(
              onChanged: (v) => setState(() => _busca = v),
              decoration: InputDecoration(
                hintText: 'Pesquisar pessoa',
                prefixIcon: const Icon(Icons.search, size: 20),
                filled: true,
                fillColor: Cores.fundo,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: store.eventos.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Nenhuma entrada registrada ainda.\nAs entradas aparecem aqui em tempo real.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Cores.textoSec),
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: conversas.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
                    itemBuilder: (_, i) => _itemConversa(conversas[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _itemConversa(_Conversa c) {
    final u = c.ultimo;
    final sel = c.chave == _selecionada;
    return Material(
      color: sel ? Cores.selecionado : Colors.white,
      child: ListTile(
        onTap: () => setState(() {
          _selecionada = c.chave;
          _abriu = true;
        }),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Avatar(conversaTodos: c.chave == _todos, desconhecido: c.desconhecido, pessoaId: c.pessoaId),
        title: Text(
          c.titulo,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        subtitle: u == null
            ? null
            : Row(
                children: [
                  if (u.visto) const Icon(Icons.done_all, size: 16, color: Cores.lido),
                  if (u.visto) const SizedBox(width: 3),
                  Expanded(
                    child: Text(
                      c.chave == _todos ? '${u.pessoaNome} entrou em ${u.local}' : 'Entrou em ${u.local}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Cores.textoSec),
                    ),
                  ),
                ],
              ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (u != null)
              Text(
                _horaCurta(u.dataHora),
                style: TextStyle(fontSize: 12, color: c.naoLidos > 0 ? Cores.verdeClaro : Cores.textoSec),
              ),
            const SizedBox(height: 4),
            if (c.naoLidos > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: c.desconhecido ? Cores.alerta : Cores.verdeClaro,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text('${c.naoLidos}', style: const TextStyle(color: Colors.white, fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }
}

String _horaCurta(DateTime d) {
  final hoje = DateTime.now();
  if (d.year == hoje.year && d.month == hoje.month && d.day == hoje.day) return DateFormat.Hm().format(d);
  final ontem = hoje.subtract(const Duration(days: 1));
  if (d.year == ontem.year && d.month == ontem.month && d.day == ontem.day) return 'Ontem';
  return DateFormat('dd/MM/yyyy').format(d);
}

class Avatar extends StatelessWidget {
  final bool conversaTodos;
  final bool desconhecido;
  final int? pessoaId;
  final double raio;
  const Avatar({super.key, this.conversaTodos = false, this.desconhecido = false, this.pessoaId, this.raio = 24});

  @override
  Widget build(BuildContext context) {
    if (conversaTodos) {
      return CircleAvatar(
        radius: raio,
        backgroundColor: Cores.verde,
        child: const Icon(Icons.videocam, color: Colors.white),
      );
    }
    if (desconhecido || pessoaId == null) {
      return CircleAvatar(
        radius: raio,
        backgroundColor: Cores.alerta.withValues(alpha: 0.15),
        child: const Icon(Icons.person_off, color: Cores.alerta),
      );
    }
    return CircleAvatar(
      radius: raio,
      backgroundColor: const Color(0xFFDFE5E7),
      child: ClipOval(
        child: FotoFirestore.pessoa(
          pessoaId!,
          largura: raio * 2,
          altura: raio * 2,
          semFoto: const Icon(Icons.person, color: Colors.white),
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  final MonitorStore store;
  const _StatusBar({required this.store});

  @override
  Widget build(BuildContext context) {
    final st = store.status;
    final online = store.conectado && st['online'] == true;
    final texto = !store.conectado
        ? 'Sem conexão com a API — reconectando…'
        : online
        ? 'Monitorando · ${st['camera']} · ${st['local']}'
        : 'Monitor ${st['estado'] ?? 'parado'} · ${st['camera'] ?? ''}';
    return Container(
      height: 60,
      color: Cores.fundo,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(shape: BoxShape.circle, color: online ? Cores.verdeClaro : Cores.alerta),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(texto, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          ),
          IconButton(tooltip: 'Recarregar', onPressed: store.recarregar, icon: const Icon(Icons.refresh)),
        ],
      ),
    );
  }
}

class _Chat extends StatefulWidget {
  final _Conversa conversa;
  final MonitorStore store;
  final VoidCallback? aoVoltar;
  const _Chat({super.key, required this.conversa, required this.store, this.aoVoltar});

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  @override
  void initState() {
    super.initState();
    _marcar();
  }

  @override
  void didUpdateWidget(covariant _Chat old) {
    super.didUpdateWidget(old);
    _marcar(); // chegou mensagem nova com a conversa aberta: conta como vista
  }

  void _marcar() {
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.store.marcarVistos(widget.conversa.eventos));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conversa;
    final todos = c.chave == _todos;
    return Column(
      children: [
        Container(
          height: 60,
          color: Cores.fundo,
          padding: EdgeInsets.only(left: widget.aoVoltar == null ? 16 : 4, right: 16),
          child: Row(
            children: [
              if (widget.aoVoltar != null) IconButton(onPressed: widget.aoVoltar, icon: const Icon(Icons.arrow_back)),
              Avatar(conversaTodos: todos, desconhecido: c.desconhecido, pessoaId: c.pessoaId, raio: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                    ),
                    Text(
                      '${c.eventos.length} entrada(s) registrada(s)',
                      style: const TextStyle(fontSize: 12, color: Cores.textoSec),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: Cores.chatFundo,
            child: c.eventos.isEmpty
                ? const Center(child: Text('Sem entradas.'))
                : ListView.builder(
                    reverse: true, // mais recente embaixo, como num chat
                    padding: EdgeInsets.symmetric(horizontal: ehCelular(context) ? 10 : 48, vertical: 16),
                    itemCount: c.eventos.length,
                    itemBuilder: (_, i) {
                      final e = c.eventos[i];
                      final anterior = i + 1 < c.eventos.length ? c.eventos[i + 1] : null;
                      final novoDia = anterior == null || !DateUtils.isSameDay(anterior.dataHora, e.dataHora);
                      return Column(
                        children: [
                          if (novoDia) _SeparadorDia(e.dataHora),
                          _Balao(evento: e, mostrarNome: todos),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _SeparadorDia extends StatelessWidget {
  final DateTime dia;
  const _SeparadorDia(this.dia);

  @override
  Widget build(BuildContext context) {
    final hoje = DateTime.now();
    final texto = DateUtils.isSameDay(dia, hoje)
        ? 'HOJE'
        : DateUtils.isSameDay(dia, hoje.subtract(const Duration(days: 1)))
        ? 'ONTEM'
        : DateFormat("d 'de' MMMM 'de' y", 'pt_BR').format(dia).toUpperCase();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))],
        ),
        child: Text(texto, style: const TextStyle(fontSize: 12, color: Cores.textoSec)),
      ),
    );
  }
}

class _Balao extends StatelessWidget {
  final Evento evento;
  final bool mostrarNome;
  const _Balao({required this.evento, required this.mostrarNome});

  @override
  Widget build(BuildContext context) {
    final e = evento;
    final larg = (MediaQuery.sizeOf(context).width - 40).clamp(200.0, 372.0); // cabe no celular
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: e.conhecido ? Cores.balao : Cores.balaoAlerta,
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 1, offset: Offset(0, 1))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => abrirFoto(context, e),
              child: MouseRegion(
                cursor: SystemMouseCursors.zoomIn,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: FotoFirestore.evento(
                    e.id,
                    largura: larg,
                    altura: larg * 210 / 372,
                    semFoto: Container(
                      width: larg,
                      height: 80,
                      color: Colors.black12,
                      alignment: Alignment.center,
                      child: const Text('Foto indisponível', style: TextStyle(color: Cores.textoSec)),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.conhecido ? '✅ ${e.pessoaNome} entrou em ${e.local}' : '🚨 Pessoa desconhecida em ${e.local}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: e.conhecido ? Colors.black87 : Cores.alerta,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '📷 ${e.camera}${e.similaridade != null && e.conhecido ? ' · confiança ${(e.similaridade! * 100).round()}%' : ''} · #${e.id}',
                    style: const TextStyle(fontSize: 12.5, color: Cores.textoSec),
                  ),
                  if (e.visto)
                    Text(
                      'Visto por ${e.visualizadoPor} às ${e.visualizadoEm!.substring(11, 16)}',
                      style: const TextStyle(fontSize: 11.5, color: Cores.textoSec, fontStyle: FontStyle.italic),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        DateFormat.Hm().format(e.dataHora),
                        style: const TextStyle(fontSize: 11, color: Cores.textoSec),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        e.visto ? Icons.done_all : Icons.done,
                        size: 16,
                        color: e.visto ? Cores.lido : Cores.textoSec,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void abrirFoto(BuildContext context, Evento e) {
  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(32),
      child: Stack(
        children: [
          InteractiveViewer(
            child: Center(child: FotoFirestore.evento(e.id, fit: BoxFit.contain)),
          ),
          Positioned(
            left: 16,
            bottom: 16,
            child: Container(
              padding: const EdgeInsets.all(8),
              color: Colors.black54,
              child: Text(
                '${e.pessoaNome} · ${e.local} · ${DateFormat('dd/MM/yyyy HH:mm:ss').format(e.dataHora)} · evento #${e.id}',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: IconButton(
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );
}
