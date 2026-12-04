# MonitorIA: monitoramento de estoques com reconhecimento facial

Reconhece quem entra nos estoques e guarda a foto com data, hora, câmera e unidade. A entrada aparece em tempo real num **dashboard Flutter** publicado no Firebase, que traz:
- **Alertas** no estilo WhatsApp Web;
- **Estoques 3D**, com navegação 360° entre as unidades, nas visões de **ocupação** e de **monitoramento de acessos**;
- **Log de auditoria**, com exportação em CSV.

O projeto tem ainda um **servidor MCP** para consultar tudo conversando com o Claude, e alertas por **WhatsApp** (opcionais).

🔗 Dashboard: **https://monitoria-17714.web.app** (login com e-mail e senha)

```
 Câmera (webcam ou Intelbras RTSP)
            │
            ▼
   monitorar.py  ── reconhecimento facial (OpenCV YuNet + SFace, roda em CPU)
            │
            ├──► data/monitor.db + data/fotos/   (cópia local: funciona sem internet)
            │
            └──► Firebase Firestore (São Paulo) ◄──── Dashboard Flutter (web e macOS)
                  eventos · fotos · pessoas ·          Firebase Hosting + Authentication
                  auditoria · status
   mcp_server.py ──► Claude ("quem entrou hoje no estoque?")
   WhatsApp (opcional) ──► gestor
```

---

## Pré-requisitos

| Para | Precisa de |
|---|---|
| Rodar o monitor (câmera) | Python **3.12** (o OpenCV ainda não tem versão para o 3.15), uma webcam ou câmera IP com RTSP |
| Acessar o dashboard | Só um navegador e um usuário criado no Firebase |
| Alterar e publicar o dashboard | Flutter 3.50+, Firebase CLI (`npm i -g firebase-tools`), acesso ao projeto `monitoria-17714` |
| WhatsApp (opcional) | Docker Desktop e um chip dedicado |

---

## Passo a passo completo (do zero)

### 1. Clonar o projeto

```bash
git clone https://github.com/lnsiqueira/monitorIA.git
cd monitorIA
```

### 2. Criar o ambiente Python e instalar as dependências

```bash
python3.12 -m venv .venv
.venv/bin/pip install -r requirements.txt
```

### 3. Baixar os modelos de IA

```bash
.venv/bin/python baixar_modelos.py
```

O script baixa dois modelos gratuitos do OpenCV Zoo: o detector YuNet (cerca de 230 KB) e o reconhecedor SFace (cerca de 37 MB). Eles não ficam no Git por serem grandes, e qualquer pessoa baixa de novo com esse comando.

### 4. Gerar a chave do Firebase desta máquina (`firebase-key.json`)

É a credencial que permite ao monitor **gravar** as entradas no Firestore. Para gerar:

