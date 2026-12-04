"""Banco SQLite: pessoas cadastradas, seus rostos (embeddings) e eventos de entrada."""
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timedelta
from pathlib import Path

import numpy as np

from . import config, nuvem

SCHEMA = """
CREATE TABLE IF NOT EXISTS pessoas (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    nome TEXT NOT NULL UNIQUE,
    criado_em TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS rostos (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    pessoa_id INTEGER NOT NULL REFERENCES pessoas(id) ON DELETE CASCADE,
    embedding BLOB NOT NULL,
    foto TEXT
);
CREATE TABLE IF NOT EXISTS eventos (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    data_hora TEXT NOT NULL,
    camera TEXT NOT NULL,
    local TEXT NOT NULL,
    pessoa_id INTEGER REFERENCES pessoas(id) ON DELETE SET NULL,
    pessoa_nome TEXT NOT NULL,
    similaridade REAL,
    foto TEXT NOT NULL,
    alerta_enviado INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_eventos_data ON eventos(data_hora);
CREATE TABLE IF NOT EXISTS auditoria (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    data_hora TEXT NOT NULL,
    tipo TEXT NOT NULL,
    descricao TEXT NOT NULL,
    usuario TEXT NOT NULL DEFAULT 'sistema',
    evento_id INTEGER
);
CREATE INDEX IF NOT EXISTS idx_auditoria_data ON auditoria(data_hora);
"""

# colunas adicionadas depois da primeira versão (migração simples)
MIGRACOES = {
    "eventos": {
        "visualizado_em": "TEXT",
        "visualizado_por": "TEXT",
    },
}


@contextmanager
def conectar():
    conn = sqlite3.connect(config.DB_PATH, timeout=10)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    conn.execute("PRAGMA journal_mode = WAL")
    try:
        yield conn
        conn.commit()
    finally:
        conn.close()


def iniciar():
    with conectar() as c:
        c.executescript(SCHEMA)
        for tabela, colunas in MIGRACOES.items():
            existentes = {r["name"] for r in c.execute(f"PRAGMA table_info({tabela})")}
            for col, tipo in colunas.items():
                if col not in existentes:
                    c.execute(f"ALTER TABLE {tabela} ADD COLUMN {col} {tipo}")


def agora() -> str:
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")


# ---------- pessoas ----------

def cadastrar_rosto(nome: str, embedding: np.ndarray, foto: str | None) -> int:
    with conectar() as c:
        row = c.execute("SELECT id FROM pessoas WHERE nome = ?", (nome,)).fetchone()
        pid = row["id"] if row else c.execute(
            "INSERT INTO pessoas (nome, criado_em) VALUES (?, ?)", (nome, agora())
        ).lastrowid
        c.execute(
            "INSERT INTO rostos (pessoa_id, embedding, foto) VALUES (?, ?, ?)",
            (pid, embedding.astype(np.float32).tobytes(), foto),
        )
        p = dict(c.execute("SELECT * FROM pessoas WHERE id = ?", (pid,)).fetchone())
    nuvem.pessoa(p, foto)
    return pid


def carregar_rostos() -> list[tuple[int, str, np.ndarray]]:
    with conectar() as c:
        rows = c.execute(
            "SELECT p.id, p.nome, r.embedding FROM rostos r JOIN pessoas p ON p.id = r.pessoa_id"
        ).fetchall()
    return [(r["id"], r["nome"], np.frombuffer(r["embedding"], dtype=np.float32)) for r in rows]


def listar_pessoas() -> list[dict]:
    with conectar() as c:
        rows = c.execute(
            """SELECT p.id, p.nome, p.criado_em, COUNT(r.id) AS fotos,
                      (SELECT MAX(data_hora) FROM eventos e WHERE e.pessoa_id = p.id) AS ultima_entrada
               FROM pessoas p LEFT JOIN rostos r ON r.pessoa_id = p.id
               GROUP BY p.id ORDER BY p.nome"""
        ).fetchall()
    return [dict(r) for r in rows]


def remover_pessoa(nome: str) -> bool:
    with conectar() as c:
        fotos = c.execute(
            "SELECT r.foto FROM rostos r JOIN pessoas p ON p.id = r.pessoa_id WHERE p.nome = ?", (nome,)
        ).fetchall()
        row = c.execute("SELECT id FROM pessoas WHERE nome = ?", (nome,)).fetchone()
        n = c.execute("DELETE FROM pessoas WHERE nome = ?", (nome,)).rowcount
    if n:
        nuvem.remover_pessoa(row["id"])
        auditar("pessoa_removida", f"Cadastro de {nome} removido")
    for f in fotos:
        if f["foto"]:
            Path(f["foto"]).unlink(missing_ok=True)
    return n > 0


# ---------- eventos ----------

