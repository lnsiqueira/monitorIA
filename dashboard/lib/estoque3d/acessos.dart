import '../api.dart';
import 'dados.dart';

/// Unidade usada para entradas cujo "local" não bate com nenhuma unidade
/// (ex.: a webcam do MVP, configurada como "Estoque"). Ajuste quando houver câmeras por unidade:
/// basta colocar CAMERA_LOCATION=Lapa / Pompeia / Saúde / Granja no .env de cada câmera.
const unidadeCameraPadrao = 'lapa';

String _normalizar(String s) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const para = 'aaaaaeeeeiiiiooooouuuuc';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().trim().split('')) {
    final i = de.indexOf(ch);
    b.write(i >= 0 ? para[i] : ch);
  }
  return b.toString();
}

String unidadeDoEvento(Evento e) {
  final local = _normalizar(e.local);
  for (final u in unidades) {
    final nome = _normalizar(u.nome);
    if (local == nome || local.contains(nome)) return u.id;
  }
  return unidadeCameraPadrao;
}

enum Periodo { hoje, semana, mes, personalizado }

extension PeriodoTexto on Periodo {
  String get rotulo => switch (this) {
        Periodo.hoje => 'Hoje',
        Periodo.semana => '7 dias',
        Periodo.mes => '30 dias',
        Periodo.personalizado => 'Período',
      };
}

class PessoaRanking {
  final String nome;
  final int? pessoaId;
  final int entradas;
  final DateTime ultima;
  const PessoaRanking(this.nome, this.pessoaId, this.entradas, this.ultima);
}

/// Agregados de acesso calculados a partir dos eventos de entrada.
class ResumoAcessos {
  final List<Evento> eventos; // já filtrados (período e, se houver, unidade)
  final Map<String, int> porUnidade = {for (final u in unidades) u.id: 0};
  final Map<String, int> desconhecidosPorUnidade = {for (final u in unidades) u.id: 0};
  final List<int> porHora = List.filled(24, 0);
  final List<PessoaRanking> ranking;
  final int desconhecidos;

  ResumoAcessos._(this.eventos, this.ranking, this.desconhecidos);

  factory ResumoAcessos(List<Evento> todos, {String? unidade}) {
    final eventos = unidade == null ? todos : todos.where((e) => unidadeDoEvento(e) == unidade).toList();
    final contagem = <String, (int?, int, DateTime)>{};
    var desc = 0;
    for (final e in eventos) {
      if (!e.conhecido) {
        desc++;
        continue;
      }
      final atual = contagem[e.pessoaNome];
      contagem[e.pessoaNome] = (
        e.pessoaId,
        (atual?.$2 ?? 0) + 1,
        atual == null || e.dataHora.isAfter(atual.$3) ? e.dataHora : atual.$3,
      );
    }
    final ranking = contagem.entries.map((kv) => PessoaRanking(kv.key, kv.value.$1, kv.value.$2, kv.value.$3)).toList()
      ..sort((a, b) => b.entradas != a.entradas ? b.entradas.compareTo(a.entradas) : b.ultima.compareTo(a.ultima));
    final r = ResumoAcessos._(eventos, ranking, desc);
    for (final e in todos) {
      final u = unidadeDoEvento(e);
      r.porUnidade[u] = r.porUnidade[u]! + 1;
      if (!e.conhecido) r.desconhecidosPorUnidade[u] = r.desconhecidosPorUnidade[u]! + 1;
    }
    for (final e in eventos) {
      r.porHora[e.dataHora.hour]++;
    }
    return r;
  }

  int get total => eventos.length;
  int get pessoasDistintas => ranking.length;
  PessoaRanking? get campeao => ranking.isEmpty ? null : ranking.first;
}
