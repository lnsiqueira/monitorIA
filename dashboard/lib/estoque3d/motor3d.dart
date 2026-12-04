// Motor 3D leve, sem dependências: câmera orbital (360°), caixas sombreadas,
// linhas, rótulos e seleção por clique. Desenha com CustomPainter (web e macOS).
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

class V3 {
  final double x, y, z;
  const V3(this.x, this.y, this.z);
  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double s) => V3(x * s, y * s, z * s);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get comprimento => math.sqrt(dot(this));
  V3 get normal {
    final l = comprimento;
    return l == 0 ? this : this * (1 / l);
  }

  static V3 lerp(V3 a, V3 b, double t) => a + (b - a) * t;
}

class Camera {
  V3 alvo;
  double yaw; // giro horizontal (rad)
  double pitch; // inclinação (rad)
  double dist;
  Camera({required this.alvo, this.yaw = .6, this.pitch = .7, this.dist = 90});

  Camera copia() => Camera(alvo: alvo, yaw: yaw, pitch: pitch, dist: dist);

  V3 get posicao => alvo +
      V3(math.cos(pitch) * math.sin(yaw), math.sin(pitch), math.cos(pitch) * math.cos(yaw)) * dist;

  void aproximar(Camera meta, double t) {
    alvo = V3.lerp(alvo, meta.alvo, t);
    var dy = (meta.yaw - yaw) % (2 * math.pi);
    if (dy > math.pi) dy -= 2 * math.pi; // menor caminho
    yaw += dy * t;
    pitch += (meta.pitch - pitch) * t;
    dist += (meta.dist - dist) * t;
  }
}

class Caixa {
  final V3 centro;
  final V3 tamanho;
  final Color cor;
  final String? id;
  final double opacidade;
  final bool contorno;
  final bool pulsar;
  const Caixa(this.centro, this.tamanho, this.cor,
      {this.id, this.opacidade = 1, this.contorno = true, this.pulsar = false});
}

class Linha {
  final V3 a, b;
  final Color cor;
  final double largura;
  final bool veiculo; // desenha um ponto se movendo de a até b
  final double fase;
  const Linha(this.a, this.b, this.cor, {this.largura = 1.5, this.veiculo = false, this.fase = 0});
}

class Rotulo {
  final V3 pos;
  final String titulo;
  final String? sub;
  final Color cor;
  final String? id;
  final bool haste; // linha até o chão
  final bool pequeno;
  const Rotulo(this.pos, this.titulo,
      {this.sub, this.cor = Colors.white, this.id, this.haste = false, this.pequeno = false});
}

class Cena {
  final List<Caixa> caixas;
  final List<Linha> linhas;
  final List<Rotulo> rotulos;
  final double chao; // meia-largura do piso
  final double grade; // espaçamento da grade
  final Color corGrade;
  const Cena({
    this.caixas = const [],
    this.linhas = const [],
    this.rotulos = const [],
    this.chao = 60,
    this.grade = 6,
    this.corGrade = const Color(0xFF1B2A4A),
  });
}

/// Estado do visualizador: cena, câmera atual/meta, seleção e animação.
class Visor3D extends ChangeNotifier {
  Cena cena;
  Camera camera;
  Camera meta;
  String? selecionado;
  String? sobMouse;
  bool autoGiro = true;
  double tempo = 0;
  double _ocioso = 0;
  final List<(Path, String)> _alvosClique = [];

  Visor3D(this.cena, Camera inicial)
      : camera = inicial.copia(),
        meta = inicial.copia();

  void tick(double dt) {
    tempo += dt;
    _ocioso += dt;
    if (autoGiro && _ocioso > 4) meta.yaw += dt * .07;
    camera.aproximar(meta, 1 - math.exp(-dt * 4.5));
    notifyListeners();
  }

  void interagiu() => _ocioso = 0;

  void irPara(Camera c) {
    meta = c;
    interagiu();
  }

  void girar(double dx, double dy) {
    interagiu();
    meta.yaw -= dx * .008;
    meta.pitch = (meta.pitch + dy * .006).clamp(.12, 1.45);
  }

  void zoom(double fator) {
    interagiu();
    meta.dist = (meta.dist * fator).clamp(8, 160);
  }

  String? idEm(Offset p) {
    for (final (path, id) in _alvosClique.reversed) {
      if (path.contains(p)) return id;
    }
    return null;
  }
}

class _Proj {
  final V3 c, r, u, f;
  final double foco, cx, cy;
  static const perto = .5;

  factory _Proj(Camera cam, Size s) {
    final c = cam.posicao;
    final f = (cam.alvo - c).normal;
    var r = f.cross(const V3(0, 1, 0)).normal;
    if (r.comprimento == 0) r = const V3(1, 0, 0);
    final u = r.cross(f);
    // em tela em pé (celular) a largura limita o zoom, para a cena não sair pelas laterais
    return _Proj._(c, r, u, f, math.min(s.height, s.width * .95) * 1.1, s.width / 2, s.height / 2);
  }
  _Proj._(this.c, this.r, this.u, this.f, this.foco, this.cx, this.cy);

