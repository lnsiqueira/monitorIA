import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Dados vêm do Firebase (Firestore). O monitor Python (monitorar.py) grava as entradas;
/// o dashboard lê em tempo real, marca alertas como vistos e registra auditoria.
final _fs = FirebaseFirestore.instance;

DateTime _data(dynamic v) => v is Timestamp ? v.toDate() : DateTime.fromMillisecondsSinceEpoch(0);
String? _texto(dynamic v) => v is Timestamp ? v.toDate().toString().substring(0, 19) : v as String?;

class Evento {
  final int id;
  final DateTime dataHora;
  final String camera;
  final String local;
  final int? pessoaId;
  final String pessoaNome;
  final double? similaridade;
  String? visualizadoEm;
  String? visualizadoPor;

  Evento.fromDoc(Map<String, dynamic> j)
      : id = (j['id'] as num).toInt(),
        dataHora = _data(j['data_hora']),
        camera = j['camera'] ?? '',
        local = j['local'] ?? '',
        pessoaId = (j['pessoa_id'] as num?)?.toInt(),
        pessoaNome = j['pessoa_nome'] ?? 'Desconhecido',
        similaridade = (j['similaridade'] as num?)?.toDouble(),
        visualizadoEm = _texto(j['visualizado_em']),
        visualizadoPor = j['visualizado_por'];

  bool get conhecido => pessoaId != null;
  bool get visto => visualizadoEm != null;
}

class Auditoria {
  final String id;
  final DateTime dataHora;
  final String tipo;
  final String descricao;
  final String usuario;
  final int? eventoId;

  Auditoria.fromDoc(String docId, Map<String, dynamic> j)
      : id = docId,
        dataHora = _data(j['data_hora']),
        tipo = j['tipo'] ?? '',
        descricao = j['descricao'] ?? '',
        usuario = j['usuario'] ?? '',
        eventoId = (j['evento_id'] as num?)?.toInt();
}

DateTime _inicioDia(String d) => DateTime.parse(d);
DateTime _fimDia(String d) => DateTime.parse(d).add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1));

class Api {
  /// Entradas no período (datas 'AAAA-MM-DD'), mais recentes primeiro.
  static Future<List<Evento>> eventos({String? inicio, String? fim, String? pessoa, int limite = 500}) async {
    Query<Map<String, dynamic>> q = _fs.collection('eventos');
    if (inicio != null && inicio.isNotEmpty) q = q.where('data_hora', isGreaterThanOrEqualTo: _inicioDia(inicio));
    if (fim != null && fim.isNotEmpty) q = q.where('data_hora', isLessThanOrEqualTo: _fimDia(fim));
    final snap = await q.orderBy('data_hora', descending: true).limit(limite).get();
    var lista = snap.docs.map((d) => Evento.fromDoc(d.data())).toList();
    if (pessoa != null && pessoa.isNotEmpty) {
      lista = lista.where((e) => e.pessoaNome.toLowerCase().contains(pessoa.toLowerCase())).toList();
    }
    return lista;
  }

  static Future<List<Auditoria>> auditoria({String? inicio, String? fim, String? tipo, String? busca}) async {
    Query<Map<String, dynamic>> q = _fs.collection('auditoria');
    if (inicio != null && inicio.isNotEmpty) q = q.where('data_hora', isGreaterThanOrEqualTo: _inicioDia(inicio));
    if (fim != null && fim.isNotEmpty) q = q.where('data_hora', isLessThanOrEqualTo: _fimDia(fim));
    final snap = await q.orderBy('data_hora', descending: true).limit(3000).get();
    return snap.docs
        .map((d) => Auditoria.fromDoc(d.id, d.data()))
        .where((a) => tipo == null || a.tipo == tipo)
        .where((a) => busca == null || busca.isEmpty || a.descricao.toLowerCase().contains(busca.toLowerCase()))
        .toList();
  }

  static Future<void> auditar(String tipo, String descricao, {int? eventoId}) async {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null) return;
    await _fs.collection('auditoria').add({
      'data_hora': FieldValue.serverTimestamp(),
      'tipo': tipo,
      'descricao': descricao,
      'usuario': u.email,
      'evento_id': eventoId,
      'origem': 'dashboard',
    });
  }
}

/// Fotos guardadas em miniatura (base64) no Firestore, carregadas sob demanda e mantidas em cache.
class Fotos {
  static final _cache = <String, Future<Uint8List?>>{};

