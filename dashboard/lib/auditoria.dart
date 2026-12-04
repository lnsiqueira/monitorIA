import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'alertas.dart' show abrirFoto;
import 'arquivo/salvar.dart';
import 'api.dart';
import 'tema.dart';

const tiposAuditoria = {
  'entrada_detectada': ('Entrada detectada', Icons.login, Color(0xFF1565C0)),
  'alerta_visualizado': ('Alerta visualizado', Icons.done_all, Color(0xFF2E7D32)),
  'pessoa_cadastrada': ('Pessoa cadastrada', Icons.person_add, Color(0xFF6A1B9A)),
  'pessoa_removida': ('Pessoa removida', Icons.person_remove, Color(0xFFAD1457)),
  'exportacao': ('Exportação', Icons.download, Color(0xFF5D4037)),
  'monitor_iniciado': ('Monitor iniciado', Icons.play_circle, Color(0xFF00838F)),
  'monitor_parado': ('Monitor parado', Icons.stop_circle, Color(0xFF616161)),
  'erro_camera': ('Erro de câmera', Icons.videocam_off, Color(0xFFD32F2F)),
  'retencao': ('Retenção LGPD', Icons.auto_delete, Color(0xFFEF6C00)),
};

/// Log para auditoria: entradas (com quem visualizou) e todas as ações do sistema/operadores.
class AuditoriaPage extends StatelessWidget {
  final MonitorStore store;
  final bool ativa;
  const AuditoriaPage({super.key, required this.store, required this.ativa});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Container(
        color: Colors.white,
        child: Column(children: [
          Container(
            color: Cores.fundo,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Log de auditoria', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
              SizedBox(height: 4),
              Text('Registro permanente de entradas e ações. Exporte em CSV para relatórios.',
                  style: TextStyle(color: Cores.textoSec)),
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [Tab(text: 'Entradas'), Tab(text: 'Ações do sistema')],
              ),
            ]),
          ),
          Expanded(
            child: TabBarView(children: [_TabelaEntradas(store: store, ativa: ativa), _TabelaAcoes(store: store, ativa: ativa)]),
          ),
        ]),
      ),
    );
  }
}

final _fmtData = DateFormat('yyyy-MM-dd');
final _fmtExibe = DateFormat('dd/MM/yyyy HH:mm:ss');

/// Barra de filtros comum às duas abas.
class _Filtros extends StatelessWidget {
  final DateTimeRange? periodo;
  final ValueChanged<DateTimeRange?> onPeriodo;
  final String rotuloBusca;
  final ValueChanged<String> onBusca;
  final VoidCallback onAtualizar;
  final VoidCallback onExportar;
  final Widget? extra;
  final int total;

  const _Filtros({
    required this.periodo,
    required this.onPeriodo,
    required this.rotuloBusca,
    required this.onBusca,
    required this.onAtualizar,
    required this.onExportar,
    required this.total,
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    final p = periodo;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range),
          label: Text(p == null
              ? 'Todo o período'
              : '${DateFormat('dd/MM/yy').format(p.start)} – ${DateFormat('dd/MM/yy').format(p.end)}'),
          onPressed: () async {
            final r = await showDateRangePicker(
              context: context,
              firstDate: DateTime(2024),
              lastDate: DateTime.now(),
              initialDateRange: p,
              locale: const Locale('pt', 'BR'),
            );
            if (r != null) onPeriodo(r);
          },
        ),
        if (p != null) IconButton(tooltip: 'Limpar período', onPressed: () => onPeriodo(null), icon: const Icon(Icons.clear)),
        SizedBox(
          width: 240,
          child: TextField(
            onSubmitted: onBusca,
            onChanged: (v) {
              if (v.isEmpty) onBusca(v);
            },
            decoration: InputDecoration(
              isDense: true,
              labelText: rotuloBusca,
              prefixIcon: const Icon(Icons.search, size: 20),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        ?extra,
        IconButton(tooltip: 'Atualizar', onPressed: onAtualizar, icon: const Icon(Icons.refresh)),
        FilledButton.icon(onPressed: onExportar, icon: const Icon(Icons.download), label: const Text('Exportar CSV')),
        Text('$total registro(s)', style: const TextStyle(color: Cores.textoSec)),
      ]),
    );
  }
}

Map<String, String?> _periodoQuery(DateTimeRange? p) =>
    {'inicio': p == null ? null : _fmtData.format(p.start), 'fim': p == null ? null : _fmtData.format(p.end)};

String _csvCampo(Object? v) {
  final t = v?.toString() ?? '';
  return t.contains(';') || t.contains('"') || t.contains('\n') ? '"${t.replaceAll('"', '""')}"' : t;
}