  V3 vista(V3 p) {
    final v = p - c;
    return V3(v.dot(r), v.dot(u), v.dot(f));
  }

  Offset tela(V3 v) => Offset(cx + v.x * foco / v.z, cy - v.y * foco / v.z);

  /// Segmento recortado no plano próximo; null se estiver atrás da câmera.
  (Offset, Offset)? segmento(V3 a, V3 b) {
    var va = vista(a), vb = vista(b);
    if (va.z < perto && vb.z < perto) return null;
    if (va.z < perto) va = V3.lerp(va, vb, (perto - va.z) / (vb.z - va.z));
    if (vb.z < perto) vb = V3.lerp(vb, va, (perto - vb.z) / (va.z - vb.z));
    return (tela(va), tela(vb));
  }
}

const _luz = V3(.35, 1, .25);

class _Face {
  final List<Offset> pts;
  final double prof;
  final Color cor;
  final Caixa caixa;
  _Face(this.pts, this.prof, this.cor, this.caixa);
}

class Pintor3D extends CustomPainter {
  final Visor3D v;
  Pintor3D(this.v) : super(repaint: v);

  static final _luzN = _luz.normal;
  static const _normais = [V3(1, 0, 0), V3(-1, 0, 0), V3(0, 1, 0), V3(0, 0, 1), V3(0, 0, -1)];

  @override
  void paint(Canvas canvas, Size size) {
    final cena = v.cena;
    final p = _Proj(v.camera, size);
    final camPos = v.camera.posicao;
    v._alvosClique.clear();

    // grade do piso
    final g = Paint()
      ..color = cena.corGrade
      ..strokeWidth = 1;
    for (var k = -cena.chao; k <= cena.chao + .01; k += cena.grade) {
      for (final s in [
        p.segmento(V3(k, 0, -cena.chao), V3(k, 0, cena.chao)),
        p.segmento(V3(-cena.chao, 0, k), V3(cena.chao, 0, k)),
      ]) {
        if (s != null) canvas.drawLine(s.$1, s.$2, g);
      }
    }

    // linhas (rotas, contornos) + veículos
    for (final l in cena.linhas) {
      final s = p.segmento(l.a, l.b);
      if (s == null) continue;
      canvas.drawLine(
          s.$1,
          s.$2,
          Paint()
            ..color = l.cor
            ..strokeWidth = l.largura
            ..strokeCap = StrokeCap.round);
      if (l.veiculo) {
        final t = ((v.tempo * .12 + l.fase) % 2);
        final pos = V3.lerp(l.a, l.b, t < 1 ? t : 2 - t);
        final vv = p.vista(pos + const V3(0, .4, 0));
        if (vv.z > _Proj.perto) {
          final o = p.tela(vv);
          final raio = (p.foco / vv.z * .55).clamp(2.0, 9.0);
          canvas.drawCircle(o, raio * 2.2, Paint()..color = l.cor.withValues(alpha: .25));
          canvas.drawCircle(o, raio, Paint()..color = Colors.white);
        }
      }
    }

    // faces das caixas, ordenadas da mais distante para a mais próxima
    final faces = <_Face>[];
    for (final cx in cena.caixas) {
      final h = cx.tamanho * .5;
      final c = cx.centro;
      for (final n in _normais) {
        final centroFace = c + V3(n.x * h.x, n.y * h.y, n.z * h.z);
        if (n.dot(camPos - centroFace) <= 0) continue; // face de costas
        final vs = _cantos(c, h, n);
        final vistas = vs.map(p.vista).toList();
        if (vistas.any((q) => q.z < _Proj.perto)) continue;
        final luz = .38 + .62 * math.max(0, n.dot(_luzN));
        faces.add(_Face(vistas.map(p.tela).toList(), (centroFace - camPos).comprimento,
            Color.lerp(Colors.black, cx.cor, luz)!, cx));
      }
    }
    faces.sort((a, b) => b.prof.compareTo(a.prof));

    final pulso = .5 + .5 * math.sin(v.tempo * 3);
    for (final f in faces) {
      final cx = f.caixa;
      final sel = cx.id != null && (cx.id == v.selecionado || cx.id == v.sobMouse);
      var op = cx.opacidade * (cx.pulsar ? (.35 + .45 * pulso) : 1);
      final path = Path()..addPolygon(f.pts, true);
      var cor = f.cor;
      if (sel) cor = Color.lerp(cor, Colors.white, cx.id == v.selecionado ? .35 : .18)!;
      canvas.drawPath(path, Paint()..color = cor.withValues(alpha: op));
      if (cx.contorno) {
        canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = sel ? 2 : .8
              ..color = (sel ? Colors.white : Color.lerp(cx.cor, Colors.white, .3)!)
                  .withValues(alpha: sel ? .9 : .35 * op));
      }
      if (cx.id != null) v._alvosClique.add((path, cx.id!));
    }

