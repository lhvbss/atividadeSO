#!/usr/bin/env bash
# Script passo a passo para demonstrar o funcionamento da fila SQS (ElasticMQ)
# no cenário Rota Vital:
#   Etapa 1: Cria a fila "guias" com VisibilityTimeout=15
#   Etapa 2: 1 consumidor + produtor (mostra 20 guias emitidas e a inválida voltando)
#   Etapa 3: 2 consumidores em paralelo + produtor (mostra divisão entre PIDs)
#
# Pré-requisito: o container do ElasticMQ já deve estar rodando em outro terminal:
#   docker run --rm -p 9324:9324 softwaremill/elasticmq-native
#
# Compatível com Git Bash, WSL, Linux e macOS.

set -euo pipefail

# Garante execução a partir da raiz do repositório
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_DIR}"

export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-x}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-x}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:9324}"

# Detecta python3 (Linux/macOS/WSL) ou python (Windows/Git Bash)
if command -v python3 >/dev/null 2>&1; then
  PYTHON_BIN="python3"
elif command -v python >/dev/null 2>&1; then
  PYTHON_BIN="python"
else
  echo "Erro: Python não encontrado no PATH." >&2
  exit 1
fi

PIDS=()
limpar_processos() {
  for pid in "${PIDS[@]:-}"; do
    if kill -0 "${pid}" >/dev/null 2>&1; then
      kill "${pid}" >/dev/null 2>&1 || true
      wait "${pid}" 2>/dev/null || true
    fi
  done
  PIDS=()
}
trap limpar_processos EXIT INT TERM

echo "=== Verificando conexão com ElasticMQ em ${ENDPOINT_URL} ==="
if ! aws sqs list-queues --endpoint-url "${ENDPOINT_URL}" >/dev/null 2>&1; then
  echo "Erro: não foi possível conectar ao ElasticMQ em ${ENDPOINT_URL}." >&2
  echo "Suba o emulador em outro terminal com:" >&2
  echo "  docker run --rm -p 9324:9324 softwaremill/elasticmq-native" >&2
  exit 1
fi

echo ""
echo "=== Etapa 1: Criando a fila 'guias' (VisibilityTimeout=15) ==="
bash "${SCRIPT_DIR}/criar_fila.sh"

echo ""
echo "=== Etapa 2: 1 consumidor processando 20 válidas + 1 inválida ==="
echo "Iniciando consumidor em segundo plano..."
"${PYTHON_BIN}" -u consumidor.py &
PIDS+=("$!")
sleep 2

echo "Executando produtor (enviando 21 mensagens)..."
"${PYTHON_BIN}" produtor.py

echo "Aguardando 35 segundos para observar a mensagem inválida voltar após o VisibilityTimeout (15s)..."
sleep 35

echo "Encerrando consumidor da Etapa 2..."
limpar_processos

echo ""
echo "=== Etapa 3: 2 consumidores dividindo o trabalho ==="
echo "Limpando mensagens restantes da etapa anterior (purge-queue)..."
GUIAS_URL=$(aws sqs get-queue-url --queue-name guias --endpoint-url "${ENDPOINT_URL}" --query 'QueueUrl' --output text)
aws sqs purge-queue --queue-url "${GUIAS_URL}" --endpoint-url "${ENDPOINT_URL}" || true

echo "Iniciando Consumidor A e Consumidor B em paralelo..."
"${PYTHON_BIN}" -u consumidor.py &
PIDS+=("$!")
"${PYTHON_BIN}" -u consumidor.py &
PIDS+=("$!")
sleep 2

echo "Executando produtor novamente (enviando 21 mensagens)..."
"${PYTHON_BIN}" produtor.py

echo "Aguardando 20 segundos para observar a divisão de mensagens entre os dois PIDs..."
sleep 20

echo "Encerrando consumidores da Etapa 3..."
limpar_processos

echo ""
echo "Demonstração concluída!"