/// Gera o CSV no próprio app (separador ";" e BOM para o Excel), salva e registra na auditoria.
Future<void> _exportar(BuildContext context, String prefixo, List<String> cabecalho, List<List<Object?>> linhas,
    String descricao) async {
  final csv = StringBuffer('\uFEFF')..writeln(cabecalho.join(';'));
  for (final l in linhas) {
    csv.writeln(l.map(_csvCampo).join(';'));
  }
  final nome = '${prefixo}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.csv';
  try {
    final onde = await salvarTexto(nome, csv.toString());
    await Api.auditar('exportacao', descricao);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Arquivo salvo: $onde')));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não consegui salvar o arquivo: $e')));
    }
  }
}

// ---------------- Entradas ----------------

class _TabelaEntradas extends StatefulWidget {
  final MonitorStore store;
  final bool ativa;
  const _TabelaEntradas({required this.store, required this.ativa});

  @override
  State<_TabelaEntradas> createState() => _TabelaEntradasState();
}

class _TabelaEntradasState extends State<_TabelaEntradas> with AutomaticKeepAliveClientMixin {
  DateTimeRange? _periodo;
  String _pessoa = '';
  List<Evento> _linhas = [];
  bool _carregando = true;
  String? _erro;

  @override
  bool get wantKeepAlive => true;

  StreamSubscription<Evento>? _sub;

  @override
  void initState() {
    super.initState();
    _carregar();
    _sub = widget.store.novosEventos.listen((_) {
      if (widget.ativa) _carregar();
    });
  }

  @override
  void didUpdateWidget(covariant _TabelaEntradas old) {
    super.didUpdateWidget(old);
    if (widget.ativa && !old.ativa) _carregar(); // voltou para a aba: dados frescos
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    try {
      final q = _periodoQuery(_periodo);
      _linhas = await Api.eventos(inicio: q['inicio'], fim: q['fim'], pessoa: _pessoa, limite: 5000);
      _erro = null;
    } catch (e) {
      _erro = '$e';
    }
    if (mounted) setState(() => _carregando = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      _Filtros(
        periodo: _periodo,
        onPeriodo: (p) {
          _periodo = p;
          _carregar();
        },
        rotuloBusca: 'Pessoa (Enter)',
        onBusca: (v) {
          _pessoa = v;
          _carregar();
        },
        onAtualizar: _carregar,
        total: _linhas.length,
        onExportar: () => _exportar(
          context,
          'entradas',
          ['id', 'data_hora', 'pessoa', 'local', 'camera', 'similaridade', 'visualizado_em', 'visualizado_por'],
          [
            for (final e in _linhas)
              [e.id, _fmtExibe.format(e.dataHora), e.pessoaNome, e.local, e.camera, e.similaridade, e.visualizadoEm, e.visualizadoPor]
          ],
          'Exportou ${_linhas.length} entrada(s) em CSV',
        ),
      ),
      const Divider(height: 1),
      Expanded(
        child: _corpo(
          _carregando,
          _erro,
          _linhas.isEmpty,
          () => DataTable(
            headingRowColor: const WidgetStatePropertyAll(Cores.fundo),
            columns: const [
              DataColumn(label: Text('#'), numeric: true),
              DataColumn(label: Text('Data / hora')),
              DataColumn(label: Text('Pessoa')),
              DataColumn(label: Text('Local')),
              DataColumn(label: Text('Câmera')),
              DataColumn(label: Text('Confiança'), numeric: true),
              DataColumn(label: Text('Visualizado por')),
              DataColumn(label: Text('Foto')),
            ],
            rows: [
              for (final e in _linhas)
                DataRow(cells: [
                  DataCell(Text('${e.id}')),
                  DataCell(Text(_fmtExibe.format(e.dataHora))),
                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(e.conhecido ? Icons.verified_user : Icons.warning_amber,
                        size: 18, color: e.conhecido ? Cores.verde : Cores.alerta),
                    const SizedBox(width: 6),
                    Text(e.pessoaNome, style: TextStyle(color: e.conhecido ? null : Cores.alerta)),
                  ])),
                  DataCell(Text(e.local)),
                  DataCell(Text(e.camera)),
                  DataCell(Text(e.conhecido && e.similaridade != null ? '${(e.similaridade! * 100).round()}%' : '—')),
                  DataCell(Text(e.visto ? '${e.visualizadoPor} · ${e.visualizadoEm!.substring(0, 16)}' : 'Não visualizado',
                      style: TextStyle(color: e.visto ? null : Cores.textoSec))),
                  DataCell(IconButton(
                      tooltip: 'Ver foto', icon: const Icon(Icons.image_outlined), onPressed: () => abrirFoto(context, e))),
                ]),
            ],
          ),
        ),
      ),
    ]);
  }
}

