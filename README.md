# Atividade Individual 2: Mensageria — Sistema Rota Vital

Repositório da atividade acadêmica de **Infraestrutura de Software** (ADS — CESAR School).

---

## 1. Visão geral e caminho escolhido

Este projeto implementa uma comunicação assíncrona baseada em fila de mensagens compatível com o **Amazon SQS**, aplicada ao cenário do sistema **Rota Vital**: um hospital emite requisições de transporte e o sistema gera a guia correspondente de forma assíncrona.

- **Caminho escolhido:** **Caminho A — ElasticMQ local em Docker**, sem necessidade de conta em provedor de nuvem. O código utiliza a biblioteca oficial `boto3` apontando para o endpoint local (`http://localhost:9324`) via variáveis de ambiente, o que permite migrar para o Amazon SQS real apenas ajustando as credenciais e removendo o `endpoint_url`.

Na prática, o repositório demonstra quatro conceitos fundamentais de mensageria:

1. **Confirmação explícita (`delete_message`)**: a mensagem só sai da fila depois que o consumidor termina de processá-la sem erros.
2. **Escalabilidade horizontal com múltiplos consumidores**: vários consumidores conectados à mesma fila dividem o trabalho entre si.
3. **Entrega pelo menos uma vez (*at-least-once delivery*)**: em filas padrão SQS, uma mensagem pode ser entregue mais de uma vez em cenários de falha ou atraso, exigindo atenção à idempotência no consumidor.
4. **Retorno após *Visibility Timeout***: quando o processamento falha e a mensagem não é apagada, ela fica invisível pelo tempo configurado (`15s`) e depois volta à fila para nova tentativa.

### Estrutura do repositório

```text
/
├── README.md
├── requirements.txt            # Dependência Python (boto3)
├── consumidor.py               # Consumidor da fila "guias" (com flag --idempotente opcional)
├── produtor.py                 # Produtor que envia 20 pedidos válidos + 1 inválido
├── scripts/
│   ├── criar_fila.sh           # Cria a fila "guias" com VisibilityTimeout=15
│   ├── criar_fila_dlq.sh       # Opcional: cria "guias-dlq" e RedrivePolicy (maxReceiveCount=3)
│   └── rodar_demo.sh           # Passo a passo automatizado da demonstração
└── evidencias/
    ├── .gitkeep
    ├── LEIAME.md               # Índice das evidências capturadas
    ├── 01-elasticmq-no-ar.png
    ├── 02-criar-fila.png
    ├── 03-produtor-21-mensagens.png
    ├── 04-consumidor-unico.png
    ├── 05-dois-consumidores.png
    └── 06-demo-completa.png
```

---

## 2. Pré-requisitos

- **Docker** (para executar o emulador `softwaremill/elasticmq-native`)
- **AWS CLI v2** (`aws --version`)
- **Python 3.12** (ou superior) e `pip`
- **boto3** (listado em `requirements.txt`)
- Terminal compatível com Bash (**Git Bash**, **WSL**, **Linux** ou **macOS**) ou **PowerShell** no Windows

Instale a dependência Python (recomendado em um ambiente virtual):

```bash
python -m venv .venv
# Linux/macOS/WSL:
source .venv/bin/activate
# Windows (Git Bash):
# source .venv/Scripts/activate

pip install -r requirements.txt
```

---

## 3. Como rodar

### Passo 1 — Subir o ElasticMQ em Docker

Em um primeiro terminal (mantenha este terminal aberto durante todo o teste):

```bash
docker run --rm -p 9324:9324 softwaremill/elasticmq-native
```

### Passo 2 — Configurar credenciais fictícias e criar a fila `guias`

Em um segundo terminal, na raiz do repositório, defina as credenciais fictícias exigidas pelo AWS CLI:

- **Bash (Git Bash / WSL / Linux / macOS):**
  ```bash
  export AWS_ACCESS_KEY_ID=x AWS_SECRET_ACCESS_KEY=x AWS_DEFAULT_REGION=us-east-1
  ```
