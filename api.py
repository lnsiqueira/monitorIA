"""API do dashboard: eventos em tempo real (WebSocket), fotos, pessoas e log de auditoria.

Uso:  .venv/bin/uvicorn api:app --host 0.0.0.0 --port 8000
Se o dashboard Flutter estiver compilado (dashboard/build/web), ele é servido em http://localhost:8000
"""
import asyncio
import csv
import io
import json
from datetime import datetime, timedelta
from pathlib import Path

from fastapi import FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from monitor import config, db

ROOT = Path(__file__).resolve().parent
WEB_BUILD = ROOT / "dashboard" / "build" / "web"

db.iniciar()
app = FastAPI(title="Monitor API")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])


def _fim_do_dia(fim: str | None) -> str | None:
    return f"{fim} 23:59:59" if fim and len(fim) == 10 else fim


def status() -> dict:
    st = {"estado": "nunca iniciado"}
    if config.STATUS_PATH.exists():
        try:
            st = json.loads(config.STATUS_PATH.read_text())
            visto = datetime.strptime(st["atualizado_em"], "%Y-%m-%d %H:%M:%S")
            if st["estado"] not in ("parado", "erro_camera") and datetime.now() - visto > timedelta(seconds=30):
                st["estado"] = "sem_sinal"
        except (ValueError, KeyError):
            pass
    st["online"] = st.get("estado") == "monitorando"
    st["camera"] = st.get("camera", config.CAMERA_NAME)
    st["local"] = st.get("local", config.CAMERA_LOCATION)
    return st


# ---------- REST ----------

@app.get("/api/status")
def api_status():
    return status()


@app.get("/api/eventos")
def api_eventos(inicio: str | None = None, fim: str | None = None, pessoa: str | None = None,
                local: str | None = None, limite: int = 200, apos_id: int | None = None):
    return db.buscar_eventos(inicio, _fim_do_dia(fim), pessoa, local, min(limite, 5000), apos_id)


@app.get("/api/eventos/{evento_id}/foto")
def api_foto_evento(evento_id: int):
    e = db.evento(evento_id)
    if not e or not Path(e["foto"]).exists():
        raise HTTPException(404, "Foto não encontrada")
    return FileResponse(e["foto"], media_type="image/jpeg")


class Visualizacao(BaseModel):
    ids: list[int]
    usuario: str


@app.post("/api/eventos/visualizar")
def api_visualizar(v: Visualizacao):
    usuario = v.usuario.strip() or "anônimo"
    novos = db.marcar_visualizado(v.ids, usuario)
    for eid in novos:
        e = db.evento(eid)
        db.auditar("alerta_visualizado", f"Alerta de {e['pessoa_nome']} ({e['data_hora']}) visualizado no dashboard",
                   usuario, eid)
    return {"marcados": novos}


@app.get("/api/pessoas")
def api_pessoas():
    return db.listar_pessoas()


@app.get("/api/pessoas/{pessoa_id}/foto")
def api_foto_pessoa(pessoa_id: int):
    f = db.foto_pessoa(pessoa_id)
    if not f or not Path(f).exists():
        raise HTTPException(404, "Sem foto")
    return FileResponse(f, media_type="image/jpeg")


@app.get("/api/auditoria")
def api_auditoria(inicio: str | None = None, fim: str | None = None, tipo: str | None = None,
                  usuario: str | None = None, busca: str | None = None, limite: int = 500):
    return db.buscar_auditoria(inicio, _fim_do_dia(fim), tipo, usuario, busca, min(limite, 10000))


def _csv(linhas: list[dict], colunas: list[str], nome: str) -> StreamingResponse:
    buf = io.StringIO()
    buf.write("﻿")  # BOM: o Excel abre acentos corretamente
    w = csv.DictWriter(buf, fieldnames=colunas, extrasaction="ignore", delimiter=";")
    w.writeheader()
    w.writerows(linhas)
    return StreamingResponse(
        iter([buf.getvalue()]), media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="{nome}"'},
    )


@app.get("/api/export/eventos.csv")
def export_eventos(inicio: str | None = None, fim: str | None = None, pessoa: str | None = None,
                   usuario: str = "anônimo"):
    linhas = db.buscar_eventos(inicio, _fim_do_dia(fim), pessoa, None, 100000)
    db.auditar("exportacao", f"Exportou {len(linhas)} entrada(s) em CSV (período {inicio or 'início'} a {fim or 'hoje'})", usuario)
    cols = ["id", "data_hora", "pessoa_nome", "local", "camera", "similaridade", "alerta_enviado",
            "visualizado_em", "visualizado_por", "foto"]
    return _csv(linhas, cols, f"entradas_{datetime.now():%Y%m%d_%H%M}.csv")


@app.get("/api/export/auditoria.csv")
def export_auditoria(inicio: str | None = None, fim: str | None = None, tipo: str | None = None,
                     usuario: str = "anônimo"):
    linhas = db.buscar_auditoria(inicio, _fim_do_dia(fim), tipo, None, None, 100000)
    db.auditar("exportacao", f"Exportou {len(linhas)} registro(s) de auditoria em CSV", usuario)
    return _csv(linhas, ["id", "data_hora", "tipo", "descricao", "usuario", "evento_id"],
                f"auditoria_{datetime.now():%Y%m%d_%H%M}.csv")


# ---------- tempo real ----------

@app.websocket("/ws")
async def ws(websocket: WebSocket):
    """Envia {"tipo":"evento", "evento":{...}} a cada nova entrada e {"tipo":"status", ...} a cada 5s."""
    await websocket.accept()
    ultimo = db.ultimo_evento_id()
    ciclos = 0
    try:
        await websocket.send_json({"tipo": "status", "status": status()})
        while True:
            await asyncio.sleep(1)
            novos = await asyncio.to_thread(db.buscar_eventos, None, None, None, None, 100, ultimo)
            for e in reversed(novos):
                await websocket.send_json({"tipo": "evento", "evento": e})
                ultimo = max(ultimo, e["id"])
            ciclos += 1
            if ciclos % 5 == 0:
                await websocket.send_json({"tipo": "status", "status": status()})
    except (WebSocketDisconnect, RuntimeError):
        pass


# dashboard compilado (flutter build web) servido na raiz
if WEB_BUILD.exists():
    app.mount("/", StaticFiles(directory=WEB_BUILD, html=True), name="dashboard")
