"""Serviço de monitoramento: lê a câmera, reconhece rostos, registra entradas e alerta no WhatsApp.

Uso:  .venv/bin/python monitorar.py
Saia com 'q' na janela de vídeo ou Ctrl+C no terminal.
"""
import json
import logging
import re
import signal
import threading
import time
from datetime import datetime

import cv2

from monitor import config, db, nuvem, whatsapp
from monitor.faces import MotorFacial, desenhar

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
log = logging.getLogger("monitor")

CONFIRMACOES = 3  # detecções seguidas antes de registrar (evita falso positivo de 1 frame)
LIMPEZA_A_CADA_S = 6 * 3600


def abrir_camera():
    fonte = int(config.CAMERA_SOURCE) if config.CAMERA_SOURCE.isdigit() else config.CAMERA_SOURCE
    cap = cv2.VideoCapture(fonte)
    if isinstance(fonte, str):
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)  # RTSP: sempre o frame mais recente
    return cap


def slug(txt: str) -> str:
    return re.sub(r"[^a-zA-Z0-9]+", "_", txt).strip("_").lower() or "x"


def salvar_foto(frame, nome: str) -> str:
    agora = datetime.now()
    pasta = config.PHOTOS_DIR / agora.strftime("%Y-%m-%d")
    pasta.mkdir(parents=True, exist_ok=True)
    caminho = pasta / f"{agora.strftime('%H%M%S')}{agora.microsecond // 1000:03d}_{slug(nome)}_{slug(config.CAMERA_NAME)}.jpg"
    cv2.imwrite(str(caminho), frame, [cv2.IMWRITE_JPEG_QUALITY, 85])
    return str(caminho)


def alertar(evento_id: int, nome: str, foto: str, conhecido: bool):
    if config.ALERT_ON == "desconhecidos" and conhecido:
        return
    hora = datetime.now().strftime("%d/%m/%Y %H:%M:%S")
    icone = "✅" if conhecido else "🚨"
    legenda = (
        f"{icone} *{nome}* entrou em *{config.CAMERA_LOCATION}*\n"
        f"🕒 {hora}\n📷 {config.CAMERA_NAME}\n#evento {evento_id}"
    )
    ok = whatsapp.enviar_foto(foto, legenda)
    db.marcar_alerta(evento_id, ok)


def gravar_status(estado: str, extra: dict | None = None):
    dados = {
        "estado": estado,
        "atualizado_em": db.agora(),
        "camera": config.CAMERA_NAME,
        "local": config.CAMERA_LOCATION,
        "whatsapp_configurado": whatsapp.configurado(),
        **(extra or {}),
    }
    config.STATUS_PATH.write_text(json.dumps(dados, ensure_ascii=False, indent=2))
    nuvem.status(dados)


def main():
    signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(KeyboardInterrupt()))
    db.iniciar()
    removidos = db.limpar_antigos(config.RETENTION_DAYS)
    if removidos:
        log.info("Retenção: %d eventos com mais de %d dias apagados", removidos, config.RETENTION_DAYS)
    ultima_limpeza = time.time()

    motor = MotorFacial()
    log.info("%d rosto(s) cadastrado(s) de %d pessoa(s)", len(motor.ids), len(set(motor.ids)))
    if not whatsapp.configurado():
        log.warning("WhatsApp não configurado: eventos serão gravados, mas sem alerta (veja o .env)")

    cap = abrir_camera()
    if not cap.isOpened():
        log.error(
            "Não consegui abrir a câmera '%s'. No Mac, libere o acesso em Ajustes do Sistema > "
            "Privacidade e Segurança > Câmera para o app onde você rodou o comando (Terminal, iTerm, Claude…). "
            "Tentando de novo a cada 5s (Ctrl+C para sair).", config.CAMERA_SOURCE
        )
        gravar_status("erro_camera")
        db.auditar("erro_camera", f"Não foi possível abrir a câmera {config.CAMERA_NAME}")
        try:
            while not cap.isOpened():
                time.sleep(5)
                cap.release()
                cap = abrir_camera()
        except KeyboardInterrupt:
            gravar_status("parado")
            return
        log.info("Câmera liberada!")

    ultimo_alerta: dict[str, float] = {}
    sequencia: dict[str, int] = {}
    frame_n, ultimo_status, ultimo_reload, rostos = 0, 0.0, time.time(), []
    log.info("Monitorando '%s' em '%s'… (q para sair)", config.CAMERA_NAME, config.CAMERA_LOCATION)
    db.auditar("monitor_iniciado", f"Monitoramento iniciado: {config.CAMERA_NAME} em {config.CAMERA_LOCATION}")

    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                log.warning("Sem imagem da câmera, tentando reconectar em 3s…")
                gravar_status("reconectando")
                cap.release()
                time.sleep(3)
                cap = abrir_camera()
                continue

            frame_n += 1
            agora = time.time()

            if frame_n % config.DETECT_EVERY_N_FRAMES == 0:
                rostos = [motor.identificar(r) for r in motor.detectar(frame)]
                vistos = {str(r.pessoa_id) if r.pessoa_id else "desconhecido": r for r in rostos}
                for chave in list(sequencia):
                    if chave not in vistos:
                        sequencia[chave] = 0
                for chave, r in vistos.items():
                    sequencia[chave] = sequencia.get(chave, 0) + 1
                    if sequencia[chave] < CONFIRMACOES:
                        continue
                    if agora - ultimo_alerta.get(chave, 0) < config.ALERT_COOLDOWN_SECONDS:
                        continue
                    ultimo_alerta[chave] = agora
                    foto = salvar_foto(desenhar(frame, rostos), r.nome)
                    eid = db.registrar_evento(
                        config.CAMERA_NAME, config.CAMERA_LOCATION, r.pessoa_id, r.nome,
                        round(r.similaridade, 3), foto,
                    )
                    db.auditar(
                        "entrada_detectada",
                        f"{r.nome} em {config.CAMERA_LOCATION} ({config.CAMERA_NAME}), similaridade {r.similaridade:.2f}",
                        evento_id=eid,
                    )
                    log.info("Evento #%d: %s (similaridade %.2f) → %s", eid, r.nome, r.similaridade, foto)
                    threading.Thread(
                        target=alertar, args=(eid, r.nome, foto, r.pessoa_id is not None), daemon=True
                    ).start()

            if agora - ultimo_status > 5:
                gravar_status("monitorando", {"rostos_no_quadro": len(rostos)})
                ultimo_status = agora
            if agora - ultimo_reload > 30:  # pega cadastros novos feitos pelo MCP/CLI
                motor.recarregar_cadastros()
                ultimo_reload = agora
            if agora - ultima_limpeza > LIMPEZA_A_CADA_S:
                db.limpar_antigos(config.RETENTION_DAYS)
                ultima_limpeza = agora

            if config.SHOW_PREVIEW:
                cv2.imshow("Monitor - q para sair", desenhar(frame, rostos))
                if cv2.waitKey(1) & 0xFF == ord("q"):
                    break
    except KeyboardInterrupt:
        pass
    finally:
        cap.release()
        cv2.destroyAllWindows()
        gravar_status("parado")
        db.auditar("monitor_parado", f"Monitoramento encerrado: {config.CAMERA_NAME}")
        log.info("Monitor encerrado.")


if __name__ == "__main__":
    main()
