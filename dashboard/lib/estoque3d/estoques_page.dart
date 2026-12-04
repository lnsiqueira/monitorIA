import 'dart:async';

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../alertas.dart' show Avatar, abrirFoto;
import '../api.dart';
import '../fotos.dart';
import '../tema.dart' show ehCelular;
import 'acessos.dart';
import 'cenas.dart';
import 'dados.dart';
import 'motor3d.dart';

enum _Modo { mapa, interior }

enum _Visao { ocupacao, monitoramento }

/// Painel 3D com duas visões:
/// - Ocupação: navegação 360° entre as unidades e dentro de cada estoque (dados fixos).
/// - Monitoramento: entradas de pessoas por unidade e ranking de quem mais entrou (dados reais da câmera).
class EstoquesPage extends StatefulWidget {
  final MonitorStore store;
  const EstoquesPage({super.key, required this.store});

  @override
  State<EstoquesPage> createState() => _EstoquesPageState();
}

class _EstoquesPageState extends State<EstoquesPage> {
  final Cena _mapa = cenaMapa(); // cena de ocupação, criada já na abertura
  late final Visor3D _visor = Visor3D(_mapa, cameraRede());
  _Modo _modo = _Modo.mapa;
  _Visao _visao = _Visao.ocupacao;
  Unidade? _unidade;
  CenaInterior? _interior;
  Rack? _rack;

  // monitoramento
  Periodo _periodo = Periodo.hoje;
  DateTimeRange? _faixa;
  List<Evento> _eventos = [];
  bool _carregando = false;
  String? _erro;
  StreamSubscription<Evento>? _sub;

  bool get _monitorando => _visao == _Visao.monitoramento;
  Camera get _camRede => _monitorando ? cameraRedeMonitoramento() : cameraRede();

  @override
  void initState() {
    super.initState();
    _sub = widget.store.novosEventos.listen((_) {
      if (_monitorando) _carregarAcessos(); // atualiza em tempo real
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _visor.dispose();
    super.dispose();
  }

  // ---------- dados de acesso ----------

  (String, String) _intervalo() {
    final f = DateFormat('yyyy-MM-dd');
    final hoje = DateTime.now();
    return switch (_periodo) {
      Periodo.hoje => (f.format(hoje), f.format(hoje)),
      Periodo.semana => (f.format(hoje.subtract(const Duration(days: 6))), f.format(hoje)),
      Periodo.mes => (f.format(hoje.subtract(const Duration(days: 29))), f.format(hoje)),
      Periodo.personalizado => (f.format(_faixa!.start), f.format(_faixa!.end)),
    };
  }

  String get _textoPeriodo {
    final (i, f) = _intervalo();
    final fmt = DateFormat('dd/MM');
    final di = DateTime.parse(i), df = DateTime.parse(f);
    return i == f
        ? (_periodo == Periodo.hoje ? 'hoje, ${fmt.format(di)}' : fmt.format(di))
        : '${fmt.format(di)} a ${fmt.format(df)}';
  }

  Future<void> _carregarAcessos() async {
    final (inicio, fim) = _intervalo();
    setState(() => _carregando = true);
    try {
      _eventos = await Api.eventos(inicio: inicio, fim: fim, limite: 5000);
      _erro = null;
    } catch (e) {
      _erro = 'Não consegui carregar as entradas (a API está rodando?)';
    }
    if (!mounted) return;
    setState(() {
      _carregando = false;
      if (_monitorando) _atualizarCenaMonitoramento();
    });
  }

  void _atualizarCenaMonitoramento() {
    final r = ResumoAcessos(_eventos);
    _visor.cena = cenaMonitoramento(r.porUnidade, r.desconhecidosPorUnidade);
  }

  Future<void> _escolherPeriodo(Periodo p) async {
    if (p == Periodo.personalizado) {
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2024),
        lastDate: DateTime.now(),
        initialDateRange: _faixa,
        locale: const Locale('pt', 'BR'),
      );
      if (r == null) return;
      _faixa = r;
    }
    setState(() => _periodo = p);
    _carregarAcessos();
  }

