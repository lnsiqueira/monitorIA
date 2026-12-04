import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'dados.dart';
import 'motor3d.dart';

// ---------------- Mapa da rede ----------------

Camera cameraRede() => Camera(alvo: const V3(-4, 0, 6), yaw: .55, pitch: .78, dist: 105);

/// Na visão de monitoramento o alvo fica mais alto para caber as colunas.
Camera cameraRedeMonitoramento() => Camera(alvo: const V3(-6, 6, 4), yaw: .55, pitch: .62, dist: 110);

Camera cameraUnidade(Unidade u, double yawAtual) =>
    Camera(alvo: V3(u.x, 2, u.z), yaw: yawAtual, pitch: .55, dist: 30);

/// Cidade de fundo (avenidas + quarteirões), gerada uma vez.
final List<Caixa> cidadeBase = _gerarCidade();

List<Caixa> _gerarCidade() {
  final rng = math.Random(7);
  final caixas = <Caixa>[];
  // avenidas
  const corRua = Color(0xFF152038);
  const avenidasX = [-24.0, 6.0, 30.0];
  const avenidasZ = [-14.0, 8.0, 26.0];
  for (final x in avenidasX) {
    caixas.add(Caixa(V3(x, .03, 0), const V3(3, .06, 120), corRua, contorno: false));
  }
  for (final z in avenidasZ) {
    caixas.add(Caixa(V3(0, .03, z), const V3(120, .06, 3), corRua, contorno: false));
  }

  // quarteirões da cidade (preenchimento)
  bool livre(double x, double z) {
    if (avenidasX.any((a) => (x - a).abs() < 3.5)) return false;
    if (avenidasZ.any((a) => (z - a).abs() < 3.5)) return false;
    return unidades.every((u) => math.sqrt(math.pow(x - u.x, 2) + math.pow(z - u.z, 2)) > 10);
  }

  for (var x = -57.0; x <= 57; x += 5) {
    for (var z = -57.0; z <= 57; z += 5) {
      final jx = x + rng.nextDouble() * 1.4 - .7, jz = z + rng.nextDouble() * 1.4 - .7;
      if (!livre(jx, jz) || rng.nextDouble() < .35) continue;
      final centro = 1 - math.min(1, math.sqrt(jx * jx + jz * jz) / 60);
      final h = .6 + rng.nextDouble() * (1.5 + 5 * centro);
      final w = 2.2 + rng.nextDouble() * 1.8, d = 2.2 + rng.nextDouble() * 1.8;
      final tom = 0x1A + rng.nextInt(0x12);
      caixas.add(Caixa(V3(jx, h / 2, jz), V3(w, h, d), Color.fromARGB(255, tom - 6, tom + 6, tom + 34),
          opacidade: .95));
    }
  }

  return caixas;
}

Cena cenaMapa() {
  final caixas = <Caixa>[...cidadeBase];
  final linhas = <Linha>[];
  final rotulos = <Rotulo>[];

  // rotas logísticas a partir do CD principal (Granja)
  final hub = unidades.firstWhere((u) => u.id == 'granja');
  var fase = 0.0;
  for (final u in unidades.where((u) => u != hub)) {
    linhas.add(Linha(V3(hub.x, .15, hub.z), V3(u.x, .15, u.z), Neon.ciano.withValues(alpha: .55),
        largura: 2, veiculo: true, fase: fase));
    fase += .6;
  }
  final lapa = unidadePorId('lapa')!, pompeia = unidadePorId('pompeia')!;
  linhas.add(Linha(V3(lapa.x, .15, lapa.z), V3(pompeia.x, .15, pompeia.z), Neon.roxo.withValues(alpha: .5),
      largura: 1.6, veiculo: true, fase: 1.3));

  // galpões das unidades
  for (final u in unidades) {
    final escala = .7 + u.areaM2 / 5000 * .6;
    final w = 9 * escala, d = 6.5 * escala;
    caixas.add(Caixa(V3(u.x, .1, u.z), V3(w + 4, .2, d + 4), u.cor.withValues(alpha: 1), // pátio
        opacidade: .18, contorno: true));
    caixas.add(Caixa(V3(u.x, 1.8, u.z), V3(w, 3.6, d), Color.lerp(const Color(0xFF0F1B33), u.cor, .55)!, id: u.id));
    caixas.add(Caixa(V3(u.x, 3.85, u.z), V3(w * .85, .5, d * .7), Color.lerp(const Color(0xFF0F1B33), u.cor, .8)!,
        id: u.id));
    // feixe de luz pulsando sobre a unidade
    caixas.add(Caixa(V3(u.x, 9, u.z), const V3(.35, 10, .35), u.cor, opacidade: .9, contorno: false, pulsar: true));
    rotulos.add(Rotulo(V3(u.x, 14.5, u.z), u.nome,
        sub: '${(u.ocupacao * 100).round()}% ocupado · ${milhar(u.unidades)} un.', cor: u.cor, id: u.id));
  }

  return Cena(caixas: caixas, linhas: linhas, rotulos: rotulos, chao: 60, grade: 5);
}

