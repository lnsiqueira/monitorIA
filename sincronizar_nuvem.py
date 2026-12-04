"""Envia para o Firebase tudo o que já está no banco local (pessoas, entradas e auditoria).

Uso (uma vez, depois de colocar o firebase-key.json na pasta):
    .venv/bin/python sincronizar_nuvem.py
Daqui em diante o monitor envia sozinho cada novidade.
"""
from monitor import db, nuvem

db.iniciar()
if not nuvem.ativo():
    raise SystemExit("Firebase não configurado: coloque o arquivo firebase-key.json nesta pasta.")

pessoas = db.listar_pessoas()
for p in pessoas:
    nuvem.pessoa(p, db.foto_pessoa(p["id"]))
eventos = db.buscar_eventos(limite=100000)
for e in eventos:
    nuvem.evento(e)
auditoria = db.buscar_auditoria(limite=100000)
for a in auditoria:
    nuvem.auditoria(a)
print(f"Enviando {len(pessoas)} pessoa(s), {len(eventos)} entrada(s) e {len(auditoria)} registro(s) de auditoria…")
nuvem._fila.join()
print("Pronto.")