- **PowerShell (Windows):**
  ```powershell
  $env:AWS_ACCESS_KEY_ID="x"
  $env:AWS_SECRET_ACCESS_KEY="x"
  $env:AWS_DEFAULT_REGION="us-east-1"
  ```

Crie a fila `guias` com `VisibilityTimeout=15` executando o script (em Bash):

```bash
./scripts/criar_fila.sh
```

Ou diretamente com o comando (Bash ou PowerShell):

```bash
aws sqs create-queue --queue-name guias --attributes VisibilityTimeout=15 --endpoint-url http://localhost:9324
```

### Passo 3 — Testar 1 consumidor + produtor (visibilidade, confirmação e reentrega)

1. No **Terminal 2**, inicie um consumidor:

   ```bash
   python consumidor.py
   ```

2. Em um **Terminal 3**, execute o produtor (certifique-se de ativar o mesmo `.venv`, se estiver usando um):

   ```bash
   python produtor.py
   ```

3. Observe no **Terminal 2**:
   - As **20 requisições válidas** (`R-001` a `R-020`) geram as guias `G-R-001` a `G-R-020` e são apagadas da fila.
   - A **1 requisição inválida** (`{"hospital": "H-Recife"}`, sem `requisicaoId`) levanta `ValueError("mensagem sem requisicaoId")`, não é apagada e **reaparece a cada ~15 segundos** com o atributo `ApproximateReceiveCount` aumentando (`1`, `2`, `3`...).
   - Pressione `Ctrl+C` no Terminal 2 para encerrar o consumidor.

### Passo 4 — Testar 2 consumidores dividindo o trabalho

1. Caso a mensagem inválida do Passo 3 ainda esteja na fila, limpe a fila antes de iniciar:

   ```bash
   aws sqs purge-queue --queue-url http://localhost:9324/000000000000/guias --endpoint-url http://localhost:9324
   ```

2. Abra **dois terminais** diferentes (Terminal 2 e Terminal 4) e inicie o consumidor em cada um deles:

   ```bash
   python consumidor.py
   ```

   Anote o **PID** exibido no log inicial de cada terminal.

3. No **Terminal 3**, rode o produtor novamente:

   ```bash
   python produtor.py
   ```

4. Observe nos dois terminais de consumidores:
   - Como as mensagens foram **divididas entre os dois PIDs**.
   - Se a **ordem** (`R-001`..`R-020`) foi mantida ou não.

### Passo 5 — Demonstração automatizada (opcional)

Em ambiente Bash (Git Bash / WSL / Linux / macOS), você também pode executar o roteiro automatizado comentando passo a passo com:

```bash
./scripts/rodar_demo.sh
```

### Passo 6 — Melhoria opcional: consumidor idempotente e DLQ

- **Modo idempotente:** mantém em memória um conjunto de `requisicaoId` já processados para ignorar (mas apagar da fila) eventuais duplicatas:

  ```bash
  python consumidor.py --idempotente
  ```

- **Dead-Letter Queue (DLQ):** cria a fila `guias-dlq` e configura `RedrivePolicy` com `maxReceiveCount=3` na fila `guias`, fazendo a mensagem inválida sair da fila principal após 3 falhas:

  ```bash
  ./scripts/criar_fila_dlq.sh
  ```

  Depois de rodar o produtor e um consumidor por ~45 segundos (3 tentativas x 15 s), leia a mensagem movida para a DLQ com:

  ```bash
  ./scripts/criar_fila_dlq.sh ler
  ```

---

## 4. Resultados observados

Abaixo estão os resultados reais obtidos na execução local em Windows (PowerShell + Docker Desktop com `softwaremill/elasticmq-native` v1.7.1), acompanhados dos prints capturados em [`evidencias/`](evidencias/).

### 4.1 Infraestrutura — Dependências, ElasticMQ no ar e criação da fila

1. **Dependências (`boto3 1.44.17`):** validadas com `pip install -r requirements.txt`.

   ![Instalação das dependências via requirements.txt](./evidencias/01-elasticmq-no-ar.png)