  void _trocarVisao(_Visao v) {
    if (v == _visao) return;
    setState(() {
      _visao = v;
      _modo = _Modo.mapa;
      _rack = null;
      if (v == _Visao.monitoramento) {
        _atualizarCenaMonitoramento();
      } else {
        _visor.cena = _mapa;
      }
      _visor
        ..selecionado = _unidade?.id
        ..irPara(_unidade == null ? _camRede : cameraUnidade(_unidade!, _visor.meta.yaw));
    });
    if (v == _Visao.monitoramento) _carregarAcessos();
  }

  // ---------- navegação ----------

  void _verRede() {
    setState(() {
      _modo = _Modo.mapa;
      _unidade = null;
      _rack = null;
      if (_monitorando) {
        _atualizarCenaMonitoramento();
      } else {
        _visor.cena = _mapa;
      }
      _visor
        ..selecionado = null
        ..irPara(_camRede);
    });
  }

  void _focarUnidade(Unidade u) {
    if (_modo == _Modo.interior) {
      _entrar(u);
      return;
    }
    setState(() {
      _unidade = u;
      _visor
        ..selecionado = u.id
        ..irPara(cameraUnidade(u, _visor.meta.yaw));
    });
  }

  void _entrar(Unidade u) {
    final ci = cenaInterior(u);
    setState(() {
      _modo = _Modo.interior;
      _unidade = u;
      _interior = ci;
      _rack = null;
      _visor
        ..cena = ci.cena
        ..selecionado = null
        ..camera =
            (cameraInterior()
              ..dist = 75
              ..pitch = 1.1) // efeito de "mergulho"
        ..irPara(cameraInterior());
    });
  }

  void _sair() {
    final u = _unidade!;
    setState(() {
      _modo = _Modo.mapa;
      _rack = null;
      _visor
        ..cena = _mapa
        ..selecionado = u.id
        ..camera = (cameraUnidade(u, _visor.meta.yaw)..dist = 12)
        ..irPara(cameraUnidade(u, _visor.meta.yaw));
    });
  }

  void _clique(String? id) {
    if (_modo == _Modo.mapa) {
      final u = unidadePorId(id);
      if (u == null) return;
      if (_unidade == u) {
        _monitorando ? _verRede() : _entrar(u); // 2º clique: entra (ocupação) ou volta à rede (monitoramento)
      } else {
        _focarUnidade(u);
      }
    } else {
      setState(() {
        _rack = id == null ? null : _interior?.racks[id];
        _visor.selecionado = id;
      });
    }
  }

  ThemeData get _temaNeon => ThemeData(brightness: Brightness.dark, colorSchemeSeed: Neon.ciano, useMaterial3: true);

  Widget _painel(ResumoAcessos? resumo, {ValueChanged<Unidade>? aoEscolher}) => resumo == null
      ? _PainelLateral(unidade: _unidade, rack: _rack, aoEscolher: aoEscolher ?? _focarUnidade)
      : _PainelAcessos(resumo: resumo, unidade: _unidade, periodo: _textoPeriodo, carregando: _carregando, erro: _erro);

