"""Cadastro de pessoas autorizadas.

Pela webcam (tira 5 fotos; aperte ESPAÇO para cada foto, ESC para terminar):
    .venv/bin/python cadastrar.py "Maria Silva"

A partir de arquivos de foto:
    .venv/bin/python cadastrar.py "Maria Silva" foto1.jpg foto2.jpg

Listar / remover:
    .venv/bin/python cadastrar.py --listar
    .venv/bin/python cadastrar.py --remover "Maria Silva"
"""
import sys
import time
from pathlib import Path

import cv2

from monitor import config, db
from monitor.faces import MotorFacial, desenhar

FOTOS_WEBCAM = 5


def salvar(motor: MotorFacial, nome: str, img) -> bool:
    rosto = motor.maior_rosto(img)
    if rosto is None:
        return False
    x, y, w, h = rosto.caixa
    recorte = img[max(0, y - h // 4): y + h + h // 4, max(0, x - w // 4): x + w + w // 4]
    caminho = config.FACES_DIR / f"{nome.replace(' ', '_')}_{int(time.time() * 1000)}.jpg"
    cv2.imwrite(str(caminho), recorte)
    db.cadastrar_rosto(nome, rosto.embedding, str(caminho))
    return True


def por_arquivos(motor, nome, arquivos):
    ok = 0
    for a in arquivos:
        img = cv2.imread(a)
        if img is None:
            print(f"  ✗ não consegui ler {a}")
        elif salvar(motor, nome, img):
            ok += 1
            print(f"  ✓ {a}")
        else:
            print(f"  ✗ nenhum rosto encontrado em {a}")
    return ok


def por_webcam(motor, nome):
    fonte = int(config.CAMERA_SOURCE) if config.CAMERA_SOURCE.isdigit() else config.CAMERA_SOURCE
    cap = cv2.VideoCapture(fonte)
    if not cap.isOpened():
        sys.exit("Não consegui abrir a câmera (verifique a permissão de Câmera para o Terminal).")
    ok = 0
    print(f"Olhe para a câmera. ESPAÇO = tirar foto ({FOTOS_WEBCAM} no total, variando um pouco o ângulo). ESC = sair.")
    while ok < FOTOS_WEBCAM:
        lido, frame = cap.read()
        if not lido:
            break
        rostos = motor.detectar(frame)
        tela = desenhar(frame, rostos)
        cv2.putText(tela, f"{nome}: {ok}/{FOTOS_WEBCAM}", (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.9, (255, 255, 0), 2)
        cv2.imshow("Cadastro", tela)
        tecla = cv2.waitKey(1) & 0xFF
        if tecla == 27:
            break
        if tecla == 32:
            if salvar(motor, nome, frame):
                ok += 1
                print(f"  ✓ foto {ok}")
            else:
                print("  ✗ nenhum rosto visível, tente de novo")
    cap.release()
    cv2.destroyAllWindows()
    return ok


def main():
    db.iniciar()
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    if args[0] == "--listar":
        for p in db.listar_pessoas():
            print(f"- {p['nome']} ({p['fotos']} foto(s), última entrada: {p['ultima_entrada'] or '—'})")
        return
    if args[0] == "--remover":
        print("Removido." if db.remover_pessoa(args[1]) else "Pessoa não encontrada.")
        return

    nome, arquivos = args[0], args[1:]
    motor = MotorFacial()
    n = por_arquivos(motor, nome, arquivos) if arquivos else por_webcam(motor, nome)
    if n:
        db.auditar("pessoa_cadastrada", f"{n} foto(s) de rosto cadastrada(s) para {nome} (linha de comando)")
    print(f"{n} foto(s) cadastrada(s) para {nome}." if n else "Nada cadastrado.")


if __name__ == "__main__":
    main()