def registrar_evento(camera, local, pessoa_id, pessoa_nome, similaridade, foto) -> int:
    with conectar() as c:
        eid = c.execute(
            """INSERT INTO eventos (data_hora, camera, local, pessoa_id, pessoa_nome, similaridade, foto)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (agora(), camera, local, pessoa_id, pessoa_nome, similaridade, foto),
        ).lastrowid
    nuvem.evento(evento(eid))
    return eid


def marcar_alerta(evento_id: int, enviado: bool):
    with conectar() as c:
        c.execute("UPDATE eventos SET alerta_enviado = ? WHERE id = ?", (int(enviado), evento_id))


def buscar_eventos(inicio=None, fim=None, pessoa=None, local=None, limite=50, apos_id=None) -> list[dict]:
    sql, args = "SELECT * FROM eventos WHERE 1=1", []
    if apos_id is not None:
        sql += " AND id > ?"
        args.append(apos_id)
    if inicio:
        sql += " AND data_hora >= ?"
        args.append(inicio)
    if fim:
        sql += " AND data_hora <= ?"
        args.append(fim)
    if pessoa:
        sql += " AND pessoa_nome LIKE ?"
        args.append(f"%{pessoa}%")
    if local:
        sql += " AND local LIKE ?"
        args.append(f"%{local}%")
    sql += " ORDER BY data_hora DESC LIMIT ?"
    args.append(limite)
    with conectar() as c:
        return [dict(r) for r in c.execute(sql, args).fetchall()]


def evento(evento_id: int) -> dict | None:
    with conectar() as c:
        r = c.execute("SELECT * FROM eventos WHERE id = ?", (evento_id,)).fetchone()
    return dict(r) if r else None


def limpar_antigos(dias: int) -> int:
    """Apaga eventos e fotos mais antigos que `dias` (retenção LGPD)."""
    limite = (datetime.now() - timedelta(days=dias)).strftime("%Y-%m-%d %H:%M:%S")
    with conectar() as c:
        antigos = c.execute("SELECT id, foto FROM eventos WHERE data_hora < ?", (limite,)).fetchall()
        c.execute("DELETE FROM eventos WHERE data_hora < ?", (limite,))
    if antigos:
        nuvem.remover_eventos([r["id"] for r in antigos])
    for r in antigos:
        Path(r["foto"]).unlink(missing_ok=True)
    if antigos:
        auditar("retencao", f"{len(antigos)} evento(s) com mais de {dias} dias apagados (LGPD)")
    # remove pastas de dias vazias
    for d in config.PHOTOS_DIR.iterdir():
        if d.is_dir() and not any(d.iterdir()):
            d.rmdir()
    return len(antigos)


def ultimo_evento_id() -> int:
    with conectar() as c:
        return c.execute("SELECT COALESCE(MAX(id), 0) FROM eventos").fetchone()[0]


def marcar_visualizado(evento_ids: list[int], usuario: str) -> list[int]:
    """Marca eventos como vistos no dashboard; devolve os ids que ainda não estavam vistos."""
    if not evento_ids:
        return []
    marcas = ",".join("?" * len(evento_ids))
    with conectar() as c:
        novos = [r["id"] for r in c.execute(
            f"SELECT id FROM eventos WHERE visualizado_em IS NULL AND id IN ({marcas})", evento_ids
        )]
        if novos:
            m2 = ",".join("?" * len(novos))
            c.execute(
                f"UPDATE eventos SET visualizado_em = ?, visualizado_por = ? WHERE id IN ({m2})",
                [agora(), usuario, *novos],
            )
    return novos


def foto_pessoa(pessoa_id: int) -> str | None:
    with conectar() as c:
        r = c.execute("SELECT foto FROM rostos WHERE pessoa_id = ? AND foto IS NOT NULL LIMIT 1", (pessoa_id,)).fetchone()
    return r["foto"] if r else None


# ---------- auditoria ----------

def auditar(tipo: str, descricao: str, usuario: str = "sistema", evento_id: int | None = None) -> int:
    with conectar() as c:
        aid = c.execute(
            "INSERT INTO auditoria (data_hora, tipo, descricao, usuario, evento_id) VALUES (?, ?, ?, ?, ?)",
            (agora(), tipo, descricao, usuario, evento_id),
        ).lastrowid
        a = dict(c.execute("SELECT * FROM auditoria WHERE id = ?", (aid,)).fetchone())
    nuvem.auditoria(a)
    return aid


def buscar_auditoria(inicio=None, fim=None, tipo=None, usuario=None, busca=None, limite=500) -> list[dict]:
    sql, args = "SELECT * FROM auditoria WHERE 1=1", []
    for cond, val in (("data_hora >= ?", inicio), ("data_hora <= ?", fim), ("tipo = ?", tipo),
                      ("usuario LIKE ?", f"%{usuario}%" if usuario else None),
                      ("descricao LIKE ?", f"%{busca}%" if busca else None)):
        if val:
            sql += f" AND {cond}"
            args.append(val)
    sql += " ORDER BY id DESC LIMIT ?"
    args.append(limite)
    with conectar() as c:
        return [dict(r) for r in c.execute(sql, args).fetchall()]
