# Monitor de ambiente com reconhecimento facial (MVP)

Reconhece quem entra em um ambiente (ex.: estoque), guarda a foto com data, hora, câmera e local, e avisa o gestor em tempo real num **dashboard em Flutter** no estilo WhatsApp Web, que também guarda o **log de auditoria**. O WhatsApp de verdade é opcional, e há ainda um **servidor MCP** para consultar tudo conversando com o Claude.

```
Câmera (webcam ou Intelbras RTSP) → monitorar.py → SQLite + fotos em data/
                                                         │
                                api.py (REST + WebSocket) ┴→ Dashboard Flutter (alertas + auditoria)
                                mcp_server.py → Claude ("quem entrou hoje?")
                                WhatsApp (opcional, Evolution API)
```

## Início rápido

```bash
./iniciar.sh
```

Liga o monitor da câmera e abre o dashboard publicado em **https://monitoria-17714.web.app** (login com e-mail e senha). Antes, cadastre as pessoas (passo 2).

## Firebase (projeto MonitorIA · `monitoria-17714`)

- **Hosting:** o dashboard Flutter web fica em https://monitoria-17714.web.app.
- **Firestore (São Paulo):** recebe entradas, fotos em miniatura, pessoas, auditoria e o status do monitor. O monitor Python envia tudo automaticamente e mantém o SQLite local como cópia.
- **Authentication:** login por e-mail e senha. Os usuários são criados no console (Authentication › Usuários › Adicionar usuário).
- **Regras** (`firestore.rules`): só usuários logados leem os dados. Pelo dashboard, só é possível marcar um alerta como visto e registrar auditoria no próprio nome. A auditoria nunca pode ser alterada nem apagada.

Configuração, feita uma vez:
1. Console › Configurações do projeto › **Contas de serviço** › *Gerar nova chave privada*. Salve o arquivo nesta pasta como `firebase-key.json`. Ele já está no `.gitignore`: **nunca compartilhe esse arquivo**.
2. Para enviar o que já existe no banco local: `.venv/bin/python sincronizar_nuvem.py`.

Para publicar uma nova versão do dashboard:
```bash
cd dashboard && flutter build web --release && cd .. && firebase deploy --only hosting
```
Se mudar as regras de segurança: `firebase deploy --only firestore:rules`.

## Dashboard (Flutter)

O acesso é por login. O e-mail do usuário logado é o que fica registrado na auditoria.

- **Alertas:** funciona como o WhatsApp Web. À esquerda ficam as "conversas": *Todas as entradas*, uma por pessoa e uma de *Desconhecido*, com a contagem de não lidos. À direita, cada entrada aparece como uma mensagem com foto, local, câmera e confiança.
  - **Notificação:** cada entrada nova chega na hora, via WebSocket, com um aviso na tela e o contador no título da aba.
  - **Visto:** abrir a conversa marca as entradas como vistas (✓✓ azul, "Visto por Fulano às 14:03"). Isso também entra na auditoria.
  - **Foto:** clique para ampliar.
- **Auditoria:**
  - aba **Entradas**: todas as entradas, com quem visualizou e quando;
  - aba **Ações do sistema**: monitor iniciado ou parado, entrada detectada, alerta visualizado, pessoa cadastrada ou removida, exportações, erro de câmera e limpeza da retenção LGPD;
  - filtros por período, pessoa, tipo e texto, e **Exportar CSV**, que abre direto no Excel. A própria exportação também fica registrada.

Para desenvolver o app: `cd dashboard && flutter run -d chrome`. Também roda como app de Mac: `flutter run -d macos`.

> A `api.py` local (porta 8000) continua no projeto, mas o dashboard não depende mais dela.

- **IA:** OpenCV, com YuNet para detectar e SFace para reconhecer. Roda em CPU, sem GPU e sem custo.
- **Banco:** `data/monitor.db` (SQLite). As fotos ficam em `data/fotos/AAAA-MM-DD/`.
- **WhatsApp:** Evolution API, gratuita e rodando no seu computador via Docker.

## 1. Instalação (já feita nesta pasta)

```bash
python3.12 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python baixar_modelos.py
cp .env.example .env
```

