"""Baixa os modelos de IA (OpenCV Zoo, gratuitos): detecção YuNet (~230 KB) e reconhecimento SFace (~37 MB)."""
import urllib.request
from pathlib import Path

BASE = "https://github.com/opencv/opencv_zoo/raw/main/models"
MODELOS = {
    "face_detection_yunet_2023mar.onnx": f"{BASE}/face_detection_yunet/face_detection_yunet_2023mar.onnx",
    "face_recognition_sface_2021dec.onnx": f"{BASE}/face_recognition_sface/face_recognition_sface_2021dec.onnx",
}

pasta = Path(__file__).resolve().parent / "models"
pasta.mkdir(exist_ok=True)
for nome, url in MODELOS.items():
    destino = pasta / nome
    if destino.exists():
        print(f"✓ {nome} já existe")
        continue
    print(f"↓ baixando {nome}…")
    urllib.request.urlretrieve(url, destino)
print("Modelos prontos.")