  static Future<Uint8List?> _buscar(String colecao, int id) => _cache.putIfAbsent('$colecao/$id', () async {
        final d = await _fs.collection(colecao).doc('$id').get();
        final b64 = d.data()?['b64'] as String?;
        return b64 == null ? null : base64Decode(b64);
      });

  static Future<Uint8List?> evento(int id) => _buscar('fotos', id);
  static Future<Uint8List?> pessoa(int id) => _buscar('fotos_pessoas', id);
}

/// Estado do app: entradas em tempo real (Firestore), status do monitor e usuário logado.
class MonitorStore extends ChangeNotifier {
  final List<Evento> eventos = []; // mais recente primeiro
  Map<String, dynamic> status = {};
  bool conectado = false;
  final _novos = StreamController<Evento>.broadcast();
  Stream<Evento> get novosEventos => _novos.stream;

  StreamSubscription? _subEventos, _subStatus;
  Timer? _relogio;
  bool _primeiraCarga = true;

  String get operador => FirebaseAuth.instance.currentUser?.email ?? '';

  void iniciar() {
    _primeiraCarga = true;
    _subEventos = _fs
        .collection('eventos')
        .orderBy('data_hora', descending: true)
        .limit(1000)
        .snapshots(includeMetadataChanges: true)
        .listen((snap) {
      conectado = !snap.metadata.isFromCache;
      eventos
        ..clear()
        ..addAll(snap.docs.map((d) => Evento.fromDoc(d.data())));
      if (!_primeiraCarga) {
        for (final ch in snap.docChanges) {
          if (ch.type == DocumentChangeType.added && !snap.metadata.hasPendingWrites) {
            _novos.add(Evento.fromDoc(ch.doc.data()!));
          }
        }
      }
      _primeiraCarga = false;
      notifyListeners();
    }, onError: (_) {
      conectado = false;
      notifyListeners();
    });
    _subStatus = _fs.collection('status').doc('monitor').snapshots().listen((d) {
      status = _calcularStatus(d.data());
      notifyListeners();
    });
    // o "online" depende da idade do último batimento: reavalia periodicamente
    _relogio = Timer.periodic(const Duration(seconds: 10), (_) {
      status = _calcularStatus(status['_bruto']);
      notifyListeners();
    });
  }

  void parar() {
    _subEventos?.cancel();
    _subStatus?.cancel();
    _relogio?.cancel();
    eventos.clear();
    status = {};
  }

  static Map<String, dynamic> _calcularStatus(Map<String, dynamic>? d) {
    if (d == null) return {'estado': 'nunca iniciado', 'online': false};
    final visto = _data(d['atualizado_em']);
    var estado = d['estado'] as String? ?? 'parado';
    if (estado == 'monitorando' && DateTime.now().difference(visto).inSeconds > 30) estado = 'sem sinal';
    return {...d, 'estado': estado, 'online': estado == 'monitorando', '_bruto': d};
  }

  Future<void> recarregar() async {
    // o Firestore já é tempo real; força apenas reavaliar o status
    status = _calcularStatus(status['_bruto']);
    notifyListeners();
  }

  int get naoLidos => eventos.where((e) => !e.visto).length;

  Future<void> marcarVistos(Iterable<Evento> lista) async {
    final pendentes = lista.where((e) => !e.visto).toList();
    if (pendentes.isEmpty || operador.isEmpty) return;
    final agora = DateTime.now();
    final lote = _fs.batch();
    for (final e in pendentes) {
      e.visualizadoEm = agora.toString().substring(0, 19);
      e.visualizadoPor = operador;
      lote.update(_fs.collection('eventos').doc('${e.id}'), {
        'visualizado_em': Timestamp.fromDate(agora),
        'visualizado_por': operador,
      });
      lote.set(_fs.collection('auditoria').doc(), {
        'data_hora': FieldValue.serverTimestamp(),
        'tipo': 'alerta_visualizado',
        'descricao': 'Alerta de ${e.pessoaNome} (${e.dataHora.toString().substring(0, 19)}) visualizado no dashboard',
        'usuario': operador,
        'evento_id': e.id,
        'origem': 'dashboard',
      });
    }
    notifyListeners();
    try {
      await lote.commit();
    } catch (_) {}
  }

  @override
  void dispose() {
    parar();
    _novos.close();
    super.dispose();
  }
}
