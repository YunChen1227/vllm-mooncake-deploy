#!/bin/bash
# 所有节点运行同一个脚本，依赖平台注入的环境变量: RANK_ID, RANK_IP, MASTER_ADDRESS
#   rank 0 : mooncake_master + vllm serve
#   rank !0: 等 mooncake_master 就绪后启动 vllm serve
set -u -o pipefail

NAS_MODEL_PATH=${MODEL_PATH:-/mnt/data/nas-fast/GLM-5.3-Flash-FP8}
SERVED_MODEL_NAME=${SERVED_MODEL_NAME:-GLM-5.3-Flash-FP8}
LOCAL_MODEL_DIR=${LOCAL_MODEL_DIR:-$(pwd)/$(basename "$NAS_MODEL_PATH")}
MOONCAKE_PORT=${MOONCAKE_PORT:-50051}
VLLM_PORT=${VLLM_PORT:-8000}
KV_EVENT_PORT=${KV_EVENT_PORT:-5557}
KV_REPLAY_PORT=${KV_REPLAY_PORT:-5600}
LOG_DIR=${LOG_DIR:-$(pwd)}

echo "RANK_ID=$RANK_ID RANK_IP=$RANK_IP MASTER_ADDRESS=$MASTER_ADDRESS"
echo "NAS_MODEL_PATH=$NAS_MODEL_PATH LOCAL_MODEL_DIR=$LOCAL_MODEL_DIR LOG_DIR=$LOG_DIR"

wait_port() {
  until nc -zw3 "$1" "$2" 2>/dev/null; do
    echo "waiting $1:$2 ....."
    sleep 5
  done
}

# 先把 NAS 模型拷到容器当前目录，再用本地路径加载
echo "copying model: $NAS_MODEL_PATH -> $LOCAL_MODEL_DIR"
mkdir -p "$LOCAL_MODEL_DIR"
if command -v rsync >/dev/null 2>&1; then
  rsync -a --info=progress2 "$NAS_MODEL_PATH"/ "$LOCAL_MODEL_DIR"/
else
  cp -a "$NAS_MODEL_PATH"/. "$LOCAL_MODEL_DIR"/
fi
echo "model copy done"

if [ "$RANK_ID" -eq 0 ]; then
  nohup mooncake_master --port "$MOONCAKE_PORT" > "$LOG_DIR/mooncake_master.log" 2>&1 &
  wait_port 127.0.0.1 "$MOONCAKE_PORT"
else
  wait_port "$MASTER_ADDRESS" "$MOONCAKE_PORT"
fi

cat > /tmp/mooncake_config.json <<EOF
{
  "mode": "embedded",
  "metadata_server": "P2PHANDSHAKE",
  "master_server_address": "$MASTER_ADDRESS:$MOONCAKE_PORT",
  "global_segment_size": "32GB",
  "local_buffer_size": "4GB",
  "protocol": "rdma",
  "device_name": "",
  "enable_offload": false,
  "tenant_id": "default"
}
EOF

export MOONCAKE_CONFIG_PATH=/tmp/mooncake_config.json
export MOONCAKE_REQUESTER_LOCAL_HOSTNAME=$RANK_IP
export PYTHONHASHSEED=0

# 前台运行，进程退出则 pod 退出
# 监控说明:
#   /metrics 默认开启（勿加 --disable-log-stats）
#   --enable-prompt-tokens-details ≈ SGLang --enable-cache-report
#   MooncakeStore 指标也会挂到 /metrics（如 vllm:mooncake_store_*）
vllm serve "$LOCAL_MODEL_DIR" \
  --host 0.0.0.0 \
  --port "$VLLM_PORT" \
  --served-model-name "$SERVED_MODEL_NAME" \
  --tensor-parallel-size 8 \
  --enable-expert-parallel \
  --gpu-memory-utilization 0.75 \
  --max-model-len 327680 \
  --max-num-seqs 40 \
  --max-num-batched-tokens 32768 \
  --enable-scale-out \
  --enable-auto-tool-choice \
  --reasoning-parser glm45 \
  --tool-call-parser glm47 \
  --enable-prompt-tokens-details \
  --enable-force-include-usage \
  --enable-per-request-metrics \
  --enable-server-load-tracking \
  --kv-cache-metrics \
  --kv-cache-metrics-sample 0.01 \
  --per-request-spec-decode-metrics summary \
  --speculative-config '{"method":"mtp","num_speculative_tokens":2}' \
  --kv-events-config "{\"enable_kv_cache_events\":true,\"publisher\":\"zmq\",\"endpoint\":\"tcp://*:$KV_EVENT_PORT\",\"replay_endpoint\":\"tcp://*:$KV_REPLAY_PORT\"}" \
  --kv-transfer-config '{"kv_connector":"MooncakeStoreConnector","kv_role":"kv_both","kv_connector_extra_config":{"cache_prefix":"dsv4-flash-0731"}}' \
  2>&1 | tee "$LOG_DIR/vllm_serve.log"