2. **ElasticMQ em Docker:** servidor `ElasticMQ server (1.7.1)` iniciado na porta `9324` (`http://localhost:9324`) em `64 ms`. Nos logs do container também é possível confirmar a criação da fila `guias` com `MillisVisibilityTimeout(15000)` (15 segundos).

   ![Logs do servidor ElasticMQ rodando em Docker na porta 9324](./evidencias/03-produtor-21-mensagens.png)

3. **Criação da fila (`aws sqs create-queue`):** após tentar sem região (erro `NoRegion`) e configurar as variáveis fictícias `$env:AWS_ACCESS_KEY_ID="x"`, `$env:AWS_SECRET_ACCESS_KEY="x"` e `$env:AWS_DEFAULT_REGION="us-east-1"`, a fila foi criada com `VisibilityTimeout=15`, retornando `"QueueUrl": "http://localhost:9324/000000000000/guias"`.

   ![Criação da fila guias com VisibilityTimeout=15 via AWS CLI](./evidencias/02-criar-fila.png)

### 4.2 Produtor (`produtor.py`)

O `produtor.py` publicou as 20 mensagens válidas (`R-001` a `R-020`, `hospital="H-Recife"`) e 1 mensagem inválida (`{"hospital": "H-Recife"}`, sem `requisicaoId`) entre `15:13:50` e `15:13:51`, encerrando com `21 mensagens enviadas`:

```text
[2026-12-01 15:13:50] Enviada (1/21) MessageId=0a33165c-82a2-4147-8e1f-5131480dfe98 | {"requisicaoId": "R-001", "hospital": "H-Recife"}
...
[2026-12-01 15:13:51] Enviada (20/21) MessageId=9f0ff59e-6a8f-4981-b1c7-18eb8194961f | {"requisicaoId": "R-020", "hospital": "H-Recife"}
[2026-12-01 15:13:51] Enviada (21/21) MessageId=5ca6a415-83ad-4991-8970-ef64fe46f454 | {"hospital": "H-Recife"}
[2026-12-01 15:13:51] 21 mensagens enviadas
```

![Execução do produtor.py enviando 21 mensagens](./evidencias/06-demo-completa.png)

### 4.3 Consumidor único — processamento das 20 guias e reentrega da mensagem inválida

O `consumidor.py` (PID `2584`, iniciado às `15:13:16`) processou todas as 20 requisições válidas (`guia G-R-001` até `guia G-R-020`) entre `15:13:50` e `15:13:51` e as removeu da fila. A mensagem inválida falhou e voltou exatamente a cada **15 segundos** (`15:13:51` → `15:14:06` → `15:14:21`), incrementando o `ApproximateReceiveCount` (`'1'`, `'2'`, `'3'`):

```text
[2026-12-01 15:13:16] [PID 2584] Consumidor iniciado (modo=padrão) | QueueUrl=http://localhost:9324/000000000000/guias | Pressione Ctrl+C para sair.
[2026-12-01 15:13:50] [PID 2584] guia G-R-001 | hospital=H-Recife
...
[2026-12-01 15:13:51] [PID 2584] guia G-R-020 | hospital=H-Recife
[2026-12-01 15:13:51] [PID 2584] falhou; volta para a fila: mensagem sem requisicaoId | Attributes={'ApproximateReceiveCount': '1'}
[2026-12-01 15:14:06] [PID 2584] falhou; volta para a fila: mensagem sem requisicaoId | Attributes={'ApproximateReceiveCount': '2'}
[2026-12-01 15:14:21] [PID 2584] falhou; volta para a fila: mensagem sem requisicaoId | Attributes={'ApproximateReceiveCount': '3'}
[2026-12-01 15:14:31] [PID 2584] Encerrado pelo usuário (Ctrl+C).
```

![Consumidor único processando 20 guias e reentregando a mensagem inválida](./evidencias/04-consumidor-unico.png)

### 4.4 Dois consumidores em paralelo — divisão por PID e ordenação

Com dois terminais rodando `python consumidor.py` simultaneamente (`15:22:41`–`15:22:42`), as 20 mensagens válidas do novo lote foram divididas meio a meio (**10 mensagens para cada PID**), além de reentregas de mensagens inválidas sem `requisicaoId` (incluindo itens remanescentes de execuções anteriores que ainda estavam na fila):

