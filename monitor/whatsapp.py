"""Envio de alertas pelo WhatsApp usando a Evolution API (gratuita, roda no seu computador)."""
import base64
import logging
from pathlib import Path

import requests

from . import config

log = logging.getLogger("whatsapp")


def configurado() -> bool:
    return bool(config.EVOLUTION_API_KEY and config.WHATSAPP_GESTOR)


def _post(endpoint: str, corpo: dict) -> bool:
    url = f"{config.EVOLUTION_URL}/message/{endpoint}/{config.EVOLUTION_INSTANCE}"
    try:
        r = requests.post(url, json=corpo, headers={"apikey": config.EVOLUTION_API_KEY}, timeout=20)
        if r.status_code >= 300:
            log.error("Evolution API respondeu %s: %s", r.status_code, r.text[:300])
            return False
        return True
    except requests.RequestException as e:
        log.error("Falha ao falar com a Evolution API em %s: %s", config.EVOLUTION_URL, e)
        return False


def enviar_texto(texto: str) -> bool:
    if not configurado():
        log.warning("[WhatsApp desativado] %s", texto)
        return False
    return all([_post("sendText", {"number": n, "text": texto}) for n in config.WHATSAPP_GESTOR])


def enviar_foto(caminho: str | Path, legenda: str) -> bool:
    if not configurado():
        log.warning("[WhatsApp desativado] %s", legenda)
        return False
    b64 = base64.b64encode(Path(caminho).read_bytes()).decode()
    corpo = {
        "mediatype": "image",
        "mimetype": "image/jpeg",
        "caption": legenda,
        "media": b64,
        "fileName": Path(caminho).name,
    }
    return all([_post("sendMedia", {"number": n, **corpo}) for n in config.WHATSAPP_GESTOR])
