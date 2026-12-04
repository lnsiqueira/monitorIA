"""Sincronização com o Firebase (Firestore) — o dashboard publicado lê daqui.

Ativa sozinho quando existe o arquivo da conta de serviço (FIREBASE_KEY, padrão firebase-key.json).
O SQLite local continua sendo gravado (cópia local / funciona sem internet).
Os envios rodam numa fila em segundo plano para não travar o reconhecimento.

Coleções:
  eventos/{id}         entrada (sem a foto)
  fotos/{id}           foto da entrada em miniatura (base64), carregada sob demanda
  pessoas/{id}         pessoa cadastrada
  fotos_pessoas/{id}   foto do rosto cadastrado (base64)
  auditoria/{auto}     log de auditoria
  status/monitor       batimento do monitor (estado, câmera, local)
"""
import atexit
import base64
import logging
import queue
import threading
from datetime import datetime
from pathlib import Path

import cv2

from . import config

log = logging.getLogger("nuvem")
_fila: "queue.Queue | None" = None
_db = None


def _iniciar():
    global _db, _fila
    if _fila is not None or not config.FIREBASE_KEY.exists():
        return
    try:
        import firebase_admin
        from firebase_admin import credentials, firestore

        if not firebase_admin._apps:
            firebase_admin.initialize_app(credentials.Certificate(str(config.FIREBASE_KEY)))
        _db = firestore.client()
    except Exception as e:  # noqa: BLE001
        log.error("Firebase desativado (falha ao iniciar): %s", e)
        return
    _fila = queue.Queue()
    threading.Thread(target=_trabalhador, daemon=True).start()
    atexit.register(lambda: _fila.join())  # scripts curtos (cadastrar.py) esperam o envio terminar
    log.info("Firebase ativo: projeto %s", _db.project)


def ativo() -> bool:
    _iniciar()
    return _fila is not None


def _trabalhador():
    while True:
        tarefa = _fila.get()
        try:
            tarefa()
        except Exception as e:  # noqa: BLE001
            log.error("Falha ao enviar ao Firebase: %s", e)
        finally:
            _fila.task_done()


def _enfileirar(f):
    if ativo():
        _fila.put(f)


def _ts(txt: str | None):
    return datetime.strptime(txt, "%Y-%m-%d %H:%M:%S").astimezone() if txt else None


def _miniatura(caminho: str | None, largura: int) -> str | None:
    if not caminho or not Path(caminho).exists():
        return None
    img = cv2.imread(caminho)
    if img is None:
        return None
    h, w = img.shape[:2]
    if w > largura:
        img = cv2.resize(img, (largura, int(h * largura / w)))
    ok, buf = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, 72])
    return base64.b64encode(buf.tobytes()).decode() if ok else None


# ---------- API usada pelo resto do sistema ----------

def evento(e: dict):
    """e = linha da tabela eventos."""
    def enviar():
        foto = _miniatura(e["foto"], 640)
        if foto:
            _db.collection("fotos").document(str(e["id"])).set({"b64": foto})
        _db.collection("eventos").document(str(e["id"])).set({
            "id": e["id"],
            "data_hora": _ts(e["data_hora"]),
            "camera": e["camera"],
            "local": e["local"],
            "pessoa_id": e["pessoa_id"],
            "pessoa_nome": e["pessoa_nome"],
            "similaridade": e["similaridade"],
            "alerta_enviado": bool(e.get("alerta_enviado")),
            "visualizado_em": _ts(e.get("visualizado_em")),
            "visualizado_por": e.get("visualizado_por"),
            "tem_foto": foto is not None,
        })
    _enfileirar(enviar)


def auditoria(a: dict):
    def enviar():
        _db.collection("auditoria").document(f"local-{a['id']}").set({
            "data_hora": _ts(a["data_hora"]),
            "tipo": a["tipo"],
            "descricao": a["descricao"],
            "usuario": a["usuario"],
            "evento_id": a["evento_id"],
            "origem": "monitor",
        })
    _enfileirar(enviar)


def pessoa(p: dict, foto: str | None):
    def enviar():
        _db.collection("pessoas").document(str(p["id"])).set({
            "id": p["id"], "nome": p["nome"], "criado_em": _ts(p["criado_em"]),
        }, merge=True)
        b64 = _miniatura(foto, 200)
        if b64:
            _db.collection("fotos_pessoas").document(str(p["id"])).set({"b64": b64})
    _enfileirar(enviar)


def remover_pessoa(pessoa_id: int):
    def enviar():
        _db.collection("pessoas").document(str(pessoa_id)).delete()
        _db.collection("fotos_pessoas").document(str(pessoa_id)).delete()
    _enfileirar(enviar)


def remover_eventos(ids: list[int]):
    def enviar():
        for i in ids:
            _db.collection("eventos").document(str(i)).delete()
            _db.collection("fotos").document(str(i)).delete()
    _enfileirar(enviar)


def status(dados: dict):
    def enviar():
        _db.collection("status").document("monitor").set({**dados, "atualizado_em": _ts(dados["atualizado_em"])})
    _enfileirar(enviar)
