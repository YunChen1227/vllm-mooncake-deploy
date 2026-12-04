#!/bin/bash
# 只在机器 A (11.225.66.164) 上运行

nohup mooncake_master --port 50051 > mooncake_master.log 2>&1 &
