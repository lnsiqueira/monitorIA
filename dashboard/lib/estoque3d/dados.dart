import 'package:material_ui/material_ui.dart';

/// Dados fixos das unidades (MVP). Depois podem vir de uma API/ERP.
class ItemCritico {
  final String nome;
  final int atual;
  final int minimo;
  const ItemCritico(this.nome, this.atual, this.minimo);
}

class Unidade {
  final String id;
  final String nome;
  final String descricao;
  final double x, z; // posição no mapa 3D
  final int areaM2;
  final int skus;
  final int unidades;
  final int capacidade;
  final double valorMi; // R$ milhões
  final int giroDias;
  final List<int> entradas; // últimos 7 dias
  final List<int> saidas;
  final Map<String, double> categorias; // % do estoque
  final List<ItemCritico> criticos;

  const Unidade({
    required this.id,
    required this.nome,
    required this.descricao,
    required this.x,
    required this.z,
    required this.areaM2,
    required this.skus,
    required this.unidades,
    required this.capacidade,
    required this.valorMi,
    required this.giroDias,
    required this.entradas,
    required this.saidas,
    required this.categorias,
    required this.criticos,
  });

  double get ocupacao => unidades / capacidade;
  Color get cor => corOcupacao(ocupacao);
  String get statusTexto => ocupacao >= .9 ? 'Crítico' : ocupacao >= .8 ? 'Atenção' : 'Saudável';
}

class Neon {
  static const fundo = Color(0xFF070D1A);
  static const painel = Color(0xFF0E1729);
  static const painel2 = Color(0xFF13203A);
  static const borda = Color(0xFF1E2D4D);
  static const ciano = Color(0xFF22D3EE);
  static const verde = Color(0xFF34D399);
  static const ambar = Color(0xFFFBBF24);
  static const vermelho = Color(0xFFF87171);
  static const roxo = Color(0xFFA78BFA);
  static const texto = Color(0xFFE2E8F0);
  static const textoSec = Color(0xFF8193B2);
}

Color corOcupacao(double o) => o >= .9 ? Neon.vermelho : o >= .8 ? Neon.ambar : Neon.verde;

const unidades = <Unidade>[
  Unidade(
    id: 'lapa',
    nome: 'Lapa',
    descricao: 'CD Zona Oeste',
    x: -34,
    z: -22,
    areaM2: 4200,
    skus: 1240,
    unidades: 38450,
    capacidade: 45000,
    valorMi: 4.8,
    giroDias: 18,
    entradas: [820, 940, 760, 1100, 980, 430, 210],
    saidas: [910, 870, 990, 1040, 1120, 520, 180],
    categorias: {'Eletrônicos': .32, 'Ferramentas': .24, 'Embalagens': .18, 'Limpeza': .14, 'Escritório': .12},
    criticos: [ItemCritico('Fita adesiva 48mm', 42, 300), ItemCritico('Parafusadeira 12V', 8, 40)],
  ),
  Unidade(
    id: 'pompeia',
    nome: 'Pompeia',
    descricao: 'Loja + estoque',
    x: -14,
    z: -6,
    areaM2: 2800,
    skus: 860,
    unidades: 21300,
    capacidade: 30000,
    valorMi: 2.6,
    giroDias: 24,
    entradas: [410, 520, 380, 610, 450, 300, 120],
    saidas: [380, 470, 420, 560, 500, 340, 150],
    categorias: {'Escritório': .30, 'Limpeza': .26, 'Embalagens': .20, 'Eletrônicos': .14, 'Ferramentas': .10},
    criticos: [ItemCritico('Papel A4 (caixa)', 25, 120)],
  ),
  Unidade(
    id: 'saude',
    nome: 'Saúde',
    descricao: 'CD Zona Sul',
    x: 26,
    z: 18,
    areaM2: 3500,
    skus: 1020,
    unidades: 33900,
    capacidade: 36000,
    valorMi: 3.9,
    giroDias: 31,
    entradas: [990, 1200, 1050, 1310, 1180, 640, 260],
    saidas: [720, 810, 760, 880, 830, 410, 160],
    categorias: {'Ferramentas': .34, 'Eletrônicos': .28, 'Limpeza': .16, 'Embalagens': .12, 'Escritório': .10},
    criticos: [
      ItemCritico('Luva nitrílica M', 60, 500),
      ItemCritico('Cabo HDMI 2m', 14, 80),
      ItemCritico('Detergente 5L', 30, 150),
    ],
  ),
  Unidade(
    id: 'granja',
    nome: 'Granja',
    descricao: 'CD principal',
    x: -4,
    z: 34,
    areaM2: 5000,
    skus: 1480,
    unidades: 41200,
    capacidade: 60000,
    valorMi: 5.3,
    giroDias: 15,
    entradas: [1400, 1520, 1380, 1650, 1590, 820, 300],
    saidas: [1350, 1490, 1420, 1600, 1700, 900, 340],
    categorias: {'Embalagens': .28, 'Eletrônicos': .25, 'Ferramentas': .20, 'Escritório': .15, 'Limpeza': .12},
    criticos: [ItemCritico('Caixa papelão G', 120, 800)],
  ),
];

Unidade? unidadePorId(String? id) {
  for (final u in unidades) {
    if (u.id == id) return u;
  }
  return null;
}

String moedaMi(double mi) => 'R\$ ${mi.toStringAsFixed(1).replaceAll('.', ',')} mi';

String milhar(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}