| Consumidor | PID observado | Quantidade de mensagens válidas processadas | Quais `requisicaoId` recebeu |
| --- | --- | --- | --- |
| Terminal A (esquerda) | `32124` | 10 | Pares: `R-002`, `R-004`, `R-006`, `R-008`, `R-010`, `R-012`, `R-014`, `R-016`, `R-018`, `R-020` |
| Terminal B (direita) | `10216` | 10 | Ímpares: `R-001`, `R-003`, `R-005`, `R-007`, `R-009`, `R-011`, `R-013`, `R-015`, `R-017`, `R-019` |

Trecho resumido do comportamento observado nos dois terminais:

```text
Terminal A [PID 32124]: processou G-R-002, G-R-004, ..., G-R-020 (15:22:41–15:22:42) e recebeu falhas da mensagem inválida (ApproximateReceiveCount '3', '7' às 15:22:31 e '4', '8' às 15:22:46).
Terminal B [PID 10216]: processou G-R-001, G-R-003, ..., G-R-019 (15:22:41–15:22:42) e recebeu falhas da mensagem inválida (ApproximateReceiveCount '1' às 15:22:42, '2' às 15:22:57 e '9', '5' às 15:23:01).
```

![Dois consumidores com PIDs 32124 e 10216 dividindo mensagens em paralelo](./evidencias/05-dois-consumidores.png)

*(Nota: as etapas opcionais de DLQ via `./scripts/criar_fila_dlq.sh` e modo `--idempotente` estão implementadas e documentadas no Passo 6, não tendo sido capturadas nos prints acima.)*

---

## 5. Respostas às 5 perguntas

### 1) Por que o consumidor só apaga a mensagem depois de processar? O que aconteceria se apagasse antes?

Na arquitetura de mensageria do SQS, retirar uma mensagem da fila (`receive_message`) **não** a remove definitivamente; ela apenas fica temporariamente invisível para outros consumidores. O comando `delete_message` funciona como a confirmação (*ack*) de que o trabalho foi concluído com sucesso e que o registro pode ser descartado da fila.

Se o consumidor apagasse a mensagem **antes** de executar `processar(pedido)` e ocorresse qualquer problema durante o processamento — como uma exceção de validação, uma queda de energia, falta de memória ou falha de conexão com o banco de dados — a mensagem já teria sido removida da fila e a requisição do hospital seria perdida silenciosamente, sem chance de reprocessamento. Ao apagar somente depois que `processar(pedido)` termina sem erro, garantimos que falhas não causem perda de requisições.

> **Observação prática no experimento:** na mensagem `{"hospital": "H-Recife"}` (sem `requisicaoId`), `processar(pedido)` lançou `ValueError("mensagem sem requisicaoId")` antes do `delete_message`. Como a confirmação não foi enviada, a mensagem permaneceu na fila e voltou a ser entregue ao consumidor `PID 2584` a cada 15 segundos (`15:13:51`, `15:14:06` e `15:14:21`).

---

### 2) Com dois consumidores, como as mensagens se dividiram? A ordem foi mantida? O que a documentação do SQS diz sobre ordem nas filas padrão?

Quando dois ou mais consumidores fazem `receive_message` na mesma fila padrão, o broker distribui as mensagens disponíveis entre eles conforme chegam as requisições de leitura e respeitando o `MaxNumberOfMessages` (que no nosso código é `10`). Na prática, os consumidores funcionam no padrão *competing consumers*, dividindo a carga sem que ambos processem a mesma mensagem simultaneamente enquanto o *visibility timeout* estiver ativo.

A ordem estrita **não** é garantida em filas padrão. De acordo com a documentação oficial do Amazon SQS (*Standard queues*), as filas padrão oferecem apenas **ordenação de melhor esforço (*best-effort ordering*)**, ou seja, o SQS tenta preservar a ordem em que as mensagens foram enviadas, mas não garante que elas serão entregues e processadas exatamente nessa sequência — especialmente quando há múltiplos consumidores concorrendo em paralelo, velocidades diferentes de processamento ou mensagens que retornam à fila após falhas. Se ordenação estrita fosse um requisito obrigatório, seria necessário usar uma fila **FIFO** (`.fifo`).

