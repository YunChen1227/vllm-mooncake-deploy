#!/bin/bash
# 只在机器 A (11.225.66.164) 上运行，等两台 vLLM 都起来后再启动

nohup vllm-router \
  --host 0.0.0.0 --port 30000 \
  --policy kv_aware \
  --kv-aware-session-affinity-ttl-secs 1800 \
  --worker-urls http://11.225.66.164:8000 http://11.225.66.160:8000 \
  --intra-node-data-parallel-size 1 \
  --kv-event-model GLM-5.3-Flash-FP8 \
  --kv-event-source http://11.225.66.164:8000=tcp://11.225.66.164:5557 \
  --kv-event-source http://11.225.66.160:8000=tcp://11.225.66.160:5557 \
  --kv-event-replay-source http://11.225.66.164:8000=tcp://11.225.66.164:5600 \
  --kv-event-replay-source http://11.225.66.160:8000=tcp://11.225.66.160:5600 \
  --kv-event-block-size 16 \
  > vllm_router.log 2>&1 &
