# GLM-5.3-Flash CPU–GPU 4090x2 混合推理方案

[English summary](#english-summary) | 中文指南

在 NVIDIA RTX 40 系列（SM89）上运行官方 GLM-5.3-Flash FP8 权重的 CPU–GPU
混合推理指南。本仓库现在维护两条经过双 RTX 4090 实机验证的路线。

> [!IMPORTANT]
> 两种方案都不是“把 50 系专用 kernel 强行放宽到 40 系”的补丁。方案 A 使用
> KTransformers 已发布的 SM89 路径；方案 B 使用 Lsglang v1.4.15 上游声明的 SM80+
> 路径。两者都直接读取官方 FP8 权重，不修改 capability guard。

## 方案选择

| 方案 | Runtime | 已测 regular decode | 适合场景 | 入口 |
| --- | --- | ---: | --- | --- |
| **方案 A** | KTransformers + SGLang-KT | `5.31–5.44 tok/s` | 最小 Python/venv 复现、KTransformers 路线研究 | 本页下方与根目录 `scripts/` |
| **方案 B** | `guqiong96/Lsglang` `lsglang-v1.4.15` + `lk_moe` | 强制风冷下 median `12.6756 tok/s` | Docker 服务、OpenAI-compatible Agent API、中文对话/酒馆 API | [方案 B 指南](solution-b-lsglang/README.md) |

两组数字来自同一台双 RTX 4090 主机，但 runtime、context 和验证协议不同；表格用于路线
导航，不是严格的同口径性能排名。方案 B 还存在已公开记录的热环境/气流敏感性，部署前
必须阅读其验证边界。

## 方案 A 当前状态

- 已实机验证：`2 × RTX 4090`、TP2、8K context、单并发、regular text；
- 已验证版本：`ktransformers 0.7.0.post3`、`sglang-kt 0.7.0.post3`、
  `kt-kernel 0.7.0.post2`；
- 已验证模型 revision：`04c4e9e95c5da8862dced7e5056455116f83a7e0`；
- 未调优稳态 decode：约 `5.31–5.44 tok/s`；
- 推荐 C60 配置已验证的最长单次输出为 192 completion tokens；更长输出尚未验证；
- 当前固定版本不支持 GLM-5.3-Flash MTP/speculative decoding；
- 尚未验证：8K 以上 context、多模态、并发大于 1、长时间 soak、15 tok/s 性能。

官方教程声明支持 RTX 40/50 系（SM89/SM120），但本仓库目前只有双 RTX 4090 的真实
端到端验证。4060/4070/4080 和单卡配置应视为“上游支持、社区待验证”，不要把它们与
本仓库的已测矩阵混为一谈。

## 为什么需要大量内存

GLM-5.3-Flash 约 321B 参数，官方 FP8 权重约 306 GiB。KTransformers 把大部分 expert
权重放在主机内存并由 CPU 执行，GPU 负责注意力、GPU-resident 模块和 CUDA Graph。
官方建议至少预留 350 GB 可用系统内存；已测双 4090/8K 配置运行时使用约 322 GB 主机
内存，以及约 12.0/11.4 GiB 显存。

## 方案 A 快速开始

要求：Linux x86_64、NVIDIA 驱动、Python 3.11+、至少 350 GB 可用 RAM，以及足够存放
约 306 GiB 权重的磁盘空间。

```bash
git clone https://github.com/TomPython/GLM5.3-Flash.git
cd GLM5.3-Flash

./scripts/preflight.sh
./scripts/install.sh
source .venv/bin/activate

MODEL_DIR=/path/to/GLM-5.3-Flash ./scripts/download_model.sh
MODEL_PATH=/path/to/GLM-5.3-Flash ./scripts/launch_dual_4090.sh
```

下载脚本固定已测 model revision，并在完成后快速核对 `glm5_next` 配置、62 个 shard 和
`328337455672` weight bytes；它不会重新读取 306 GiB 权重计算全量 SHA256。

已测机器首启到 ready 约 `522 s`（8.7 分钟），重启约 `404 s`（6.7 分钟）。加载和 CUDA
Graph capture 的部分阶段可能长时间没有新输出，不要仅凭沉默就中止；应同时观察进程、
RAM/VRAM 和最终 ready 日志。另开终端执行：

```bash
./scripts/smoke_test.sh
```

服务默认仅监听 `127.0.0.1:30000`。不要在没有鉴权和反向代理的情况下把端口暴露到公网。

## 方案 B 快速开始

方案 B 固定上游 base image digest、`lsglang-v1.4.15` wheel SHA256、模型 revision 与外部
官方 chat template SHA256，并提供两个互斥 profile：

- `agent`：启用 `glm47` tool-call parser，面向 OpenCode 等 Agent 客户端；
- `chat`：关闭 tool parser，面向 ChatWise、中文对话与酒馆应用。

```bash
cd solution-b-lsglang
cp .env.example .env
# 编辑 GLM53B_MODEL_DIR、GLM53B_TEMPLATE_FILE、GLM53B_CACHE_ROOT，并完成热环境检查
./scripts/download_chat_template.sh
./scripts/servicectl.sh build
./scripts/servicectl.sh agent start
```

完整前置条件、固定参数、客户端样例、性能边界和故障取证见
[方案 B 指南](solution-b-lsglang/README.md)。

## 方案 A 已测启动参数

```text
tp_size=2
context_length=8192
max_total_tokens=8192
max_running_requests=1
kt_method=FP8
kt_cpuinfer=60                 # 每个 TP rank；TP2 实际约 120 workers
kt_threadpool_count=2          # 每个 rank 两个 NUMA worker pool
kt_num_gpu_experts=0
kt_gpu_prefill_token_threshold=2048
mem_fraction_static=0.60
chunked_prefill_size=2048
cuda_graph_bs=1,2,4
```

`kt-cpuinfer` 的实际总 worker 约为 `kt-cpuinfer × tp-size`。已测机器为 64 物理核 / 128
逻辑核，因此 C60 × TP2 = 120 workers；请按自己的核心数重新选择起点，不要在较小主机上
直接照抄 60。上游 AVX2 指南建议从物理核心规模附近起步，再做单变量测量。

先原样跑通，再做单变量调优。`kt-cpuinfer=48` 以及同时启用 C32、resident GPU experts、
deferred expert 的候选在已测机器上出现重复长停顿，不能作为推荐起点。

相邻的 C48 与 E8/C32/D1 候选在约 320–448 token 区间观测到重复长停顿；这尚未在推荐
C60 配置上完成 512-token 复验，因此不要把“8K context 已启动”误读为“任意输出长度已验证”。

## 文档

- [验证矩阵与性能边界](docs/VALIDATED_MATRIX.md)
- [混合推理结构与参数解释](docs/ARCHITECTURE.md)
- [故障排查](docs/TROUBLESHOOTING.md)
- [方案 B：Lsglang v1.4.15 服务包](solution-b-lsglang/README.md)
- [贡献指南](CONTRIBUTING.md)

提交或发 issue 前可以运行本地自检：

```bash
./scripts/check.sh
```

## 上游资料

- [KTransformers GLM-5.3-Flash 官方教程](https://github.com/kvcache-ai/ktransformers/blob/main/doc/en/kt-kernel/GLM-5.3-Flash-Tutorial.md)
- [KTransformers](https://github.com/kvcache-ai/ktransformers)
- [官方 GLM-5.3-Flash 模型](https://huggingface.co/zai-org/GLM-5.3-Flash)

## English summary

This repository documents two validated CPU–GPU heterogeneous inference paths for the official
GLM-5.3-Flash FP8 checkpoint on two RTX 4090 GPUs. Solution A uses the released KTransformers
SM89 backend. [Solution B](solution-b-lsglang/README.md) packages guqiong96/Lsglang v1.4.15 as
two mutually exclusive Docker services: an Agent/tool-calling API and a Chinese chat API.

Both solutions directly read the pinned official model revision. The model needs roughly 350 GB
of available system RAM. Solution A is validated at TP2/8K. Solution B is configured at TP2/32K,
one running request and regular decoding; forced airflow was required for its stable 512-token
soak on the tested host. Other RTX 40-series cards have not been validated by this project.

## License

[MIT](LICENSE)