  /// No celular o painel lateral vira uma "gaveta" que sobe de baixo.
  void _abrirDetalhes() {
    final resumo = _monitorando ? ResumoAcessos(_eventos, unidade: _unidade?.id) : null;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Theme(
        data: _temaNeon,
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .72,
          child: _painel(
            resumo,
            aoEscolher: (u) {
              Navigator.pop(ctx);
              _focarUnidade(u);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resumo = _monitorando ? ResumoAcessos(_eventos, unidade: _unidade?.id) : null;
    final cel = ehCelular(context);
    return Theme(
      data: _temaNeon,
      child: Container(
        color: Neon.fundo,
        child: Column(
          children: [
            _cabecalho(cel),
            resumo == null ? _kpis(cel) : _kpisAcesso(resumo, cel),
            Expanded(
              child: Padding(
                padding: cel ? const EdgeInsets.fromLTRB(8, 0, 8, 8) : const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: cel
                    ? _palco(cel)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _palco(cel)),
                          const SizedBox(width: 16),
                          SizedBox(width: 330, child: _painel(resumo)),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String rotulo, bool ativo, VoidCallback onTap, {Color? cor, IconData? icone}) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: ativo ? (cor ?? Neon.ciano).withValues(alpha: .18) : Neon.painel,
          border: Border.all(color: ativo ? (cor ?? Neon.ciano) : Neon.borda),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (cor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: cor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
            ],
            if (icone != null) ...[
              Icon(icone, size: 15, color: ativo ? Neon.texto : Neon.textoSec),
              const SizedBox(width: 6),
            ],
            Text(
              rotulo,
              style: TextStyle(color: ativo ? Neon.texto : Neon.textoSec, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _cabecalho(bool cel) {
    final subtitulo = _modo == _Modo.interior
        ? 'Dentro do estoque ${_unidade!.nome}'
        : _monitorando
        ? 'Monitoramento de acessos · $_textoPeriodo'
        : 'Ocupação da rede · São Paulo';
    final seletor = SegmentedButton<_Visao>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(
          value: _Visao.ocupacao,
          icon: Icon(Icons.inventory_2_outlined, size: 18),
          label: Text('Ocupação'),
        ),
        ButtonSegment(
          value: _Visao.monitoramento,
          icon: Icon(Icons.groups_outlined, size: 18),
          label: Text('Monitoramento'),
        ),
      ],
      selected: {_visao},
      onSelectionChanged: (s) => _trocarVisao(s.first),
    );
    return Padding(
      padding: cel ? const EdgeInsets.fromLTRB(10, 10, 10, 8) : const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_monitorando ? Icons.sensor_occupied : Icons.view_in_ar, color: Neon.ciano, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estoques 3D',
                      style: TextStyle(color: Neon.texto, fontSize: cel ? 17 : 20, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      subtitulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Neon.textoSec, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (!cel) seletor,
            ],
          ),
          if (cel) ...[const SizedBox(height: 10), SizedBox(width: double.infinity, child: seletor)],
          SizedBox(height: cel ? 10 : 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip('Rede', _unidade == null, _verRede),
                for (final u in unidades)
                  _chip(u.nome, _unidade == u, () => _focarUnidade(u), cor: _monitorando ? Neon.ciano : u.cor),
                if (_monitorando) ...[
                  Container(width: 1, height: 24, color: Neon.borda, margin: const EdgeInsets.only(left: 6, right: 14)),
                  for (final p in Periodo.values)
                    _chip(
                      p == Periodo.personalizado && _faixa != null && _periodo == p ? _textoPeriodo : p.rotulo,
                      _periodo == p,
                      () => _escolherPeriodo(p),
                      icone: p == Periodo.personalizado ? Icons.date_range : null,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpis(bool cel) {
    final List<(String, String, String, IconData, Color)> cards;
    if (_unidade == null) {
      final total = unidades.fold(0, (s, u) => s + u.unidades);
      final cap = unidades.fold(0, (s, u) => s + u.capacidade);
      final valor = unidades.fold(0.0, (s, u) => s + u.valorMi);
      final skus = unidades.fold(0, (s, u) => s + u.skus);
      final crit = unidades.fold(0, (s, u) => s + u.criticos.length);
      cards = [
        ('Unidades em estoque', milhar(total), '4 unidades', Icons.inventory_2_outlined, Neon.ciano),
        ('Valor em estoque', moedaMi(valor), '$skus SKUs ativos', Icons.payments_outlined, Neon.verde),
        (
          'Ocupação da rede',
          '${(total / cap * 100).round()}%',
          'capacidade ${milhar(cap)}',
          Icons.space_dashboard_outlined,
          corOcupacao(total / cap),
        ),
        ('Itens abaixo do mínimo', '$crit', 'reposição necessária', Icons.warning_amber_rounded, Neon.vermelho),
      ];
    } else {
      final u = _unidade!;
      final ent = u.entradas.reduce((a, b) => a + b), sai = u.saidas.reduce((a, b) => a + b);
      cards = [
        ('Unidades em estoque', milhar(u.unidades), '${u.skus} SKUs', Icons.inventory_2_outlined, Neon.ciano),
        ('Valor em estoque', moedaMi(u.valorMi), 'giro médio ${u.giroDias} dias', Icons.payments_outlined, Neon.verde),
        ('Ocupação', '${(u.ocupacao * 100).round()}%', u.statusTexto, Icons.space_dashboard_outlined, u.cor),
        ('Movimento 7 dias', '+${milhar(ent)} / −${milhar(sai)}', 'entradas / saídas', Icons.swap_vert, Neon.roxo),
      ];
    }
    return _linhaKpis(cards, cel);
  }

  Widget _kpisAcesso(ResumoAcessos r, bool cel) {
    final c = r.campeao;
    final onde = _unidade?.nome ?? 'todas as unidades';
    return _linhaKpis([
      ('Entradas no período', milhar(r.total), onde, Icons.login, Neon.ciano),
      ('Pessoas distintas', '${r.pessoasDistintas}', 'cadastradas que entraram', Icons.groups_outlined, Neon.verde),
      (
        'Desconhecidos',
        '${r.desconhecidos}',
        r.desconhecidos == 0 ? 'nenhum alerta' : 'verificar no log',
        Icons.person_off_outlined,
        r.desconhecidos == 0 ? Neon.textoSec : Neon.vermelho,
      ),
      (
        'Quem mais entrou',
        c?.nome ?? '—',
        c == null ? 'sem entradas' : '${c.entradas} entrada${c.entradas == 1 ? '' : 's'}',
        Icons.emoji_events_outlined,
        Neon.ambar,
      ),
    ], cel);
  }

  Widget _linhaKpis(List<(String, String, String, IconData, Color)> cards, bool cel) => cel
      ? SizedBox(
          height: 84,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            itemCount: cards.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final c = cards[i];
              return SizedBox(
                width: 200,
                child: _CartaoKpi(titulo: c.$1, valor: c.$2, sub: c.$3, icone: c.$4, cor: c.$5),
              );
            },
          ),
        )
      : Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Row(
            children: [
              for (final (i, c) in cards.indexed) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: _CartaoKpi(titulo: c.$1, valor: c.$2, sub: c.$3, icone: c.$4, cor: c.$5),
                ),
              ],
            ],
          ),
        );

  Widget _palco(bool cel) {
    final dica = cel
        ? (_modo == _Modo.interior
              ? 'Arraste p/ girar · pinça p/ zoom · toque numa prateleira'
              : 'Arraste p/ girar · pinça p/ zoom · toque numa unidade')
        : _monitorando
        ? 'Arraste para girar 360°  ·  altura da coluna = nº de entradas  ·  clique numa unidade para filtrar'
        : _modo == _Modo.mapa
        ? 'Arraste para girar 360°  ·  role para zoom  ·  clique numa unidade (2º clique entra)'
        : 'Arraste para girar 360°  ·  role para zoom  ·  clique numa prateleira';
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: Neon.borda),
          borderRadius: BorderRadius.circular(14),
          gradient: const RadialGradient(
            center: Alignment(0, -.3),
            radius: 1.2,
            colors: [Color(0xFF0F1E3A), Neon.fundo],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Visor3DWidget(visor: _visor, aoClicar: _clique),
            ),
            Positioned(
              left: cel ? 8 : 14,
              right: cel ? 118 : null,
              bottom: cel ? 8 : 12,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: _Vidro(
                  child: Text(
                    dica,
                    style: TextStyle(color: Neon.textoSec, fontSize: cel ? 11 : 12),
                  ),
                ),
              ),
            ),
            if (cel)
              Positioned(
                right: 8,
                bottom: 8,
                child: FilledButton.tonalIcon(
                  onPressed: _abrirDetalhes,
                  icon: const Icon(Icons.insights, size: 18),
                  label: const Text('Detalhes'),
                ),
              ),
            Positioned(
              right: 12,
              top: 12,
              child: _Vidro(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _botao(Icons.add, 'Aproximar', () => _visor.zoom(1 / 1.25)),
                    _botao(Icons.remove, 'Afastar', () => _visor.zoom(1.25)),
                    _botao(Icons.threesixty, _visor.autoGiro ? 'Parar giro automático' : 'Girar automaticamente', () {
                      setState(() => _visor.autoGiro = !_visor.autoGiro);
                    }, ativo: _visor.autoGiro),
                    _botao(Icons.center_focus_strong, 'Recentralizar', () {
                      if (_modo == _Modo.interior) {
                        _visor.irPara(cameraInterior());
                      } else if (_unidade != null) {
                        _visor.irPara(cameraUnidade(_unidade!, _visor.meta.yaw));
                      } else {
                        _visor.irPara(_camRede);
                      }
                    }),
                  ],
                ),
              ),
            ),
            if (_unidade != null && !_monitorando)
              Positioned(
                left: 14,
                top: 12,
                child: _modo == _Modo.mapa
                    ? FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _unidade!.cor, foregroundColor: Neon.fundo),
                        onPressed: () => _entrar(_unidade!),
                        icon: const Icon(Icons.login),
                        label: Text(cel ? 'Entrar' : 'Entrar no estoque ${_unidade!.nome}'),
                      )
                    : FilledButton.tonalIcon(
                        onPressed: _sair,
                        icon: const Icon(Icons.public),
                        label: const Text('Voltar ao mapa'),
                      ),
              ),
            if (_monitorando)
              Positioned(
                left: 14,
                top: 12,
                child: _Vidro(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_carregando) ...[
                        const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 8),
                      ],
                      _itemLegenda(Neon.ciano, 'Pessoas cadastradas'),
                      _itemLegenda(Neon.vermelho, 'Desconhecidos'),
                    ],
                  ),
                ),
              ),
            if (_modo == _Modo.interior) Positioned(left: cel ? 8 : 14, bottom: cel ? 58 : 50, child: _legenda()),
            if (_rack != null)
              Positioned(
                right: cel ? 60 : 64,
                top: cel ? 60 : 12,
                child: _CartaoRack(rack: _rack!, aoFechar: () => _clique(null)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _botao(IconData i, String dica, VoidCallback onTap, {bool ativo = false}) => IconButton(
    tooltip: dica,
    onPressed: onTap,
    icon: Icon(i, size: 20, color: ativo ? Neon.ciano : Neon.texto),
  );

  Widget _itemLegenda(Color c, String t) => Padding(
    padding: const EdgeInsets.only(right: 12),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 5),
        Text(t, style: const TextStyle(color: Neon.textoSec, fontSize: 11.5)),
      ],
    ),
  );

  Widget _legenda() => _Vidro(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _itemLegenda(Neon.verde, '< 80%'),
        _itemLegenda(Neon.ambar, '80–90%'),
        _itemLegenda(Neon.vermelho, '> 90%'),
        _itemLegenda(const Color(0xFF243453), 'Vazio'),
      ],
    ),
  );
}