// ---------------- Interior do estoque ----------------

class Rack {
  final String codigo;
  final String categoria;
  final double ocupacao;
  final int capacidade;
  final List<double> niveis;
  const Rack(this.codigo, this.categoria, this.ocupacao, this.capacidade, this.niveis);
  int get unidades => (capacidade * ocupacao).round();
}

class CenaInterior {
  final Cena cena;
  final Map<String, Rack> racks;
  CenaInterior(this.cena, this.racks);
}

Camera cameraInterior() => Camera(alvo: const V3(0, 1, 1), yaw: .7, pitch: .62, dist: 36);

Color _corNivel(double o) {
  if (o < .08) return const Color(0xFF243453);
  return corOcupacao(o);
}

CenaInterior cenaInterior(Unidade u) {
  final rng = math.Random(u.id.hashCode);
  final caixas = <Caixa>[];
  final linhas = <Linha>[];
  final rotulos = <Rotulo>[];
  final racks = <String, Rack>{};

  const fileiras = 5, porFileira = 6;
  const passoX = 3.8, passoZ = 4.4;
  const meiaX = 14.0, meiaZ = 13.0, altura = 6.0;
  final categorias = u.categorias.keys.toList();

  // piso do galpão
  caixas.add(const Caixa(V3(0, .02, 0), V3(meiaX * 2, .04, meiaZ * 2), Color(0xFF0F1A30), contorno: false));

  for (var f = 0; f < fileiras; f++) {
    final letra = String.fromCharCode(65 + f);
    final z = -meiaZ + 3 + f * passoZ;
    final categoria = categorias[f % categorias.length];
    rotulos.add(Rotulo(V3(-meiaX + 1.4, .2, z), 'CORREDOR $letra', cor: Neon.ciano, pequeno: true));
    for (var i = 0; i < porFileira; i++) {
      final x = -meiaX + 4.6 + i * passoX;
      final codigo = '$letra-${(i + 1).toString().padLeft(2, '0')}';
      final id = 'rack:$codigo';
      // ocupação em torno da média da unidade
      final niveis = List.generate(4, (_) => (u.ocupacao + (rng.nextDouble() - .5) * .7).clamp(0.0, 1.0));
      if (rng.nextDouble() < .08) niveis[rng.nextInt(4)] = 0; // posição vazia
      final media = niveis.reduce((a, b) => a + b) / 4;
      racks[id] = Rack(codigo, categoria, media, 120 + rng.nextInt(6) * 20, niveis);

      // montantes da estrutura
      for (final dx in [-1.6, 1.6]) {
        caixas.add(Caixa(V3(x + dx, 2.1, z), const V3(.12, 4.2, 1.3), const Color(0xFF3B4C6E), contorno: false));
      }
      for (var n = 0; n < 4; n++) {
        final o = niveis[n];
        final h = .25 + .6 * o;
        caixas.add(Caixa(V3(x, .15 + n * 1.02 + h / 2, z), V3(3.0, h, 1.15), _corNivel(o), id: id));
      }
    }
  }

  // docas de carga
  for (var d = 0; d < 3; d++) {
    final x = -6.0 + d * 6;
    caixas.add(Caixa(V3(x, 1.4, meiaZ - .3), const V3(4, 2.8, .4), const Color(0xFF334767)));
    rotulos.add(Rotulo(V3(x, .2, meiaZ - 2), 'DOCA ${d + 1}', cor: Neon.ambar, pequeno: true));
  }

  // empilhadeira percorrendo o corredor principal
  linhas.add(const Linha(V3(-meiaX + 2, .05, meiaZ - 4), V3(meiaX - 2, .05, meiaZ - 4), Color(0x33FBBF24),
      largura: 6, veiculo: true));
  linhas.add(const Linha(V3(-meiaX + 2.6, .05, -meiaZ + 1), V3(-meiaX + 2.6, .05, meiaZ - 4), Color(0x22FBBF24),
      largura: 5, veiculo: true, fase: .8));

  // contorno do galpão (wireframe)
  final cantos = [V3(-meiaX, 0, -meiaZ), V3(meiaX, 0, -meiaZ), V3(meiaX, 0, meiaZ), V3(-meiaX, 0, meiaZ)];
  final cor = Neon.ciano.withValues(alpha: .45);
  for (var i = 0; i < 4; i++) {
    final a = cantos[i], b = cantos[(i + 1) % 4];
    linhas.add(Linha(a, b, cor, largura: 1.6));
    linhas.add(Linha(a + const V3(0, altura, 0), b + const V3(0, altura, 0), cor, largura: 1.2));
    linhas.add(Linha(a, a + const V3(0, altura, 0), cor, largura: 1.2));
  }

  rotulos.add(Rotulo(const V3(0, altura + 2.5, -meiaZ), 'Estoque ${u.nome}',
      sub: '${u.descricao} · ${milhar(u.areaM2)} m²', cor: u.cor));

  return CenaInterior(
      Cena(caixas: caixas, linhas: linhas, rotulos: rotulos, chao: 30, grade: 2.5, corGrade: const Color(0xFF14213D)),
      racks);
}