## 2. Cadastrar as pessoas autorizadas

```bash
.venv/bin/python cadastrar.py "Maria Silva"
```

Abre a webcam: aperte **ESPAÇO** 5 vezes, variando um pouco o ângulo do rosto. Também dá para cadastrar a partir de fotos: `cadastrar.py "Maria Silva" foto1.jpg foto2.jpg`. Para ver ou remover: `--listar`, `--remover "Maria Silva"`.

> Na primeira vez, o macOS pede permissão de câmera para o Terminal (Ajustes do Sistema › Privacidade e Segurança › Câmera).

## 3. Rodar o monitor (se não usar o `./iniciar.sh`)

```bash
.venv/bin/uvicorn api:app --port 8000     # API + dashboard
.venv/bin/python monitorar.py             # câmera (outro terminal)
```

Abre uma janela de vídeo: caixa **verde** para pessoa cadastrada e **vermelha** para desconhecido. Cada entrada vira um evento com foto, e o alerta se repete no máximo a cada `ALERT_COOLDOWN_SECONDS` por pessoa. Saia com `q`.

## 4. (Opcional) Ligar o WhatsApp (Evolution API, gratuita)

1. Abra o Docker Desktop e rode `docker compose up -d`.
2. Acesse http://localhost:8080/manager e entre com a chave `EVOLUTION_API_KEY` do `.env` (ela já está igual no `docker-compose.yml`).
3. Crie uma instância chamada **monitor** e leia o QR Code com o WhatsApp do número que vai *enviar* os alertas. Use um chip separado: a Evolution API não é oficial e o número pode ser bloqueado.
4. No `.env`, preencha `WHATSAPP_GESTOR=55DDDNUMERO` (pode ter vários, separados por vírgula).
5. Reinicie o `monitorar.py`. Para testar, peça ao Claude "testa o WhatsApp do monitor".

Para receber alerta só de desconhecidos, use `ALERT_ON=desconhecidos`.

## 5. Servidor MCP (Claude)

O arquivo `.mcp.json` desta pasta já registra o servidor `monitor` para o Claude Code. Abra uma sessão nesta pasta e aprove o servidor. As ferramentas disponíveis são:

| Ferramenta | Para quê |
|---|---|
| `listar_entradas` | entradas filtradas por data, pessoa ou local |
| `resumo_do_dia` | total do dia, desconhecidos e horários de cada pessoa |
| `ver_foto` | mostra a foto de um evento |
| `listar_pessoas` / `cadastrar_pessoa` / `remover_pessoa` | gestão dos cadastros |
| `status_sistema` | diz se o monitor está rodando e qual foi o último evento |
| `testar_whatsapp` | envia uma mensagem de teste ao gestor |

No Claude Desktop, adicione o mesmo bloco do `.mcp.json` em *Configurações › Desenvolvedor › Editar configuração*.

## 6. Trocar para câmera Intelbras

Use uma câmera IP com RTSP (a linha VIP funciona com certeza; nas Wi-Fi iM/Mibo, confirme o RTSP antes de comprar). No `.env`:

```
CAMERA_SOURCE=rtsp://admin:SENHA@192.168.1.50:554/cam/realmonitor?channel=1&subtype=0
CAMERA_NAME=Câmera Porta Estoque
SHOW_PREVIEW=0
```

`subtype=1` usa o stream secundário, mais leve. Se a CPU sofrer, troque para ele.

## LGPD

Para a LGPD, biometria facial é dado pessoal sensível. Antes de usar com pessoas reais:
- coloque aviso visível de monitoramento com reconhecimento facial;
- defina a base legal (segurança patrimonial) e colete a ciência dos funcionários cadastrados;
- ajuste `RETENTION_DAYS` (padrão: 90). Fotos e eventos mais antigos são apagados automaticamente.

## Ajustes finos (`.env`)

- `MATCH_THRESHOLD` (padrão 0.40): suba se houver confusão entre pessoas, desça se o sistema não reconhecer quem está cadastrado.
- `MIN_FACE_PX`: tamanho mínimo do rosto em pixels. Com a câmera longe da porta, diminua.