> **Observação prática no experimento:** as 20 mensagens válidas foram divididas exatamente em **10 para cada consumidor** — o `PID 10216` processou as ímpares (`R-001` a `R-019`) e o `PID 32124` processou as pares (`R-002` a `R-020`) entre `15:22:41` e `15:22:42`. Como ambos rodaram em paralelo, não houve garantia de ordem global entre os dois terminais, e as mensagens inválidas que voltaram à fila após falha foram intercaladas fora da sequência original.

---

### 3) Entrega "pelo menos uma vez": o que isso exige do consumidor? Como torná-lo idempotente?

A entrega **pelo menos uma vez** (*at-least-once delivery*) significa que a fila garante que toda mensagem válida será entregue ao menos uma vez, mas **não garante** que ela nunca será entregue em duplicidade. Isso pode acontecer, por exemplo, se um consumidor terminar de gerar a guia, mas cair antes de enviar o `delete_message`, ou se o processamento demorar mais que o `VisibilityTimeout` e outro consumidor pegar a mesma mensagem novamente.

Por causa disso, o consumidor precisa ser **idempotente**: processar a mesma mensagem duas ou mais vezes deve produzir exatamente o mesmo efeito final de processá-la uma única vez (sem emitir duas guias duplicadas para a mesma requisição). Na prática, isso é feito de algumas formas:

- **Chave de idempotência (`requisicaoId`) com registro de processados:** antes de executar a ação, o consumidor verifica se aquele `requisicaoId` já consta em uma tabela do banco de dados, cache (como Redis) ou conjunto em memória. Se já foi processado, ele ignora a geração de nova guia e apenas apaga a duplicata da fila. No `consumidor.py`, essa ideia foi implementada na flag `--idempotente` usando um `set` em memória (em produção, esse controle ficaria em um banco compartilhado entre todos os consumidores).
- **Operações naturalmente idempotentes:** por exemplo, gravar a guia usando `requisicaoId` como chave primária única no banco (`INSERT ... ON CONFLICT DO NOTHING` ou `UPSERT`), garantindo no próprio armazenamento que não haverá duplicidade.

> **Observação prática no experimento:** como visto na mensagem inválida que retornou com `ApproximateReceiveCount` subindo (`1`, `2`, `3`, até `9` nas execuções acumuladas), a fila reentrega mensagens não confirmadas repetidas vezes. Se uma mensagem válida falhar depois do efeito colateral (ou estourar os 15 s de timeout), ela voltará e será reprocessada — por isso a checagem por `requisicaoId` (como na flag `--idempotente` de `consumidor.py`) evita emissão dupla de guias.

---

### 4) Explicar *visibility timeout* com o que foi visto na mensagem inválida. Para que serve uma DLQ?

O **visibility timeout** é o intervalo de tempo durante o qual uma mensagem entregue a um consumidor fica oculta dos demais consumidores da fila, evitando que dois trabalhadores processem o mesmo item ao mesmo tempo. Quando configuramos a fila `guias` com `VisibilityTimeout=15`, demos ao consumidor 15 segundos para processar a mensagem e chamar `delete_message`.

Na mensagem inválida (`{"hospital": "H-Recife"}`), a função `processar` lançou `ValueError("mensagem sem requisicaoId")` e o bloco `except` não chamou `delete_message`. Por isso, a mensagem permaneceu invisível por 15 segundos e, assim que o tempo expirou, voltou a ficar disponível na fila, sendo entregue novamente com o campo `ApproximateReceiveCount` incrementado.

Sem um limite de tentativas, uma mensagem permanentemente defeituosa (*poison pill*) ficaria voltando para a fila em *loop* infinito, desperdiçando recursos. A **DLQ (*Dead-Letter Queue*)** serve justamente para isolar essas mensagens problemáticas: por meio da `RedrivePolicy` (com `maxReceiveCount=3`, por exemplo), após 3 falhas consecutivas a fila principal move automaticamente a mensagem para `guias-dlq`, liberando a fila principal e permitindo que a equipe investigue o erro com calma depois.

