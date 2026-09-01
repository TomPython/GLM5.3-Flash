# 方案 A：故障排查

本文只描述 KTransformers + SGLang-KT。Lsglang v1.4.15 方案 B 的热环境、tool parser 与
Docker 排查见[方案 B 故障排查](../solution-b-lsglang/docs/TROUBLESHOOTING.md)。

## 安装阶段

### Python 版本不满足

PyPI 包要求 Python 3.11+。如果系统默认 Python 较旧：

```bash
PYTHON_BIN=python3.12 ./scripts/install.sh
```

不要把 KTransformers 安装进已有的大型推理环境；使用独立 venv 可减少 Torch、Triton、
FlashInfer 和 SGLang 冲突。

### `pip check` 失败

不要忽略。删除 `.venv` 后重新安装固定版本，并在 issue 中附上 Python 版本、平台和完整
`pip check` 输出。

## 启动阶段

### 进程被 OOM killer 终止

官方 FP8 权重约 306 GiB。启动前应有至少 350 GB 可用 RAM，而不是只看总 RAM。

```bash
grep -E 'MemTotal|MemAvailable' /proc/meminfo
journalctl -k -g 'oom|Out of memory'
```

不要用 swap 代替必要的 DRAM；这通常会导致不可接受的长尾。

### 服务长时间没有 ready

首次加载和 CUDA Graph capture 可能需要 7–9 分钟。使用以下信号判断进度：

- 进程仍存活；
- 主机内存在持续加载后稳定；
- 两卡已有显存占用；
- 日志最终出现 `The server is fired up and ready to roll!`；
- `/v1/models` 返回 HTTP 200。

不要仅凭端口已经监听就开始性能测试。

### custom all-reduce warning

双 RTX 4090 通常没有 NVLink。runtime 可能警告 custom all-reduce 不可用并回退到 NCCL。
只要回退明确且 API 正常，这不是 SM89 kernel 缺失。若希望消除探测，可单独测试
`--disable-custom-all-reduce`，但必须重新跑完整基准，不能假设零影响。

### `--kt-cpuinfer` 的理解错误

该值是每个 TP rank 的 worker 数。TP2/C60 会创建约 120 个 workers，而不是 60。检查
日志中的 `WorkerPool ... [numa:threads]` 行确认实际分配。

## 推理阶段

### decode 突然停顿

这是一个已知但尚未定位的问题。相邻 C48 与 E8/C32/D1 候选曾在约 320、384 或
448-token 区间停止正常推进，server decode 一度降到约 `0.25–0.48 tok/s`，随后客户端
超时。推荐 C60 baseline 目前最长只验证到 192 completion tokens，因此既不能宣称 C60
已复现，也不能宣称它不受影响。

同时采集：

```bash
pidstat -p ALL 1
numastat -p SERVER_PID
nvidia-smi dmon -s pucvmt
vmstat 1
```

记录停顿前后的 server decode 行、token 位置、CPU 利用率、NUMA remote access 和内存
带宽，并在 issue 中报告最长成功输出长度。一次成功的短请求不能覆盖后续长停顿。

优先只读取证 auto-NUMA migration、THP compaction 和 KDA/Mamba state path。未经主机
所有者明确授权，不要修改 sysctl、THP、governor 或 BIOS 来“试试看”。

### MTP 参数被拒绝

这是固定版本的已知边界。不要删除 Python guard 或把错误吞掉后宣称 MTP 已启用；完整支持
需要模型专用 draft/NextN loader、KV pool、CUDA Graph 和正确性验证。

### 输出速度低于其他机器

混合推理通常受 CPU 内存带宽、NUMA、vector kernel 和 GPU kernel 配置共同影响。不同 CPU、
内存通道、GPU 架构和 runtime 的数字不能直接复制。请先复现固定 C60/E0/D0 起点，再做
单变量比较。

## 停止与恢复

推理服务器停止后检查：

```bash
nvidia-smi
ss -ltnp | grep ':30000' || true
ps -ef | grep -E 'sglang.launch_server|GLM-5.3-Flash' | grep -v grep || true
```

若一个 TP worker 先退出而另一个仍持有显存，先给进程正常退出时间，再检查容器状态、
GPU compute process 和内核 Xid/OOM；不要立即重启第二个实例争抢同一组 GPU。