class _Vidro extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _Vidro({required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8)});

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: const Color(0xCC0B1426),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Neon.borda),
    ),
    child: child,
  );
}

class _CartaoKpi extends StatelessWidget {
  final String titulo, valor, sub;
  final IconData icone;
  final Color cor;
  const _CartaoKpi({
    required this.titulo,
    required this.valor,
    required this.sub,
    required this.icone,
    required this.cor,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: Container(
        key: ValueKey(valor),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Neon.painel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Neon.borda),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: cor.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
              child: Icon(icone, color: cor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Neon.textoSec, fontSize: 12)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      valor,
                      style: const TextStyle(color: Neon.texto, fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    sub,
                    style: TextStyle(color: cor, fontSize: 11.5),
                    overflow: TextOverflow.ellipsis,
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

class _CartaoRack extends StatelessWidget {
  final Rack rack;
  final VoidCallback aoFechar;
  const _CartaoRack({required this.rack, required this.aoFechar});

  @override
  Widget build(BuildContext context) {
    final cor = corOcupacao(rack.ocupacao);
    return Container(
      width: 250,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xF00B1426),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cor),
        boxShadow: [BoxShadow(color: cor.withValues(alpha: .25), blurRadius: 18)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Prateleira ${rack.codigo}',
                style: const TextStyle(color: Neon.texto, fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const Spacer(),
              InkWell(
                onTap: aoFechar,
                child: const Icon(Icons.close, size: 18, color: Neon.textoSec),
              ),
            ],
          ),
          Text(rack.categoria, style: const TextStyle(color: Neon.textoSec, fontSize: 12)),
          const SizedBox(height: 10),
          Text(
            '${milhar(rack.unidades)} / ${milhar(rack.capacidade)} un.',
            style: TextStyle(color: cor, fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (var n = 3; n >= 0; n--)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text('Nível ${n + 1}', style: const TextStyle(color: Neon.textoSec, fontSize: 11.5)),
                  ),
                  Expanded(
                    child: _Barra(valor: rack.niveis[n], cor: corOcupacao(rack.niveis[n])),
                  ),
                  SizedBox(
                    width: 38,
                    child: Text(
                      '${(rack.niveis[n] * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: Neon.texto, fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  final double valor;
  final Color cor;
  final double altura;
  const _Barra({required this.valor, required this.cor, this.altura = 6});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(altura),
    child: LinearProgressIndicator(
      value: valor.clamp(0, 1),
      minHeight: altura,
      color: cor,
      backgroundColor: Neon.borda,
    ),
  );
}

// ---------------- Painel lateral ----------------

class _PainelLateral extends StatelessWidget {
  final Unidade? unidade;
  final Rack? rack;
  final ValueChanged<Unidade> aoEscolher;
  const _PainelLateral({required this.unidade, required this.rack, required this.aoEscolher});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Neon.painel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Neon.borda),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: ListView(
          key: ValueKey(unidade?.id),
          padding: const EdgeInsets.all(16),
          children: unidade == null ? _rede() : _unidade(unidade!),
        ),
      ),
    );
  }

  Widget _titulo(String t) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      t.toUpperCase(),
      style: const TextStyle(color: Neon.textoSec, fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w600),
    ),
  );

