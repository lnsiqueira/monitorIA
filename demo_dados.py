"""Limpa a base (local + Firebase) e cria dados de DEMONSTRAÇÃO para as unidades.

- Faz backup do banco local e das fotos em data/backup_AAAAMMDD_HHMMSS/ antes de apagar.
- Mantém os rostos cadastrados de verdade (para demonstrar o reconhecimento ao vivo),
  exceto os nomes passados em --remover.
- Cria funcionários fictícios, entradas nos últimos 30 dias nas 4 unidades
  (Lapa, Pompeia, Saúde, Granja), imagens ilustradas no estilo câmera de segurança e auditoria.

Uso:
    .venv/bin/python demo_dados.py --remover "Seu Nome"
"""
import argparse
import random
import shutil
import unicodedata
import sqlite3
from datetime import datetime, timedelta

import cv2
import numpy as np

from monitor import config, db, nuvem

UNIDADES = {
    "Lapa": ("Câmera Doca Lapa", (40, 52, 70)),
    "Pompeia": ("Câmera Entrada Pompeia", (52, 46, 66)),
    "Saúde": ("Câmera Corredor Saúde", (38, 60, 60)),
    "Granja": ("Câmera Recebimento Granja", (58, 52, 40)),
}

# funcionários fictícios: nome, unidade principal, cor do uniforme (BGR), tom de pele (BGR)
FUNCIONARIOS = [
    ("Ana Souza", "Lapa", (40, 120, 230), (150, 180, 220)),
    ("Bruno Lima", "Lapa", (60, 60, 200), (90, 120, 160)),
    ("Carla Mendes", "Pompeia", (160, 90, 40), (140, 170, 210)),
    ("Diego Rocha", "Saúde", (40, 160, 90), (70, 100, 140)),
    ("Eduarda Alves", "Saúde", (180, 60, 140), (160, 190, 225)),
    ("Felipe Costa", "Granja", (30, 140, 220), (110, 140, 185)),
    ("Gabriela Nunes", "Granja", (200, 120, 60), (130, 160, 200)),
    ("Henrique Dias", "Granja", (50, 50, 50), (80, 110, 150)),
    ("Isabela Martins", "Pompeia", (90, 40, 170), (150, 180, 215)),
]
SUPERVISOR = "supervisor.demo@monitoria"


# ---------------- imagens ilustradas (estilo CFTV) ----------------