> **Observação prática no experimento:** no teste com consumidor único (`PID 2584`), a mensagem inválida falhou às `15:13:51` (`ApproximateReceiveCount='1'`), reapareceu exatamente 15 s depois às `15:14:06` (`ApproximateReceiveCount='2'`) e novamente 15 s depois às `15:14:21` (`ApproximateReceiveCount='3'`). Inclusive, como a fila não foi limpa antes do teste seguinte com dois consumidores, essas mensagens inválidas continuaram reaparecendo nos PIDs `32124` e `10216` (chegando a `ApproximateReceiveCount='9'`), ilustrando na prática por que uma DLQ (`scripts/criar_fila_dlq.sh`) é essencial em produção.

---

### 5) No Rota Vital, diferença entre o hospital chamar a emissão de guia diretamente (síncrono) e passar por uma fila (assíncrono): o que se ganha e o que se perde?

Se o sistema do hospital chamasse o serviço de emissão de guias diretamente via HTTP/REST (comunicação **síncrona**), o atendimento no hospital ficaria bloqueado esperando a resposta da emissão da guia. Se o serviço de guias estivesse lento, sobrecarregado ou fora do ar, o pedido do hospital falharia imediatamente na tela do usuário.

Ao colocar uma fila SQS no meio (comunicação **assíncrona**), o hospital apenas publica a requisição na fila e segue seu fluxo, enquanto os consumidores processam em segundo plano.

- **O que se ganha:**
  - **Desacoplamento:** o sistema do hospital não precisa conhecer quantos consumidores existem, onde rodam ou se estão momentaneamente offline.
  - **Absorção de picos (*load leveling*):** se vários hospitais enviarem centenas de requisições no mesmo minuto, a fila armazena o excesso e os consumidores processam no ritmo que suportam, sem derrubar o serviço.
  - **Tolerância a falhas e retentativas automáticas:** se um consumidor reiniciar ou falhar temporariamente, a mensagem continua segura na fila e volta após o *visibility timeout*.
  - **Escalabilidade independente:** basta subir mais instâncias de `consumidor.py` para aumentar a vazão.

- **O que se perde (trade-offs):**
  - **Consistência imediata:** a guia não fica pronta na mesma fração de segundo da requisição; existe **consistência eventual** (o hospital recebe a confirmação de recebimento na fila, não a guia pronta na hora).
  - **Simplicidade operacional:** surgem mais componentes para monitorar e manter (broker/fila, DLQ, políticas de retry).
  - **Latência ponta a ponta em carga baixa e rastreabilidade:** acompanhar onde uma requisição está ou retornar erros de validação ao usuário exige mecanismos extras (como status da requisição, *correlation ID* ou notificações/webhooks).
  - **Exigência de idempotência e perda de ordem estrita:** como filas padrão entregam pelo menos uma vez e em *best-effort ordering*, o consumidor precisa lidar com possíveis duplicatas e ausência de garantia rígida de ordem.

> **Observação prática no experimento:** o `produtor.py` enviou todas as 21 mensagens em cerca de 1 segundo (`15:13:50` a `15:13:51`) e encerrou imediatamente sem depender do tempo de processamento dos consumidores; quando um consumidor (`PID 32124`) foi encerrado com `Ctrl+C` às `15:22:56`, o outro (`PID 10216`) continuou ativo e absorveu as mensagens pendentes da fila normalmente.

---

## 6. Evidências

Prints salvos na pasta [`evidencias/`](evidencias/LEIAME.md):

