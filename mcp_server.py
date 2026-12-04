"""Servidor MCP do Monitor: permite consultar e operar o sistema conversando com o Claude.

Exemplos de pergunta: "quem entrou no estoque hoje?", "me mostra a foto do evento 12",
"cadastra a Maria com a foto ~/Downloads/maria.jpg", "o monitor está rodando?".
"""
import contextlib
import json
import sys
from datetime import datetime, timedelta

import cv2
from mcp.server.mcpserver import Image, MCPServer

sys.path.insert(0, str(__import__("pathlib").Path(__file__).resolve().parent))

from monitor import config, db, whatsapp

mcp = MCPServer("monitor")
db.iniciar()
_motor = None


def _motor_facial():
    global _motor
    if _motor is None:
        from monitor.faces import MotorFacial
        _motor = MotorFacial()
    return _motor


def _fmt(e: dict) -> str:
    alerta = "alerta enviado" if e["alerta_enviado"] else "sem alerta"
    return f"#{e['id']} | {e['data_hora']} | {e['pessoa_nome']} | {e['local']} ({e['camera']}) | {alerta}"


@mcp.tool()
def listar_entradas(
    data_inicio: str | None = None,
    data_fim: str | None = None,
    pessoa: str | None = None,
    local: str | None = None,
    limite: int = 30,
) -> str:
    """Lista as entradas registradas, das mais recentes para as mais antigas.

    Datas no formato 'AAAA-MM-DD' ou 'AAAA-MM-DD HH:MM'. `pessoa` aceita parte do nome ou 'Desconhecido'.
    """
    if data_fim and len(data_fim) == 10:
        data_fim += " 23:59:59"
    eventos = db.buscar_eventos(data_inicio, data_fim, pessoa, local, limite)
    return "\n".join(_fmt(e) for e in eventos) if eventos else "Nenhuma entrada encontrada."


@mcp.tool()
def resumo_do_dia(data: str | None = None) -> str:
    """Resumo das entradas de um dia (padrão: hoje): total, desconhecidos e quem entrou."""
    dia = data or datetime.now().strftime("%Y-%m-%d")
    eventos = db.buscar_eventos(dia, f"{dia} 23:59:59", limite=10000)
    if not eventos:
        return f"Nenhuma entrada em {dia}."
    por_pessoa: dict[str, list[str]] = {}
    for e in reversed(eventos):
        por_pessoa.setdefault(e["pessoa_nome"], []).append(e["data_hora"][11:16])
    linhas = [f"{dia}: {len(eventos)} entrada(s), {len(por_pessoa.get('Desconhecido', []))} de desconhecidos."]
    linhas += [f"- {p}: {', '.join(h)}" for p, h in sorted(por_pessoa.items())]
    return "\n".join(linhas)


@mcp.tool()
def ver_foto(evento_id: int) -> Image | str:
    """Retorna a foto capturada em um evento (use o número # de listar_entradas)."""
    e = db.evento(evento_id)
    if not e:
        return f"Evento #{evento_id} não existe."
    img = cv2.imread(e["foto"])
    if img is None:
        return f"A foto do evento #{evento_id} não está mais disponível (pode ter sido apagada pela retenção)."
    h, w = img.shape[:2]
    if w > 960:
        img = cv2.resize(img, (960, int(h * 960 / w)))
    _, buf = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, 80])
    return Image(data=buf.tobytes(), format="jpeg")


@mcp.tool()
def listar_pessoas() -> str:
    """Lista as pessoas cadastradas (autorizadas) e a última entrada de cada uma."""
    pessoas = db.listar_pessoas()
    if not pessoas:
        return "Nenhuma pessoa cadastrada."
    return "\n".join(
        f"- {p['nome']}: {p['fotos']} foto(s), cadastrada em {p['criado_em']}, última entrada {p['ultima_entrada'] or '—'}"
        for p in pessoas
    )


@mcp.tool()
def cadastrar_pessoa(nome: str, caminhos_fotos: list[str]) -> str:
    """Cadastra (ou adiciona fotos a) uma pessoa a partir de arquivos de imagem no computador.

    Use 3 a 5 fotos nítidas do rosto, de frente e com ângulos levemente diferentes.
    O monitor em execução passa a reconhecê-la em até 30 segundos.
    """
    from cadastrar import por_arquivos
    from pathlib import Path

    caminhos = [str(Path(c).expanduser()) for c in caminhos_fotos]
    with contextlib.redirect_stdout(sys.stderr):  # stdout é o canal do protocolo MCP
        n = por_arquivos(_motor_facial(), nome, caminhos)
    if n:
        db.auditar("pessoa_cadastrada", f"{n} foto(s) de rosto cadastrada(s) para {nome} (via Claude/MCP)", "claude")
    return f"{n} de {len(caminhos)} foto(s) cadastrada(s) para {nome}."


@mcp.tool()
def remover_pessoa(nome: str) -> str:
    """Remove uma pessoa cadastrada e as fotos de rosto dela. O histórico de entradas é mantido."""
    return f"{nome} removido(a)." if db.remover_pessoa(nome) else f"{nome} não encontrado(a)."


@mcp.tool()
def status_sistema() -> str:
    """Diz se o monitor está rodando, qual câmera/local, se o WhatsApp está configurado e o último evento."""
    if config.STATUS_PATH.exists():
        st = json.loads(config.STATUS_PATH.read_text())
        visto = datetime.strptime(st["atualizado_em"], "%Y-%m-%d %H:%M:%S")
        if st["estado"] not in ("parado", "erro_camera") and datetime.now() - visto > timedelta(seconds=30):
            st["estado"] = "parado (sem sinal há mais de 30s)"
    else:
        st = {"estado": "nunca iniciado"}
    ultimo = db.buscar_eventos(limite=1)
    st["ultimo_evento"] = _fmt(ultimo[0]) if ultimo else None
    st["whatsapp_configurado"] = whatsapp.configurado()
    st["retencao_dias"] = config.RETENTION_DAYS
    return json.dumps(st, ensure_ascii=False, indent=2)


@mcp.tool()
def testar_whatsapp(mensagem: str = "✅ Teste do Monitor: alertas funcionando.") -> str:
    """Envia uma mensagem de teste para o(s) número(s) do gestor configurado(s) no .env."""
    if not whatsapp.configurado():
        return "WhatsApp não configurado: preencha EVOLUTION_API_KEY e WHATSAPP_GESTOR no .env."
    return "Mensagem enviada." if whatsapp.enviar_texto(mensagem) else "Falhou — veja se a Evolution API está rodando e conectada."


if __name__ == "__main__":
    mcp.run()
