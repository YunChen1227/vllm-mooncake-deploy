#!/bin/bash
# 两台机器都运行，LOCAL_IP 改成本机 IP

LOCAL_IP=11.225.66.164

cat > /tmp/mooncake_config.json <<EOF
{
  "mode": "embedded",
  "metadata_server": "P2PHANDSHAKE",
  "master_server_address": "11.225.66.164:50051",
  "global_segment_size": "32GB",
  "local_buffer_size": "4GB",
  "protocol": "rdma",
  "device_name": "",
  "enable_offload": false,
  "tenant_id": "default"
}
EOF

export MOONCAKE_CONFIG_PATH=/tmp/mooncake_config.json
export MOONCAKE_REQUESTER_LOCAL_HOSTNAME=$LOCAL_IP
export PYTHONHASHSEED=0

nohup vllm serve /mnt/data/nas-fast/GLM-5.3-Flash-FP8 \
  --host 0.0.0.0 \
  --port 8000 \
  --served-model-name GLM-5.3-Flash-FP8 \
  --tensor-parallel-size 8 \
  --enable-expert-parallel \
  --gpu-memory-utilization 0.75 \
  --max-model-len 327680 \
  --max-num-seqs 40 \
  --max-num-batched-tokens 32768 \
  --enable-scale-out \
  --reasoning-parser glm45 \
  --tool-call-parser glm47 \
  --speculative-config '{"method":"mtp","num_speculative_tokens":2}' \
  --kv-events-config '{"enable_kv_cache_events":true,"publisher":"zmq","endpoint":"tcp://*:5557","replay_endpoint":"tcp://*:5600"}' \
  --kv-transfer-config '{"kv_connector":"MooncakeStoreConnector","kv_role":"kv_both","kv_connector_extra_config":{"cache_prefix":"dsv4-flash-0731"}}' \
  > vllm_serve.log 2>&1 &