// ---------------- Ações ----------------

class _TabelaAcoes extends StatefulWidget {
  final MonitorStore store;
  final bool ativa;
  const _TabelaAcoes({required this.store, required this.ativa});

  @override
  State<_TabelaAcoes> createState() => _TabelaAcoesState();
}

class _TabelaAcoesState extends State<_TabelaAcoes> with AutomaticKeepAliveClientMixin {
  DateTimeRange? _periodo;
  String _busca = '';
  String? _tipo;
  List<Auditoria> _linhas = [];
  bool _carregando = true;
  String? _erro;

  @override
  bool get wantKeepAlive => true;

  StreamSubscription<Evento>? _sub;

  @override
  void initState() {
    super.initState();
    _carregar();
    _sub = widget.store.novosEventos.listen((_) {
      if (widget.ativa) _carregar();
    });
  }

  @override
  void didUpdateWidget(covariant _TabelaAcoes old) {
    super.didUpdateWidget(old);
    if (widget.ativa && !old.ativa) _carregar(); // voltou para a aba: dados frescos
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    try {
      final q = _periodoQuery(_periodo);
      _linhas = await Api.auditoria(inicio: q['inicio'], fim: q['fim'], tipo: _tipo, busca: _busca);
      _erro = null;
    } catch (e) {
      _erro = '$e';
    }
    if (mounted) setState(() => _carregando = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      _Filtros(
        periodo: _periodo,
        onPeriodo: (p) {
          _periodo = p;
          _carregar();
        },
        rotuloBusca: 'Buscar na descrição (Enter)',
        onBusca: (v) {
          _busca = v;
          _carregar();
        },
        onAtualizar: _carregar,
        total: _linhas.length,
        onExportar: () => _exportar(
          context,
          'auditoria',
          ['data_hora', 'tipo', 'descricao', 'usuario', 'evento_id'],
          [for (final a in _linhas) [_fmtExibe.format(a.dataHora), a.tipo, a.descricao, a.usuario, a.eventoId]],
          'Exportou ${_linhas.length} registro(s) de auditoria em CSV',
        ),
        extra: DropdownButton<String?>(
          value: _tipo,
          hint: const Text('Todos os tipos'),
          onChanged: (v) {
            _tipo = v;
            _carregar();
          },
          items: [
            const DropdownMenuItem(value: null, child: Text('Todos os tipos')),
            for (final t in tiposAuditoria.entries) DropdownMenuItem(value: t.key, child: Text(t.value.$1)),
          ],
        ),
      ),
      const Divider(height: 1),
      Expanded(
        child: _corpo(
          _carregando,
          _erro,
          _linhas.isEmpty,
          () => DataTable(
            headingRowColor: const WidgetStatePropertyAll(Cores.fundo),
            columns: const [
              DataColumn(label: Text('#'), numeric: true),
              DataColumn(label: Text('Data / hora')),
              DataColumn(label: Text('Tipo')),
              DataColumn(label: Text('Descrição')),
              DataColumn(label: Text('Usuário')),
              DataColumn(label: Text('Evento')),
            ],
            rows: [
              for (final a in _linhas)
                DataRow(cells: [
                  DataCell(Text(a.id.startsWith('local-') ? a.id.substring(6) : '·')),
                  DataCell(Text(_fmtExibe.format(a.dataHora))),
                  DataCell(_ChipTipo(a.tipo)),
                  DataCell(ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Text(a.descricao, overflow: TextOverflow.ellipsis, maxLines: 2))),
                  DataCell(Text(a.usuario)),
                  DataCell(Text(a.eventoId == null ? '—' : '#${a.eventoId}')),
                ]),
            ],
          ),
        ),
      ),
    ]);
  }
}

class _ChipTipo extends StatelessWidget {
  final String tipo;
  const _ChipTipo(this.tipo);

  @override
  Widget build(BuildContext context) {
    final (rotulo, icone, cor) = tiposAuditoria[tipo] ?? (tipo, Icons.info_outline, Colors.grey);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: cor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icone, size: 14, color: cor),
        const SizedBox(width: 4),
        Text(rotulo, style: TextStyle(color: cor, fontSize: 12.5, fontWeight: FontWeight.w500)),
      ]),
    );
  }
}

Widget _corpo(bool carregando, String? erro, bool vazio, Widget Function() tabela) {
  if (carregando) return const Center(child: CircularProgressIndicator());
  if (erro != null) {
    return Center(child: Text('Não foi possível carregar: $erro', style: const TextStyle(color: Cores.alerta)));
  }
  if (vazio) return const Center(child: Text('Nenhum registro no período.', style: TextStyle(color: Cores.textoSec)));
  return SingleChildScrollView(
    child: SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(16), child: tabela()),
  );
}