  List<Widget> _rede() {
    final criticos = [
      for (final u in unidades)
        for (final c in u.criticos) (u, c),
    ];
    return [
      const Text(
        'Visão da rede',
        style: TextStyle(color: Neon.texto, fontSize: 17, fontWeight: FontWeight.w700),
      ),
      const Text('Clique numa unidade no mapa ou na lista', style: TextStyle(color: Neon.textoSec, fontSize: 12)),
      _titulo('Ocupação por unidade'),
      for (final u in unidades)
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => aoEscolher(u),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      u.nome,
                      style: const TextStyle(color: Neon.texto, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(width: 6),
                    Text(u.descricao, style: const TextStyle(color: Neon.textoSec, fontSize: 11.5)),
                    const Spacer(),
                    Text(
                      '${(u.ocupacao * 100).round()}%',
                      style: TextStyle(color: u.cor, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _Barra(valor: u.ocupacao, cor: u.cor, altura: 7),
                const SizedBox(height: 4),
                Text(
                  '${milhar(u.unidades)} un. · ${moedaMi(u.valorMi)} · ${u.skus} SKUs',
                  style: const TextStyle(color: Neon.textoSec, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
      _titulo('Movimento da rede (7 dias)'),
      SizedBox(
        height: 140,
        child: _GraficoMovimento(
          entradas: List.generate(7, (d) => unidades.fold(0, (s, u) => s + u.entradas[d])),
          saidas: List.generate(7, (d) => unidades.fold(0, (s, u) => s + u.saidas[d])),
        ),
      ),
      _titulo('Itens abaixo do mínimo'),
      for (final (u, c) in criticos) _itemCritico(c, u.nome),
    ];
  }

  List<Widget> _unidade(Unidade u) {
    return [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  u.nome,
                  style: const TextStyle(color: Neon.texto, fontSize: 19, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${u.descricao} · ${milhar(u.areaM2)} m²',
                  style: const TextStyle(color: Neon.textoSec, fontSize: 12),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: u.cor.withValues(alpha: .15), borderRadius: BorderRadius.circular(20)),
            child: Text(
              u.statusTexto,
              style: TextStyle(color: u.cor, fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ),
        ],
      ),
      _titulo('Capacidade'),
      Row(
        children: [
          Text(
            '${milhar(u.unidades)} ',
            style: const TextStyle(color: Neon.texto, fontSize: 18, fontWeight: FontWeight.w700),
          ),
          Text('/ ${milhar(u.capacidade)} un.', style: const TextStyle(color: Neon.textoSec)),
          const Spacer(),
          Text(
            '${(u.ocupacao * 100).round()}%',
            style: TextStyle(color: u.cor, fontWeight: FontWeight.w700),
          ),
        ],
      ),
      const SizedBox(height: 8),
      _Barra(valor: u.ocupacao, cor: u.cor, altura: 9),
      _titulo('Entradas x saídas (7 dias)'),
      SizedBox(
        height: 140,
        child: _GraficoMovimento(entradas: u.entradas, saidas: u.saidas),
      ),
      _titulo('Mix por categoria'),
      for (final c in u.categorias.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              SizedBox(
                width: 92,
                child: Text(c.key, style: const TextStyle(color: Neon.texto, fontSize: 12.5)),
              ),
              Expanded(
                child: _Barra(valor: c.value / .4, cor: Neon.ciano),
              ),
              SizedBox(
                width: 40,
                child: Text(
                  '${(c.value * 100).round()}%',
                  textAlign: TextAlign.right,
                  style: const TextStyle(color: Neon.textoSec, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      _titulo('Itens abaixo do mínimo'),
      for (final c in u.criticos) _itemCritico(c, null),
    ];
  }

  Widget _itemCritico(ItemCritico c, String? unidade) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Neon.vermelho.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Neon.vermelho.withValues(alpha: .3)),
    ),
    child: Row(
      children: [
        const Icon(Icons.warning_amber_rounded, color: Neon.vermelho, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.nome,
                style: const TextStyle(color: Neon.texto, fontSize: 12.5, fontWeight: FontWeight.w500),
              ),
              Text(
                '${unidade != null ? '$unidade · ' : ''}${c.atual} de mín. ${c.minimo}',
                style: const TextStyle(color: Neon.textoSec, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _GraficoMovimento extends StatelessWidget {
  final List<int> entradas, saidas;
  const _GraficoMovimento({required this.entradas, required this.saidas});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: CustomPaint(painter: _PintorBarras(entradas, saidas), size: Size.infinite),
      ),
      const SizedBox(height: 6),
      const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [_Leg(Neon.ciano, 'Entradas'), SizedBox(width: 14), _Leg(Neon.roxo, 'Saídas')],
      ),
    ],
  );
}

class _Leg extends StatelessWidget {
  final Color cor;
  final String texto;
  const _Leg(this.cor, this.texto);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(2)),
      ),
      const SizedBox(width: 5),
      Text(texto, style: const TextStyle(color: Neon.textoSec, fontSize: 11)),
    ],
  );
}

class _PintorBarras extends CustomPainter {
  final List<int> e, s;
  _PintorBarras(this.e, this.s);
  static const dias = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

  @override
  void paint(Canvas canvas, Size size) {
    final maximo = [...e, ...s].reduce((a, b) => a > b ? a : b).toDouble();
    const rodape = 16.0;
    final h = size.height - rodape;
    final grupo = size.width / 7;
    final bw = grupo * .3;
    for (var y = 0; y <= 2; y++) {
      final yy = h * y / 2;
      canvas.drawLine(Offset(0, yy), Offset(size.width, yy), Paint()..color = Neon.borda);
    }
    for (var i = 0; i < 7; i++) {
      final x = i * grupo + grupo / 2;
      for (final (k, v, cor) in [(-1, e[i], Neon.ciano), (1, s[i], Neon.roxo)]) {
        final bh = h * v / maximo;
        final r = RRect.fromRectAndCorners(
          Rect.fromLTWH(x + (k < 0 ? -bw - 1 : 1), h - bh, bw, bh),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        );
        canvas.drawRRect(r, Paint()..color = cor);
      }
      final tp = TextPainter(
        text: TextSpan(
          text: dias[i],
          style: const TextStyle(color: Neon.textoSec, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, h + 3));
    }
  }

  @override
  bool shouldRepaint(covariant _PintorBarras old) => old.e != e || old.s != s;
}

// ---------------- Painel de monitoramento de acessos ----------------

class _PainelAcessos extends StatelessWidget {
  final ResumoAcessos resumo;
  final Unidade? unidade;
  final String periodo;
  final bool carregando;
  final String? erro;
  const _PainelAcessos({
    required this.resumo,
    required this.unidade,
    required this.periodo,
    required this.carregando,
    required this.erro,
  });

  Widget _titulo(String t) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      t.toUpperCase(),
      style: const TextStyle(color: Neon.textoSec, fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w600),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = resumo;
    final c = r.campeao;
    final maxRank = r.ranking.isEmpty ? 1 : r.ranking.first.entradas;
    return Container(
      decoration: BoxDecoration(
        color: Neon.painel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Neon.borda),
      ),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            unidade == null ? 'Acessos da rede' : 'Acessos · ${unidade!.nome}',
            style: const TextStyle(color: Neon.texto, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          Text('Período: $periodo', style: const TextStyle(color: Neon.textoSec, fontSize: 12)),
          if (erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(erro!, style: const TextStyle(color: Neon.vermelho, fontSize: 12.5)),
            ),
          _titulo('Quem mais entrou'),
          if (c == null)
            Text(
              carregando ? 'Carregando…' : 'Nenhuma pessoa cadastrada entrou no período.',
              style: const TextStyle(color: Neon.textoSec, fontSize: 12.5),
            )
          else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(colors: [Neon.ambar.withValues(alpha: .16), Neon.painel2]),
                border: Border.all(color: Neon.ambar.withValues(alpha: .5)),
              ),
              child: Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Avatar(pessoaId: c.pessoaId, raio: 26),
                      const Positioned(
                        right: -4,
                        bottom: -4,
                        child: Icon(Icons.emoji_events, color: Neon.ambar, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.nome,
                          style: const TextStyle(color: Neon.texto, fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${c.entradas} entrada${c.entradas == 1 ? '' : 's'} · ${(c.entradas / r.total * 100).round()}% do total',
                          style: const TextStyle(color: Neon.ambar, fontSize: 12.5),
                        ),
                        Text(
                          'Última: ${DateFormat('dd/MM HH:mm').format(c.ultima)}',
                          style: const TextStyle(color: Neon.textoSec, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          _titulo('Ranking de entradas'),
          if (r.ranking.isEmpty) const Text('—', style: TextStyle(color: Neon.textoSec)),
          for (final (i, p) in r.ranking.take(10).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}º',
                      style: TextStyle(
                        color: i == 0 ? Neon.ambar : Neon.textoSec,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Avatar(pessoaId: p.pessoaId, raio: 14),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.nome,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Neon.texto, fontSize: 12.5, fontWeight: FontWeight.w500),
                              ),
                            ),
                            Text(
                              '${p.entradas}',
                              style: const TextStyle(color: Neon.ciano, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        _Barra(valor: p.entradas / maxRank, cor: i == 0 ? Neon.ambar : Neon.ciano, altura: 5),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          _titulo('Entradas por hora'),
          SizedBox(
            height: 120,
            child: CustomPaint(painter: _PintorHoras(r.porHora), size: Size.infinite),
          ),
          if (unidade == null) ...[
            _titulo('Entradas por unidade'),
            for (final u in unidades)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 70,
                      child: Text(u.nome, style: const TextStyle(color: Neon.texto, fontSize: 12.5)),
                    ),
                    Expanded(
                      child: _Barra(valor: r.total == 0 ? 0 : (r.porUnidade[u.id] ?? 0) / r.total, cor: Neon.ciano),
                    ),
                    SizedBox(
                      width: 34,
                      child: Text(
                        '${r.porUnidade[u.id] ?? 0}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(color: Neon.textoSec, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          _titulo('Últimas entradas'),
          if (r.eventos.isEmpty) const Text('—', style: TextStyle(color: Neon.textoSec)),
          for (final e in r.eventos.take(8))
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => abrirFoto(context, e),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: FotoFirestore.evento(
                        e.id,
                        largura: 46,
                        altura: 34,
                        semFoto: Container(width: 46, height: 34, color: Neon.borda),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.pessoaNome,
                            style: TextStyle(
                              color: e.conhecido ? Neon.texto : Neon.vermelho,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            '${unidadePorId(unidadeDoEvento(e))!.nome} · ${e.camera}',
                            style: const TextStyle(color: Neon.textoSec, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      DateFormat('dd/MM HH:mm').format(e.dataHora),
                      style: const TextStyle(color: Neon.textoSec, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PintorHoras extends CustomPainter {
  final List<int> horas;
  _PintorHoras(this.horas);

  @override
  void paint(Canvas canvas, Size size) {
    const rodape = 14.0;
    final h = size.height - rodape;
    final maximo = horas.reduce((a, b) => a > b ? a : b);
    final bw = size.width / 24;
    canvas.drawLine(Offset(0, h), Offset(size.width, h), Paint()..color = Neon.borda);
    for (var i = 0; i < 24; i++) {
      final v = horas[i];
      if (v > 0) {
        final bh = (h - 4) * v / maximo;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(i * bw + 1.5, h - bh, bw - 3, bh),
            topLeft: const Radius.circular(2),
            topRight: const Radius.circular(2),
          ),
          Paint()..color = v == maximo ? Neon.ambar : Neon.ciano,
        );
      }
      if (i % 6 == 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${i}h',
            style: const TextStyle(color: Neon.textoSec, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(i * bw, h + 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PintorHoras old) => old.horas != horas;
}
