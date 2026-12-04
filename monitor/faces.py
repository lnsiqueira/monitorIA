"""Detecção (YuNet) e reconhecimento (SFace) de rostos com OpenCV — roda em CPU, sem GPU."""
from dataclasses import dataclass

import cv2
import numpy as np

from . import config, db


@dataclass
class Rosto:
    caixa: tuple[int, int, int, int]  # x, y, largura, altura
    confianca: float
    embedding: np.ndarray
    pessoa_id: int | None = None
    nome: str = "Desconhecido"
    similaridade: float = 0.0


class MotorFacial:
    def __init__(self):
        for m in (config.DETECTOR_MODEL, config.RECOGNIZER_MODEL):
            if not m.exists():
                raise FileNotFoundError(f"Modelo não encontrado: {m}. Rode: python baixar_modelos.py")
        self.detector = cv2.FaceDetectorYN.create(str(config.DETECTOR_MODEL), "", (320, 320), 0.85, 0.3, 5000)
        self.reconhecedor = cv2.FaceRecognizerSF.create(str(config.RECOGNIZER_MODEL), "")
        self.recarregar_cadastros()

    def recarregar_cadastros(self):
        cad = db.carregar_rostos()
        self.ids = [c[0] for c in cad]
        self.nomes = [c[1] for c in cad]
        if cad:
            m = np.stack([c[2] for c in cad])
            self.matriz = m / np.linalg.norm(m, axis=1, keepdims=True)
        else:
            self.matriz = np.empty((0, 128), dtype=np.float32)

    def detectar(self, frame: np.ndarray) -> list[Rosto]:
        h, w = frame.shape[:2]
        self.detector.setInputSize((w, h))
        _, faces = self.detector.detect(frame)
        resultado = []
        if faces is None:
            return resultado
        for f in faces:
            x, y, fw, fh = (int(v) for v in f[:4])
            if min(fw, fh) < config.MIN_FACE_PX:
                continue
            alinhado = self.reconhecedor.alignCrop(frame, f)
            emb = self.reconhecedor.feature(alinhado).flatten().astype(np.float32)
            resultado.append(Rosto((x, y, fw, fh), float(f[-1]), emb))
        return resultado

    def identificar(self, rosto: Rosto) -> Rosto:
        if len(self.matriz):
            v = rosto.embedding / np.linalg.norm(rosto.embedding)
            sims = self.matriz @ v
            i = int(np.argmax(sims))
            rosto.similaridade = float(sims[i])
            if sims[i] >= config.MATCH_THRESHOLD:
                rosto.pessoa_id, rosto.nome = self.ids[i], self.nomes[i]
        return rosto

    def maior_rosto(self, frame: np.ndarray) -> Rosto | None:
        rostos = self.detectar(frame)
        return max(rostos, key=lambda r: r.caixa[2] * r.caixa[3]) if rostos else None


def desenhar(frame: np.ndarray, rostos: list[Rosto]) -> np.ndarray:
    out = frame.copy()
    for r in rostos:
        x, y, w, h = r.caixa
        cor = (0, 200, 0) if r.pessoa_id else (0, 0, 255)
        cv2.rectangle(out, (x, y), (x + w, y + h), cor, 2)
        texto = f"{r.nome} ({r.similaridade:.2f})" if r.pessoa_id else "Desconhecido"
        cv2.putText(out, texto, (x, max(20, y - 8)), cv2.FONT_HERSHEY_SIMPLEX, 0.7, cor, 2)
    return out