| Arquivo | O que comprova |
| --- | --- |
| [`01-elasticmq-no-ar.png`](evidencias/01-elasticmq-no-ar.png) | Instalação/verificação de dependências (`pip install -r requirements.txt` com `boto3 1.44.17`). |
| [`02-criar-fila.png`](evidencias/02-criar-fila.png) | Configuração das credenciais fictícias no PowerShell e criação da fila `guias` com `VisibilityTimeout=15`. |
| [`03-produtor-21-mensagens.png`](evidencias/03-produtor-21-mensagens.png) | Container do ElasticMQ (`1.7.1`) rodando na porta `9324` e criando a fila `guias` com `MillisVisibilityTimeout(15000)`. |
| [`04-consumidor-unico.png`](evidencias/04-consumidor-unico.png) | Consumidor único (`PID 2584`) processando `G-R-001..G-R-020` e reexibindo a mensagem inválida a cada 15 s (`ApproximateReceiveCount` `'1'`, `'2'`, `'3'`). |
| [`05-dois-consumidores.png`](evidencias/05-dois-consumidores.png) | Dois consumidores paralelos (`PID 32124` e `PID 10216`) dividindo igualmente as 20 mensagens válidas (10 pares vs. 10 ímpares) e reentregando mensagens inválidas. |
| [`06-demo-completa.png`](evidencias/06-demo-completa.png) | Execução do `produtor.py` publicando as 20 mensagens válidas + 1 inválida e imprimindo `21 mensagens enviadas`. |

---

## 7. Roteiro do vídeo (até 3 min)

| Tempo | O que mostrar na tela | O que explicar na narração |
| --- | --- | --- |
| **0:00 – 0:30** | Terminal 1 com `docker run` do ElasticMQ rodando e Terminal 2 executando `aws sqs create-queue` (ou `./scripts/criar_fila.sh`) | Apresentar o cenário Rota Vital e o Caminho A (ElasticMQ local compatível com SQS), destacando o `VisibilityTimeout=15`. |
| **0:30 – 1:15** | Terminal 2 com 1 consumidor (`python consumidor.py`) + Terminal 3 rodando `python produtor.py` | Mostrar que o produtor publica 20 mensagens válidas + 1 inválida e encerra rápido; no consumidor, mostrar as 20 guias `G-R-001..G-R-020` sendo confirmadas com `delete_message` após `processar()`. |
| **1:15 – 2:00** | Terminal 2 aguardando o retorno da mensagem inválida | Mostrar a falha (`mensagem sem requisicaoId`), explicar que o `delete_message` não foi chamado e apontar a mensagem voltando após ~15 s com `ApproximateReceiveCount` aumentando (`1`, `2`, `3`). |
| **2:00 – 2:50** | Dois terminais com `python consumidor.py` (PIDs diferentes) + `python produtor.py` | Mostrar os dois consumidores dividindo o lote de mensagens entre PIDs diferentes, comentar sobre entrega *pelo menos uma vez* e *best-effort ordering* das filas padrão SQS. |
| **2:50 – 3:00** | Encerramento rápido no `README.md` / `consumidor.py --idempotente` (ou DLQ) | Fechar resumindo os ganhos de desacoplamento e como o `--idempotente` / DLQ completam a robustez da solução. |

---

## 8. Uso de IA

Em conformidade com a política **PO-CESAR-021**:

- **Ferramenta utilizada:** GitHub Copilot / assistente de código com IA
- **Finalidade:** Gerar o esqueleto inicial dos scripts (`produtor.py`, `consumidor.py`, scripts shell em `scripts/`) e estruturar este `README.md`, além de organizar os registros e análises a partir das evidências capturadas.
- **Como validei:** Executei o código localmente contra o container Docker do ElasticMQ (`softwaremill/elasticmq-native:latest`), comparei os parâmetros do cliente `boto3` e o comportamento da fila padrão (*best-effort ordering*, *at-least-once delivery*, *visibility timeout* e *RedrivePolicy*) com a documentação do Amazon SQS e do ElasticMQ, e conferi todas as saídas reais nos prints salvos em `evidencias/`.
- **Observações adicionais do autor:** No Windows PowerShell, foi necessário definir explicitamente `$env:AWS_ACCESS_KEY_ID`, `$env:AWS_SECRET_ACCESS_KEY` e `$env:AWS_DEFAULT_REGION` antes de executar `aws sqs create-queue` para evitar o erro `NoRegion`.