1. Abra o [Console do Firebase](https://console.firebase.google.com/project/monitoria-17714/settings/serviceaccounts/adminsdk) › **Configurações do projeto** › **Contas de serviço**.
2. Clique em **Gerar nova chave privada**.
3. Salve o arquivo na raiz do projeto com o nome **`firebase-key.json`**.

Ou, com o `gcloud` logado numa conta com acesso ao projeto:
```bash
gcloud iam service-accounts keys create firebase-key.json \
  --iam-account=firebase-adminsdk-fbsvc@monitoria-17714.iam.gserviceaccount.com --project monitoria-17714
chmod 600 firebase-key.json
```

Sem esse arquivo, o monitor funciona, mas grava só no banco local, e **nada aparece no dashboard online**. O `iniciar.sh` avisa quando ele estiver faltando.

#### ⚠️ Por que o passo 4 não pode ser único (uma chave só, para todos)?

Seria tentador gerar uma chave uma vez, colocar no repositório ou mandar para todo mundo. **Não faça isso.** Cada máquina que roda o monitor gera a **sua própria** chave, pelos motivos abaixo:

1. **É uma chave de administrador.** A conta de serviço usa o Admin SDK, que **ignora todas as regras de segurança** do Firestore. Quem tiver o arquivo pode ler, alterar e apagar tudo: fotos de rostos, cadastros e o log de auditoria. Isso derrubaria a garantia de que a auditoria não pode ser alterada.
2. **Fotos de rosto são dado sensível pela LGPD.** Uma chave vazada expõe dados biométricos de funcionários. O incidente teria de ser comunicado à ANPD e aos titulares.
3. **Repositório não é cofre.** Mesmo num repositório privado, a chave fica para sempre no histórico do Git, em cada clone e em cada fork. O Google e o GitHub varrem repositórios atrás de chaves vazadas e podem **revogar a chave automaticamente**, o que derruba todos os monitores que a usavam.
4. **Revogar uma não pode parar todas.** Com uma chave por máquina, se um notebook for perdido ou alguém sair da equipe, você revoga **só aquela chave** no console, e as outras unidades continuam funcionando.
5. **Rastreabilidade.** Cada chave tem um ID. No Google Cloud dá para ver qual chave fez cada acesso, e uma chave compartilhada torna impossível saber de onde veio uma gravação.
6. **Rotação.** Chaves devem ser trocadas de tempos em tempos. Trocar uma chave por máquina é simples; trocar uma chave espalhada por todo lugar exige achar todas as cópias.

Por isso o `firebase-key.json` está no `.gitignore`, junto com o `.env` e a pasta `data/`. Ninguém deve mandá-lo por e-mail ou WhatsApp. Se uma chave vazar, apague-a em **Contas de serviço › Gerenciar permissões da conta de serviço › Chaves** e gere outra.

> Quem só **usa o dashboard** não precisa de chave nenhuma: precisa apenas de um usuário de login (passo 8). As regras do Firestore garantem que o dashboard só lê os dados e registra auditoria em nome de quem está logado.

### 5. Configurar o `.env`

```bash
cp .env.example .env
```

Para cada câmera, o mais importante é:

```ini
CAMERA_SOURCE=0                 # 0 = webcam; ou a URL RTSP da câmera Intelbras (veja abaixo)
CAMERA_NAME=Câmera Doca Lapa
CAMERA_LOCATION=Lapa            # Lapa | Pompeia | Saúde | Granja (liga a entrada à unidade no mapa 3D)
```

Os demais ajustes estão em [Ajustes finos](#ajustes-finos-env). Se `CAMERA_LOCATION` não for o nome de uma unidade (por exemplo, "Estoque"), as entradas aparecem na **Lapa** no painel 3D.

### 6. Cadastrar as pessoas autorizadas

```bash
.venv/bin/python cadastrar.py "Maria Silva"
```

Abre a webcam: aperte **ESPAÇO** 5 vezes, variando um pouco o ângulo do rosto, e **ESC** para terminar.
- **A partir de fotos:** `cadastrar.py "Maria Silva" foto1.jpg foto2.jpg`
- **Listar cadastros:** `cadastrar.py --listar`
- **Remover um cadastro:** `cadastrar.py --remover "Maria Silva"`

Use **um nome por pessoa**. Cadastrar a mesma pessoa com dois nomes gera duas entradas a cada passagem.

> No Mac, a primeira vez pede permissão de câmera para o app onde o comando roda (Terminal, iTerm ou Claude), em **Ajustes do Sistema › Privacidade e Segurança › Câmera**.

### 7. Ligar o monitor

```bash
./iniciar.sh
```

O script liga a câmera e abre o dashboard. Na janela de vídeo, a caixa fica **verde** para pessoa cadastrada e **vermelha** para desconhecido. Cada entrada é gravada com foto, no máximo uma vez a cada `ALERT_COOLDOWN_SECONDS` por pessoa. Saia com `q` ou com **Ctrl+C**.

Se já existiam dados no banco local antes de criar a chave, envie para a nuvem uma vez:
```bash
.venv/bin/python sincronizar_nuvem.py
```

### 8. Acessar o dashboard

1. No [Console › Authentication › Usuários](https://console.firebase.google.com/project/monitoria-17714/authentication/users), clique em **Adicionar usuário** com e-mail e senha. Crie um usuário para cada pessoa que vai operar o dashboard.
2. Entre em **https://monitoria-17714.web.app**.

O e-mail de quem está logado é o que fica registrado na auditoria.

### 9. (Opcional) Dados de demonstração

```bash
.venv/bin/python demo_dados.py
```

O script **apaga** as entradas e a auditoria (no banco local e no Firebase) e cria dados de demonstração:
- 9 funcionários fictícios;
- cerca de 450 entradas nos últimos 30 dias, nas 4 unidades, incluindo desconhecidos;
- imagens ilustradas no estilo câmera de segurança, com a marca "DEMO";
- o histórico de auditoria correspondente.

Antes de apagar, ele faz backup em `data/backup_AAAAMMDD_HHMMSS/`. Os rostos cadastrados de verdade são mantidos. Para remover um cadastro junto, use `--remover "Nome"`.

---

## Dashboard (Flutter)

| Aba | O que mostra |
|---|---|
| **Alertas** | Funciona como o WhatsApp Web. À esquerda: *Todas as entradas*, uma conversa por pessoa e uma de *Desconhecido*, com contagem de não lidos. À direita: cada entrada com foto, unidade, câmera e confiança. Entradas novas chegam na hora, com aviso na tela. Abrir a conversa marca como visto (✓✓ "Visto por fulano às 14:03") e registra na auditoria. |
| **Estoques 3D › Ocupação** | Mapa 3D das unidades Lapa, Pompeia, Saúde e Granja. Arraste para girar 360°, use a roda para zoom e clique numa unidade para voar até ela. Um segundo clique **entra no estoque**, com prateleiras coloridas pela ocupação. O painel lateral mostra capacidade, entradas e saídas, mix de categorias e itens abaixo do mínimo (dados fixos em `dashboard/lib/estoque3d/dados.dart`). |
| **Estoques 3D › Monitoramento** | Entradas reais por unidade, em colunas 3D (ciano para cadastrados, vermelho para desconhecidos). Período: Hoje, 7 dias, 30 dias ou datas escolhidas. Mostra **quem mais entrou**, o ranking, as entradas por hora e as últimas entradas. |
| **Auditoria** | Aba *Entradas* (com quem visualizou) e aba *Ações do sistema* (monitor iniciado ou parado, entradas, alertas vistos, cadastros, exportações, erros de câmera, retenção LGPD). Filtros e **Exportar CSV**, que abre no Excel. A própria exportação fica registrada. |

**Desenvolver:**
```bash
cd dashboard
flutter run -d chrome     # ou: flutter run -d macos
```

**Publicar uma nova versão** (precisa estar logado no Firebase CLI com acesso ao projeto):
```bash
./publicar.sh
```
O script gera o build e publica no Firebase. Cada publicação ganha um código próprio no endereço do app, então um F5 já mostra a versão nova (sem aba anônima). Para conferir qual versão está no ar, clique na letra do seu usuário (ao lado de "Sair"): aparece `MonitorIA vX.Y.Z (build N)`, que vem do `version:` do `dashboard/pubspec.yaml`. Suba esse número a cada entrega.

Se mudar as regras de segurança: `firebase deploy --only firestore:rules`.

**App de Mac:**
```bash
cd dashboard
flutter build macos --release
open build/macos/Build/Products/Release/monitor_dashboard.app
```

---

## Firebase (projeto MonitorIA · `monitoria-17714`)

- **Hosting:** serve o dashboard web.
- **Firestore** (`southamerica-east1`, São Paulo):

| Coleção | Conteúdo | Quem grava |
|---|---|---|
| `eventos/{id}` | entrada (pessoa, unidade, câmera, data e hora, visto por) | monitor; o dashboard só marca "visto" |
| `fotos/{id}` | foto da entrada em miniatura (base64) | monitor |
| `pessoas/{id}` e `fotos_pessoas/{id}` | cadastros e foto do rosto | monitor |
| `auditoria/{id}` | log de auditoria | monitor; o dashboard só cria "alerta visualizado" e "exportação", no próprio e-mail |
| `status/monitor` | se o monitor está rodando | monitor |

- **Authentication:** e-mail e senha.
- **Regras** (`firestore.rules`):
  - só usuários logados leem os dados;
  - registros de auditoria **nunca** podem ser alterados nem apagados pelo dashboard;
  - o usuário só registra ações no próprio nome.

As fotos ficam em miniatura no Firestore para o projeto rodar no plano gratuito (Spark). O Firebase Storage exige o plano Blaze.

---

## Câmeras Intelbras e várias unidades

Use câmeras IP com RTSP. A linha VIP funciona com certeza; nas Wi-Fi iM/Mibo, confirme o RTSP antes de comprar. No `.env` da máquina ligada à câmera:

```ini
CAMERA_SOURCE=rtsp://admin:SENHA@192.168.1.50:554/cam/realmonitor?channel=1&subtype=0
CAMERA_NAME=Câmera Recebimento Granja
CAMERA_LOCATION=Granja
SHOW_PREVIEW=0
```

`subtype=1` usa o stream secundário, mais leve, para quando a CPU sofrer.

**Uma máquina por unidade:** em cada uma, repita os passos 1 a 7 com o seu próprio `.env` e **a sua própria chave** (passo 4). Todas gravam no mesmo Firestore, e o dashboard junta tudo.

> Os cadastros de rosto ficam no banco local de cada máquina. Cadastre em cada unidade as pessoas que circulam nela.

---

## Servidor MCP (Claude)

O arquivo `.mcp.json` registra o servidor `monitor` para o Claude Code. Ajuste os caminhos se clonar em outra pasta. No Claude Desktop, adicione o mesmo bloco em *Configurações › Desenvolvedor › Editar configuração*.

| Ferramenta | Para quê |
|---|---|
| `listar_entradas` | entradas por data, pessoa ou local |
| `resumo_do_dia` | total do dia, desconhecidos e horários de cada pessoa |
| `ver_foto` | foto de uma entrada |
| `listar_pessoas` / `cadastrar_pessoa` / `remover_pessoa` | gestão dos cadastros |
| `status_sistema` | se o monitor está rodando e qual foi o último evento |
| `testar_whatsapp` | mensagem de teste ao gestor |

O MCP lê o banco local da máquina onde roda.

---

## (Opcional) Alertas por WhatsApp (Evolution API, gratuita)

1. Abra o Docker Desktop e rode `docker compose up -d`. A chave vem de `EVOLUTION_API_KEY` no `.env`: gere uma com `openssl rand -hex 16`.
2. Acesse http://localhost:8080/manager e entre com essa chave.
3. Crie a instância **monitor** e leia o QR Code com o WhatsApp do número que vai *enviar* os alertas. Use um chip separado: a Evolution API não é oficial e o número pode ser bloqueado.
4. No `.env`, preencha `WHATSAPP_GESTOR=55DDDNUMERO` (pode ter vários, separados por vírgula) e reinicie o monitor.

Para receber alerta só de desconhecidos: `ALERT_ON=desconhecidos`.

---

## LGPD

Para a LGPD, biometria facial é **dado pessoal sensível**. Antes de usar com pessoas reais:
- coloque aviso visível de "ambiente monitorado com reconhecimento facial";
- defina a base legal (segurança patrimonial) e colete a ciência dos funcionários cadastrados;
- ajuste `RETENTION_DAYS` (padrão: 90). Fotos e entradas mais antigas são apagadas automaticamente, inclusive no Firebase;
- restrinja quem tem usuário no dashboard e trate o `firebase-key.json` como senha de administrador (passo 4).

---

## Ajustes finos (`.env`)

| Variável | Padrão | Para quê |
|---|---|---|
| `MATCH_THRESHOLD` | 0.40 | Suba se houver confusão entre pessoas; desça se não reconhecer quem está cadastrado |
| `MIN_FACE_PX` | 60 | Tamanho mínimo do rosto em pixels; diminua se a câmera estiver longe |
| `ALERT_COOLDOWN_SECONDS` | 120 | Intervalo mínimo entre entradas da mesma pessoa |
| `DETECT_EVERY_N_FRAMES` | 3 | Analisa 1 a cada N quadros; aumente se a CPU sofrer |
| `SHOW_PREVIEW` | 1 | 0 para rodar sem janela de vídeo |
| `RETENTION_DAYS` | 90 | Retenção de fotos e entradas (LGPD) |
| `FIREBASE_KEY` | firebase-key.json | Caminho da chave do passo 4 |

---

## Estrutura

```
monitorar.py          serviço da câmera (reconhecimento + registro + envio ao Firebase)
cadastrar.py          cadastro de pessoas (webcam ou fotos)
demo_dados.py         limpa a base e cria dados de demonstração
sincronizar_nuvem.py  envia o banco local para o Firebase
mcp_server.py         servidor MCP para o Claude
monitor/              núcleo: config, banco, IA facial, Firebase, WhatsApp
dashboard/            app Flutter (web + macOS)
firestore.rules       regras de segurança do Firestore
api.py                API local antiga (opcional; o dashboard não depende dela)
```

## Problemas comuns

- **"Não consegui abrir a câmera":** libere a câmera para o app que roda o comando em *Ajustes do Sistema › Privacidade e Segurança › Câmera*. O monitor tenta de novo a cada 5 segundos.
- **Entradas não aparecem no dashboard:** confira se o `firebase-key.json` está na pasta (o `iniciar.sh` avisa) e se o log mostra `Firebase ativo`.
- **"E-mail ou senha incorretos" no login:** o usuário precisa ser criado no console (passo 8).
- **A mesma pessoa gera duas entradas:** ela está cadastrada com dois nomes. Remova um com `cadastrar.py --remover`.
