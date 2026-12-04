"""Configuração carregada do arquivo .env (veja .env.example)."""
import os
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
load_dotenv(ROOT / ".env")


def _get(name: str, default: str = "") -> str:
    return os.getenv(name, default).strip()


# Câmera: "0" = webcam do notebook; para Intelbras use a URL RTSP, ex.:
# rtsp://admin:SENHA@192.168.1.50:554/cam/realmonitor?channel=1&subtype=0
CAMERA_SOURCE = _get("CAMERA_SOURCE", "0")
CAMERA_NAME = _get("CAMERA_NAME", "Webcam Notebook")
CAMERA_LOCATION = _get("CAMERA_LOCATION", "Estoque")

# Reconhecimento
MATCH_THRESHOLD = float(_get("MATCH_THRESHOLD", "0.40"))  # similaridade de cosseno (SFace)
MIN_FACE_PX = int(_get("MIN_FACE_PX", "60"))  # ignora rostos muito pequenos/distantes
DETECT_EVERY_N_FRAMES = int(_get("DETECT_EVERY_N_FRAMES", "3"))

# Alertas
ALERT_COOLDOWN_SECONDS = int(_get("ALERT_COOLDOWN_SECONDS", "120"))
ALERT_ON = _get("ALERT_ON", "todos").lower()  # "todos" ou "desconhecidos"
SHOW_PREVIEW = _get("SHOW_PREVIEW", "1") == "1"

# Retenção (LGPD): fotos e eventos mais antigos que isso são apagados
RETENTION_DAYS = int(_get("RETENTION_DAYS", "90"))

# WhatsApp via Evolution API (gratuita, auto-hospedada)
EVOLUTION_URL = _get("EVOLUTION_URL", "http://localhost:8080").rstrip("/")
EVOLUTION_API_KEY = _get("EVOLUTION_API_KEY")
EVOLUTION_INSTANCE = _get("EVOLUTION_INSTANCE", "monitor")
WHATSAPP_GESTOR = [n.strip() for n in _get("WHATSAPP_GESTOR").split(",") if n.strip()]

# Firebase: arquivo da conta de serviço (Console > Configurações do projeto > Contas de serviço)
FIREBASE_KEY = ROOT / _get("FIREBASE_KEY", "firebase-key.json")

# Caminhos
DATA_DIR = ROOT / "data"
PHOTOS_DIR = DATA_DIR / "fotos"
FACES_DIR = DATA_DIR / "rostos_cadastrados"
DB_PATH = DATA_DIR / "monitor.db"
STATUS_PATH = DATA_DIR / "status.json"
MODELS_DIR = ROOT / "models"
DETECTOR_MODEL = MODELS_DIR / "face_detection_yunet_2023mar.onnx"
RECOGNIZER_MODEL = MODELS_DIR / "face_recognition_sface_2021dec.onnx"

for d in (DATA_DIR, PHOTOS_DIR, FACES_DIR):
    d.mkdir(parents=True, exist_ok=True)