    // rótulos (mais distantes primeiro)
    final rots = cena.rotulos
        .map((r) => (r, p.vista(r.pos)))
        .where((e) => e.$2.z > _Proj.perto)
        .toList()
      ..sort((a, b) => b.$2.z.compareTo(a.$2.z));
    for (final (r, vv) in rots) {
      _rotulo(canvas, p, r, vv);
    }
  }

  List<V3> _cantos(V3 c, V3 h, V3 n) {
    V3 q(double a, double b, double d) => c + V3(a * h.x, b * h.y, d * h.z);
    if (n.x != 0) return [q(n.x, -1, -1), q(n.x, 1, -1), q(n.x, 1, 1), q(n.x, -1, 1)];
    if (n.y != 0) return [q(-1, n.y, -1), q(1, n.y, -1), q(1, n.y, 1), q(-1, n.y, 1)];
    return [q(-1, -1, n.z), q(1, -1, n.z), q(1, 1, n.z), q(-1, 1, n.z)];
  }

  void _rotulo(Canvas canvas, _Proj p, Rotulo r, V3 vv) {
    final o = p.tela(vv);
    if (r.haste) {
      final s = p.segmento(r.pos, V3(r.pos.x, 0, r.pos.z));
      if (s != null) {
        canvas.drawLine(s.$1, s.$2, Paint()
          ..color = r.cor.withValues(alpha: .5)
          ..strokeWidth = 1.2);
      }
    }
    final sel = r.id != null && (r.id == v.selecionado || r.id == v.sobMouse);
    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(children: [
        TextSpan(
            text: r.titulo,
            style: TextStyle(
                color: r.pequeno ? r.cor : Colors.white,
                fontSize: r.pequeno ? 11 : 13.5,
                fontWeight: FontWeight.w600,
                letterSpacing: r.pequeno ? .8 : 0)),
        if (r.sub != null)
          TextSpan(text: '\n${r.sub}', style: TextStyle(color: r.cor, fontSize: 11, height: 1.4)),
      ]),
    )..layout();
    if (r.pequeno) {
      tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
      return;
    }
    final ret = RRect.fromRectAndRadius(
        Rect.fromCenter(center: o - Offset(0, tp.height / 2 + 10), width: tp.width + 22, height: tp.height + 12),
        const Radius.circular(8));
    canvas.drawRRect(ret, Paint()..color = const Color(0xE60B1426));
    canvas.drawRRect(
        ret,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sel ? 2 : 1
          ..color = r.cor.withValues(alpha: sel ? 1 : .6));
    canvas.drawCircle(o, 3.5, Paint()..color = r.cor);
    tp.paint(canvas, ret.outerRect.topLeft + const Offset(11, 6));
    if (r.id != null) v._alvosClique.add((Path()..addRRect(ret), r.id!));
  }

  @override
  bool shouldRepaint(covariant Pintor3D old) => old.v != v;
}

/// Widget do visualizador: arrastar gira 360°, roda do mouse/pinça faz zoom, clique seleciona.
class Visor3DWidget extends StatefulWidget {
  final Visor3D visor;
  final ValueChanged<String?> aoClicar;
  const Visor3DWidget({super.key, required this.visor, required this.aoClicar});

  @override
  State<Visor3DWidget> createState() => _Visor3DWidgetState();
}

class _Visor3DWidgetState extends State<Visor3DWidget> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _ultimo = Duration.zero;
  double _distInicial = 1;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((t) {
      final dt = ((t - _ultimo).inMicroseconds / 1e6).clamp(0.0, .05);
      _ultimo = t;
      widget.visor.tick(dt);
    })
      ..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.visor;
    return Listener(
      onPointerSignal: (e) {
        if (e is PointerScrollEvent) v.zoom(e.scrollDelta.dy > 0 ? 1.1 : 1 / 1.1);
      },
      child: MouseRegion(
        cursor: v.sobMouse != null ? SystemMouseCursors.click : SystemMouseCursors.grab,
        onHover: (e) {
          final id = v.idEm(e.localPosition);
          if (id != v.sobMouse) setState(() => v.sobMouse = id);
        },
        onExit: (_) => v.sobMouse = null,
        child: GestureDetector(
          onScaleStart: (_) => _distInicial = v.meta.dist,
          onScaleUpdate: (d) {
            if (d.pointerCount > 1 || d.scale != 1) {
              v.interagiu();
              v.meta.dist = (_distInicial / d.scale).clamp(8, 160);
            }
            v.girar(d.focalPointDelta.dx, d.focalPointDelta.dy);
          },
          onTapUp: (d) => widget.aoClicar(v.idEm(d.localPosition)),
          child: CustomPaint(painter: Pintor3D(v), size: Size.infinite),
        ),
      ),
    );
  }
}