// ---------------- Monitoramento de acessos ----------------

/// Mapa com colunas 3D proporcionais às entradas de cada unidade no período
/// (ciano = pessoas cadastradas, vermelho = desconhecidos).
Cena cenaMonitoramento(Map<String, int> entradas, Map<String, int> desconhecidos) {
  final caixas = <Caixa>[...cidadeBase];
  final rotulos = <Rotulo>[];
  final maximo = entradas.values.fold(0, (a, b) => a > b ? a : b);
  const base = Color(0xFF0F1B33);

  for (final u in unidades) {
    final n = entradas[u.id] ?? 0;
    final desc = desconhecidos[u.id] ?? 0;
    final intensidade = maximo == 0 ? 0.0 : n / maximo;
    final escala = .7 + u.areaM2 / 5000 * .6;
    final w = 9 * escala, d = 6.5 * escala;
    final corGalpao = n == 0 ? const Color(0xFF1C2944) : Color.lerp(base, Neon.ciano, .35 + .4 * intensidade)!;

    caixas.add(Caixa(V3(u.x, .1, u.z), V3(w + 4, .2, d + 4), n == 0 ? Neon.borda : Neon.ciano,
        opacidade: n == 0 ? .15 : .12 + .15 * intensidade));
    caixas.add(Caixa(V3(u.x, 1.8, u.z), V3(w, 3.6, d), corGalpao, id: u.id));

    // coluna: altura proporcional às entradas; desconhecidos empilhados no topo em vermelho
    final alturaTotal = n == 0 ? 0.0 : 1.5 + 16 * intensidade;
    final hDesc = n == 0 ? 0.0 : alturaTotal * desc / n;
    final hConh = alturaTotal - hDesc;
    if (hConh > 0) {
      caixas.add(Caixa(V3(u.x, 3.6 + hConh / 2, u.z), V3(2.4, hConh, 2.4), Neon.ciano, id: u.id, opacidade: .92));
    }
    if (hDesc > 0) {
      caixas.add(Caixa(V3(u.x, 3.6 + hConh + hDesc / 2, u.z), V3(2.4, hDesc, 2.4), Neon.vermelho,
          id: u.id, opacidade: .92, pulsar: true));
    }

    rotulos.add(Rotulo(
      V3(u.x, 3.6 + alturaTotal + 3, u.z),
      u.nome,
      sub: n == 0
          ? 'Sem entradas no período'
          : '$n entrada${n == 1 ? '' : 's'}${desc > 0 ? ' · $desc desconhecido${desc == 1 ? '' : 's'}' : ''}',
      cor: n == 0 ? Neon.textoSec : (desc > 0 ? Neon.vermelho : Neon.ciano),
      id: u.id,
    ));
  }
  return Cena(caixas: caixas, rotulos: rotulos, chao: 60, grade: 5);
}
