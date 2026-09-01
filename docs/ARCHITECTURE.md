# 方案 A：混合推理结构与参数解释

本文只描述 KTransformers + SGLang-KT 的方案 A。`lk_moe` / Lsglang v1.4.15 的方案 B
使用不同的 CPU MoE 实现与服务参数，见[方案 B 指南](../solution-b-lsglang/README.md)。

## 数据路径

GLM-5.3-Flash 的官方 FP8 权重约 306 GiB，无法完整放入一到两张消费级显卡。
KTransformers 的基本思路是：

1. 模型权重主要保留在主机 DRAM；
2. CPU worker 执行大量 MoE expert 计算；
3. GPU 执行注意力、GPU-resident 模块及适合 CUDA Graph 的 decode 工作；
4. TP2 把 GPU 工作分到两张卡，同时每个 TP rank 都创建自己的 CPU worker pool；
5. NUMA、本地内存带宽和线程数共同决定 CPU expert 侧的吞吐与长尾。

因此，显存不是唯一容量门槛。主机 RAM 容量、内存通道数、NUMA placement 和 CPU
vector kernel 同样重要。

## 关键参数

### `--kt-cpuinfer`

这是每个 TP rank 的 worker 数。TP2 下 `60` 不是全机 60 workers，而是每个 rank 60；
已测日志中每个 rank 再分成两个 NUMA pool，各 30 threads。不要直接把物理核心总数填入，
也不要假定线程越少越稳定：C48 在已测主机上变慢并出现重复长停顿。

总 worker 近似为 `kt-cpuinfer × tp-size`。已测机器 64 物理核 / 128 逻辑核，C60/TP2
约为 120 workers。其他机器应从自己的物理核心规模附近起步，再分别测试相邻档位；较小
机器直接复制 C60 可能造成严重 oversubscription。

### `--kt-threadpool-count`

已测双 NUMA 主机使用 `2`。它控制每个 rank 的 worker pool 数，不等同 TP size。

### `--kt-num-gpu-experts`

推荐起点是 `0`。没有真实路由统计时使用 uniform resident experts 可能只增加显存占用，
并不能保证命中热点。先跑通 E0，再基于 route distribution 做单变量实验。

### `--kt-gpu-prefill-token-threshold`

已测稳定路径使用 `2048`，启用 Layerwise Prefill 的默认行为。纯 decode 调试可以单独研究
threshold 0，但不能把不同 prefill profile 的端到端数字直接比较。

### CUDA Graph

`--cuda-graph-bs 1 2 4` 是已测设置。首次启动的 graph capture 会显著增加 ready 时间；
不要把冷启动时间计入稳态 decode。

由于已测配置 `max-running-requests=1`，实验 harness 可以把 `bs=1` 作为降低启动成本的
独立候选，但这不是当前发布的已验证默认值。修改后必须从完整 `ServerArgs` 核对 effective
graph batch；若提高并发，则要一起重新设计 `max-running-requests` 与 graph batch。

## 正确的调优顺序

1. 固定模型 revision、软件版本、context、prompt 和输出 token 数；
2. 先完成 warmup；
3. 每个候选至少重复三次强制固定 completion token 数；
4. 同时记录客户端 E2E 和 server-side decode；
5. 任何超时、答案变化或长停顿都应直接阻止候选晋级；
6. 一次只改变一个核心变量。

消费级 Ada 卡通常没有可供两卡使用的 NVLink。看到 custom all-reduce fallback warning 时，
不要把它误判成模型不兼容；先确认服务是否明确回退到 NCCL，并记录实际吞吐。
