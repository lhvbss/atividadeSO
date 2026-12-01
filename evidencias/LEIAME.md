# Evidências — Prints capturados

Esta pasta contém as evidências reais da execução local com ElasticMQ em Docker, `aws-cli`, `produtor.py` e `consumidor.py`:

1. `01-elasticmq-no-ar.png` — Verificação/instalação das dependências Python (`pip install -r requirements.txt`, com `boto3 1.44.17`).
2. `02-criar-fila.png` — Definição das credenciais fictícias no PowerShell e criação da fila `guias` com `VisibilityTimeout=15` (`QueueUrl: http://localhost:9324/000000000000/guias`).
3. `03-produtor-21-mensagens.png` — Terminal do Docker com `softwaremill/elasticmq-native` (`ElasticMQ server 1.7.1`) rodando na porta `9324` e criando a fila `guias` com `MillisVisibilityTimeout(15000)`.
4. `04-consumidor-unico.png` — Consumidor único (`PID 2584`) processando `guia G-R-001` até `guia G-R-020` e registrando a mensagem inválida retornando a cada 15 segundos (`ApproximateReceiveCount`: `'1'`, `'2'`, `'3'`).
5. `05-dois-consumidores.png` — Dois consumidores rodando em paralelo (`PID 32124` e `PID 10216`) dividindo as 20 mensagens válidas (10 pares no `PID 32124` e 10 ímpares no `PID 10216`) e exibindo reentregas de mensagens inválidas.
6. `06-demo-completa.png` — Execução do `produtor.py` enviando os 20 pedidos válidos (`R-001` a `R-020`) e 1 inválido, finalizando com `21 mensagens enviadas`.

*(Opcional)* Caso execute a etapa de DLQ (`./scripts/criar_fila_dlq.sh` e `./scripts/criar_fila_dlq.sh ler`), você pode adicionar aqui um print `07-dlq-opcional.png`.