def _cena_fundo(rng: random.Random, tom) -> np.ndarray:
    h, w = 540, 960
    img = np.zeros((h, w, 3), np.uint8)
    for y in range(h):  # gradiente
        f = y / h
        img[y, :] = [int(c * (0.55 + 0.6 * f)) for c in tom]
    # piso em perspectiva
    hor = 250
    cv2.rectangle(img, (0, hor), (w, h), [int(c * 0.8) for c in tom], -1)
    for x in range(-600, w + 600, 90):
        cv2.line(img, (w // 2 + (x - w // 2) // 6, hor), (x, h), [int(c * 1.15) for c in tom], 1)
    for k in range(1, 7):
        y = hor + int((h - hor) * (k / 7) ** 1.7)
        cv2.line(img, (0, y), (w, y), [int(c * 1.1) for c in tom], 1)
    # prateleiras dos dois lados com caixas
    for lado in (0, 1):
        for n in range(3):
            x0 = 20 + n * 95 if lado == 0 else w - 120 - n * 95
            larg, topo = 90 - n * 10, 60 + n * 30
            base = hor + 120 - n * 35
            cv2.rectangle(img, (x0, topo), (x0 + larg, base), (35, 45, 60), 2)
            for nivel in range(4):
                y = topo + nivel * (base - topo) // 4
                cv2.line(img, (x0, y), (x0 + larg, y), (60, 80, 110), 2)
                bx = x0 + 4
                while bx < x0 + larg - 14:
                    bw = rng.randint(12, 26)
                    bh = rng.randint(10, (base - topo) // 4 - 4)
                    cor = rng.choice([(70, 120, 170), (60, 100, 150), (90, 140, 190), (50, 90, 130)])
                    cv2.rectangle(img, (bx, y + (base - topo) // 4 - bh), (min(bx + bw, x0 + larg - 4), y + (base - topo) // 4 - 2), cor, -1)
                    bx += bw + 3
    return img


def _pessoa(img, rng: random.Random, uniforme, pele, desconhecido: bool):
    h, w = img.shape[:2]
    cx = rng.randint(360, 600)
    escala = rng.uniform(0.9, 1.15)
    topo = int(150 * escala) - 40
    cabeca_r = int(34 * escala)
    cy = topo + cabeca_r
    corpo = (30, 30, 34) if desconhecido else uniforme
    # pernas
    cv2.rectangle(img, (cx - int(28 * escala), cy + int(150 * escala)), (cx - 4, h - 60), (45, 40, 38), -1)
    cv2.rectangle(img, (cx + 4, cy + int(150 * escala)), (cx + int(28 * escala), h - 60), (45, 40, 38), -1)
    # tronco
    cv2.rectangle(img, (cx - int(55 * escala), cy + int(40 * escala)), (cx + int(55 * escala), cy + int(165 * escala)), corpo, -1)
    cv2.ellipse(img, (cx, cy + int(48 * escala)), (int(55 * escala), int(22 * escala)), 0, 180, 360, corpo, -1)
    if not desconhecido:  # faixas refletivas do colete
        for dy in (85, 120):
            cv2.line(img, (cx - int(55 * escala), cy + int(dy * escala)), (cx + int(55 * escala), cy + int(dy * escala)), (200, 230, 230), 3)
    # cabeça
    cv2.circle(img, (cx, cy), cabeca_r, pele, -1)
    if desconhecido:  # capuz e boné
        cv2.ellipse(img, (cx, cy - 4), (cabeca_r + 8, cabeca_r + 10), 0, 180, 360, (25, 25, 28), -1)
        cv2.rectangle(img, (cx - cabeca_r - 8, cy - 6), (cx + cabeca_r + 8, cy + 2), (25, 25, 28), -1)
    else:
        cv2.ellipse(img, (cx, cy - int(cabeca_r * 0.45)), (cabeca_r, int(cabeca_r * 0.7)), 0, 180, 360, (30, 35, 45), -1)
    return cx, cy, cabeca_r


def gerar_imagem(caminho: str, nome: str, conhecido: bool, similaridade: float, unidade: str, quando: datetime,
                 uniforme=(60, 60, 60), pele=(120, 150, 190), seed=0):
    rng = random.Random(seed)
    camera, tom = UNIDADES[unidade]
    img = _cena_fundo(rng, tom)
    cx, cy, r = _pessoa(img, rng, uniforme, pele, not conhecido)
    # caixa de detecção
    cor = (0, 200, 0) if conhecido else (0, 0, 255)
    x0, y0, x1, y1 = cx - r - 14, cy - r - 18, cx + r + 14, cy + r + 18
    cv2.rectangle(img, (x0, y0), (x1, y1), cor, 2)
    rotulo = f"{nome} ({similaridade:.2f})" if conhecido else "Desconhecido"
    cv2.putText(img, rotulo, (x0, y0 - 10), cv2.FONT_HERSHEY_SIMPLEX, 0.7, cor, 2)
    # ruído e leve desfoque de câmera
    ruido = np.random.default_rng(seed).normal(0, 7, img.shape).astype(np.int16)
    img = np.clip(img.astype(np.int16) + ruido, 0, 255).astype(np.uint8)
    img = cv2.GaussianBlur(img, (3, 3), 0)
    # sobreposição do CFTV
    cv2.rectangle(img, (0, 0), (960, 34), (0, 0, 0), -1)
    texto = f"{camera.upper()}  |  {unidade.upper()}"
    cv2.putText(img, unicodedata.normalize("NFKD", texto).encode("ascii", "ignore").decode(), (12, 23), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 1)
    cv2.putText(img, quando.strftime("%d/%m/%Y %H:%M:%S"), (740, 23), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 1)
    cv2.circle(img, (920, 515), 7, (0, 0, 255), -1)
    cv2.putText(img, "REC", (868, 521), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (255, 255, 255), 1)
    cv2.putText(img, "DEMO", (12, 521), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (180, 180, 180), 1)
    cv2.imwrite(caminho, img, [cv2.IMWRITE_JPEG_QUALITY, 82])


def gerar_avatar(caminho: str, nome: str, uniforme, pele):
    img = np.full((200, 200, 3), (60, 50, 40), np.uint8)
    cv2.circle(img, (100, 230), 95, uniforme, -1)
    cv2.circle(img, (100, 85), 48, pele, -1)
    cv2.ellipse(img, (100, 62), (48, 32), 0, 180, 360, (30, 35, 45), -1)
    iniciais = "".join(p[0] for p in nome.split()[:2]).upper()
    cv2.putText(img, iniciais, (14, 34), cv2.FONT_HERSHEY_SIMPLEX, 0.9, (255, 255, 255), 2)
    cv2.imwrite(caminho, img, [cv2.IMWRITE_JPEG_QUALITY, 85])


# ---------------- limpeza ----------------

def backup() -> str:
    destino = config.DATA_DIR / f"backup_{datetime.now():%Y%m%d_%H%M%S}"
    destino.mkdir(parents=True)
    if config.DB_PATH.exists():
        src = sqlite3.connect(config.DB_PATH)
        dst = sqlite3.connect(destino / "monitor.db")
        src.backup(dst)
        src.close()
        dst.close()
    if config.PHOTOS_DIR.exists():
        shutil.copytree(config.PHOTOS_DIR, destino / "fotos")
    return str(destino)


def limpar_local(remover: list[str]):
    for nome in remover:
        db.remover_pessoa(nome)
    with db.conectar() as c:
        c.execute("DELETE FROM eventos")
        c.execute("DELETE FROM auditoria")
        c.execute("DELETE FROM sqlite_sequence WHERE name IN ('eventos', 'auditoria')")
    shutil.rmtree(config.PHOTOS_DIR, ignore_errors=True)
    config.PHOTOS_DIR.mkdir(parents=True, exist_ok=True)


def limpar_nuvem():
    fs = nuvem._db
    for col in ("eventos", "fotos", "auditoria", "pessoas", "fotos_pessoas"):
        refs = list(fs.collection(col).list_documents())
        for i in range(0, len(refs), 400):
            lote = fs.batch()
            for r in refs[i:i + 400]:
                lote.delete(r)
            lote.commit()
        print(f"  Firebase: {len(refs)} documento(s) apagado(s) de '{col}'")


# ---------------- dados de demonstração ----------------

def horario(rng: random.Random, dia: datetime) -> datetime:
    hora = min(21, max(6, int(rng.gauss(12.5, 3.2))))
    return dia.replace(hour=hora, minute=rng.randint(0, 59), second=rng.randint(0, 59), microsecond=0)


def criar_demo():
    rng = random.Random(2026)
    agora = datetime.now()
    hoje = agora.replace(hour=0, minute=0, second=0, microsecond=0)
    inicio = hoje - timedelta(days=29)

    # pessoas fictícias
    pessoas = {}
    with db.conectar() as c:
        for nome, unidade, uniforme, pele in FUNCIONARIOS:
            row = c.execute("SELECT id FROM pessoas WHERE nome = ?", (nome,)).fetchone()
            pid = row["id"] if row else c.execute(
                "INSERT INTO pessoas (nome, criado_em) VALUES (?, ?)",
                (nome, (inicio - timedelta(days=5)).strftime("%Y-%m-%d %H:%M:%S")),
            ).lastrowid
            pessoas[nome] = (pid, unidade, uniforme, pele)

    avatares = config.DATA_DIR / "demo_avatares"
    avatares.mkdir(exist_ok=True)
    for nome, (pid, _, uniforme, pele) in pessoas.items():
        caminho = str(avatares / f"{pid}.jpg")
        gerar_avatar(caminho, nome, uniforme, pele)
        with db.conectar() as c:
            p = dict(c.execute("SELECT * FROM pessoas WHERE id = ?", (pid,)).fetchone())
        nuvem.pessoa(p, caminho)
        db_auditar_em(inicio - timedelta(days=5), "pessoa_cadastrada", f"Pessoa {nome} cadastrada (demonstração)")

    # entradas
    entradas = []
    dia = inicio
    while dia <= hoje:
        fim_de_semana = dia.weekday() >= 5
        for unidade in UNIDADES:
            n = rng.randint(0, 3) if fim_de_semana else rng.randint(2, 7)
            if dia == hoje:
                n += 2
            for _ in range(n):
                quando = horario(rng, dia)
                if quando > agora:
                    continue
                if rng.random() < 0.09:
                    entradas.append((quando, unidade, None))
                else:
                    locais = [p for p, v in pessoas.items() if v[1] == unidade]
                    nome = rng.choice(locais) if rng.random() < 0.8 or not locais else rng.choice(list(pessoas))
                    entradas.append((quando, unidade, nome))
        dia += timedelta(days=1)
    entradas.sort()

    for d in sorted({q.date() for q, _, _ in entradas}):
        db_auditar_em(datetime.combine(d, datetime.min.time()).replace(hour=6, minute=30), "monitor_iniciado",
                      "Monitoramento iniciado: 4 câmeras (Lapa, Pompeia, Saúde, Granja)")

    nao_vistos = 6  # as últimas entradas ficam como alerta não lido
    for i, (quando, unidade, nome) in enumerate(entradas):
        camera = UNIDADES[unidade][0]
        conhecido = nome is not None
        pid, _, uniforme, pele = pessoas[nome] if conhecido else (None, None, (40, 40, 40), (110, 140, 180))
        sim = round(rng.uniform(0.62, 0.93), 3) if conhecido else round(rng.uniform(0.05, 0.3), 3)
        pasta = config.PHOTOS_DIR / quando.strftime("%Y-%m-%d")
        pasta.mkdir(parents=True, exist_ok=True)
        foto = str(pasta / f"{quando:%H%M%S}_{i}_{unidade.lower()}.jpg")
        gerar_imagem(foto, nome or "Desconhecido", conhecido, sim, unidade, quando, uniforme, pele, seed=i)
        visto = i < len(entradas) - nao_vistos
        vis_em = (quando + timedelta(minutes=rng.randint(1, 25))) if visto else None
        with db.conectar() as c:
            eid = c.execute(
                """INSERT INTO eventos (data_hora, camera, local, pessoa_id, pessoa_nome, similaridade, foto,
                                        visualizado_em, visualizado_por)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (quando.strftime("%Y-%m-%d %H:%M:%S"), camera, unidade, pid, nome or "Desconhecido", sim, foto,
                 vis_em.strftime("%Y-%m-%d %H:%M:%S") if vis_em else None, SUPERVISOR if visto else None),
            ).lastrowid
        nuvem.evento(db.evento(eid))
        db_auditar_em(quando, "entrada_detectada",
                      f"{nome or 'Desconhecido'} em {unidade} ({camera}), similaridade {sim:.2f}", evento_id=eid)
        if visto:
            db_auditar_em(vis_em, "alerta_visualizado",
                          f"Alerta de {nome or 'Desconhecido'} ({quando:%Y-%m-%d %H:%M:%S}) visualizado no dashboard",
                          usuario=SUPERVISOR, evento_id=eid)

    for d in (7, 1):
        db_auditar_em((hoje - timedelta(days=d)).replace(hour=17, minute=45), "exportacao",
                      "Exportou relatório de entradas em CSV", usuario=SUPERVISOR)
    return len(pessoas), len(entradas)


def db_auditar_em(quando: datetime, tipo: str, descricao: str, usuario: str = "sistema", evento_id=None):
    """Registra auditoria com data/hora específica (dados de demonstração)."""
    with db.conectar() as c:
        aid = c.execute(
            "INSERT INTO auditoria (data_hora, tipo, descricao, usuario, evento_id) VALUES (?, ?, ?, ?, ?)",
            (quando.strftime("%Y-%m-%d %H:%M:%S"), tipo, descricao, usuario, evento_id),
        ).lastrowid
        a = dict(c.execute("SELECT * FROM auditoria WHERE id = ?", (aid,)).fetchone())
    nuvem.auditoria(a)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--remover", action="append", default=[], help="pessoa cadastrada a remover (pode repetir)")
    args = ap.parse_args()

    db.iniciar()
    if not nuvem.ativo():
        raise SystemExit("Firebase não configurado (firebase-key.json).")

    print("Backup local em:", backup())
    print("Limpando base local…")
    limpar_local(args.remover)
    nuvem._fila.join()
    print("Limpando Firebase…")
    limpar_nuvem()

    print("Reenviando cadastros reais…")
    for p in db.listar_pessoas():
        nuvem.pessoa(p, db.foto_pessoa(p["id"]))
    nuvem._fila.join()

    print("Criando dados de demonstração…")
    n_pessoas, n_entradas = criar_demo()
    print(f"Enviando ao Firebase ({n_entradas} entradas com foto)…")
    nuvem._fila.join()
    print(f"Pronto: {n_pessoas} funcionários fictícios e {n_entradas} entradas nos últimos 30 dias.")


if __name__ == "__main__":
    main()
