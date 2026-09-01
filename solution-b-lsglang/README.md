# 方案 B：Lsglang v1.4.15 双 RTX 4090 服务包

[English summary](#english-summary) | 中文指南

本方案使用 `guqiong96/Lsglang` 的 `lsglang-v1.4.15` 与 `lk_moe`，在双 RTX 4090 / SM89
上直接运行官方 GLM-5.3-Flash FP8 权重。它提供两个互斥的 OpenAI-compatible profile：

- `agent`：启用 `glm45` reasoning parser 与 `glm47` tool-call parser；
- `chat`：保留 `glm45` reasoning parser，关闭 tool parser，面向中文对话与酒馆应用。

两个 profile 默认都关闭 thinking、使用 regular decode、单并发、TP2、32K context，且只
监听 `127.0.0.1`。它们共享两张 GPU，不能同时启动。

> [!WARNING]
> 已测主机曾在连续请求中从约 `12.7 tok/s` 确定性跌到约 `0.82 tok/s`。增加高风量
> 强制风冷后，warmup + 10 次连续 512-token 请求全部保持快速。风扇同时影响 DIMM、CPU、
> 内存控制器、VRM 与主板，因此这证明“热环境/气流会改变故障条件”，但没有证明某一根
> DIMM 是唯一根因。启动脚本要求操作者先确认自己的散热条件。

## 固定供应链

| 输入 | 固定值 |
| --- | --- |
| 上游 release | [`lsglang-v1.4.15`](https://github.com/guqiong96/Lsglang/releases/tag/lsglang-v1.4.15) |
| 上游 commit | [`3c1425f685c55cabef89b9fece791039c4a72043`](https://github.com/guqiong96/Lsglang/commit/3c1425f685c55cabef89b9fece791039c4a72043) |
| base image manifest | `sha256:57c9709c4744365ea3e9593194512cf6134f67e321441549a8c1f748eedbc0e6` |
| v1.4.15 wheel SHA256 | `ddc1a339fc8a9153fa96380dd2f0b036d32b1ea32fbe752bd7c27a4c6912aba2` |
| model revision | `04c4e9e95c5da8862dced7e5056455116f83a7e0` |
| external official template | `zai-org/GLM-5.2@b4734de4facf877f85769a911abafc5283eab3d9` |
| template SHA256 | `172dc74a35e1752df75ecfb2b2cf9326d2852bb1379868ebeec9571654489679` |

模板不随仓库再分发；下载脚本从固定 Hugging Face revision 获取并校验 SHA256。这个外部
模板在已测 runtime 中能让 `enable_thinking=false` 生效。Agent profile 必须使用
`glm47`：模板产生的 `<tool_call>name<arg_key>...` 紧凑格式可由它解析，而旧 `glm`
parser 要求函数名后的换行，不适合此模板。

## 前置条件

- Linux x86_64；Docker Engine、Compose v2 与 NVIDIA Container Toolkit；
- 两张可见 NVIDIA GPU；当前实测仅覆盖 `2 × RTX 4090`；
- 至少约 350 GiB 可用主机内存；模型权重约 306 GiB；
- 官方模型 snapshot，固定到上表 revision；
- DIMM、CPU、VRM 和机箱具备持续高内存负载所需的主动风冷；
- `SYS_NICE` capability。Compose 只增加这一项，不使用 `--privileged`。

先执行：

```bash
cd solution-b-lsglang
./scripts/preflight.sh
cp .env.example .env
```

编辑 `.env`：

- `GLM53B_MODEL_DIR`：模型根目录；
- `GLM53B_TEMPLATE_FILE`：即将下载的固定模板目标路径；
- `GLM53B_CACHE_ROOT`：TileLang、Torch、FlashInfer、SGLang 与 Hugging Face cache；
- `GLM53B_THERMAL_READINESS_CONFIRMED`：完成散热检查后才改为 `yes`；
- 两个 loopback 端口可按本机冲突情况修改。

下载模型可以复用仓库根目录已固定 revision 的脚本：

```bash
source ../.venv/bin/activate
MODEL_DIR=/path/to/GLM-5.3-Flash ../scripts/download_model.sh
```

如果你是从仓库根目录进入，则等价命令是：

```bash
source .venv/bin/activate
MODEL_DIR=/path/to/GLM-5.3-Flash ./scripts/download_model.sh
```

## 构建与验证

```bash
./scripts/download_chat_template.sh
./scripts/servicectl.sh build
./scripts/servicectl.sh verify
```

Dockerfile 固定 base manifest 与 wheel checksum，使用 `--no-deps --force-reinstall` 把 base
中的 Lsglang 更新为 `1.4.15`。`verify` 会检查：

- 模型 `model_type=glm5_next`、62 个 index shards、`328337455672` weight bytes；
- 外部模板 SHA256；
- cache 可写性；
- 容器内 `lsglang==1.4.15` 和 `lk_moe` 版本可读取；
- Compose 配置可以完整展开。

模型检查是快速结构门禁，不会重新读取约 306 GiB 权重计算全量 SHA256，也不能仅凭这些
结构字段反推出下载 revision；revision 固定依赖仓库根目录的 pinned download command 和
Hugging Face 下载记录。

## 启动 Agent API

```bash
./scripts/servicectl.sh agent start
./scripts/servicectl.sh agent status
```

`start` 会拒绝已有 GPU compute process、另一 profile 或端口冲突，等待 health ready，连续
检查三次 HTTP 200，并运行普通回答、非流式工具调用、SSE 工具调用和工具结果回传 smoke。
失败时容器会保留供取证，不会自动销毁。

默认 endpoint：`http://127.0.0.1:30000/v1`。OpenCode provider 样例见
[`examples/opencode.provider.example.json`](examples/opencode.provider.example.json)。建议客户端
预算为 28600 input + 4096 output，为模板和 serving 开销保留余量。

## 启动中文对话 / 酒馆 API

先停止 Agent profile，再启动 Chat profile：

```bash
./scripts/servicectl.sh agent stop
./scripts/servicectl.sh chat start
./scripts/servicectl.sh chat status
```

默认 endpoint：`http://127.0.0.1:30001/v1`。Chat profile 的 smoke 覆盖中文直接回答、
多轮事实连续性与 SSE。客户端参数建议：

| 项目 | 建议值 |
| --- | --- |
| API 类型 | OpenAI-compatible Chat Completions |
| Model | `GLM-5.3-Flash` |
| Context | 28600 |
| Max output | 4096 |
| Streaming | 开启 |
| Thinking | 请求侧可显式传 `chat_template_kwargs.enable_thinking=false` |

温度、top-p、角色卡、system prompt 和停止词属于客户端创作配置，本服务包不覆盖。

## 运维命令

```bash
./scripts/servicectl.sh agent health
./scripts/servicectl.sh agent smoke
./scripts/servicectl.sh agent logs 300
./scripts/servicectl.sh agent stop

./scripts/servicectl.sh chat health
./scripts/servicectl.sh chat smoke
./scripts/servicectl.sh chat logs 300
./scripts/servicectl.sh chat stop
```

容器使用 `restart: "no"`，主机重启后不会自动恢复。服务只绑定 loopback；远程客户端应使用
SSH tunnel 或带 TLS、鉴权和限流的反向代理，不要直接改成 `0.0.0.0` 暴露公网。

## 已测参数

```text
tp=2
context_length=32768
max_running_requests=1
chunked_prefill_size=4096
max_total_tokens=36000
mem_fraction_static=0.85
moe_runner_backend=flashinfer_cutlass
linear_attn_backend=triton
kv_cache_dtype=bfloat16
dsa_prefill_backend=tilelang
dsa_decode_backend=tilelang
cuda_graph_backend_prefill=disabled
LK_THREADS=48
OMP_NUM_THREADS=1
regular decode; no speculative algorithm
```

方案 B 没有把 EAGLE 设为服务默认值：原 regular/EAGLE 测量都出现双峰，whole-run median
及其相除得到的 speedup 没有统计意义。只有在同一稳定 regime、组内 CV 不高于 5% 时才应
宣布性能或加速比。

## 验证边界

- 强制风冷条件下，10 个 measured 512-token 请求：`12.5915–12.7160 tok/s`，median
  `12.6756 tok/s`，sample CV `0.300%`；
- 16 根 DIMM 在这一轮从 22–30°C 上升，最高观测 59°C，仍保持快速；EDAC、RAS、MCE、
  swap 和 kernel error delta 均无异常；
- `--max-running-requests=1` 本身不是修复：无强制风冷的相邻轮仍从第 4 个总请求开始
  低于 5 tok/s；
- 32K 是服务配置和短功能 smoke 通过，不代表 near-limit 32K 长 prompt 已验收；
- 未验证并发大于 1、多模态、长时间生产 soak、单卡或其他 RTX 40 系；
- 风冷轮不是随机化 A/B，也没有关闭风扇反测，因此根因只写“热环境/气流敏感”，不写
  “DIMM 过热已定案”。

完整公开边界见[验证矩阵](docs/VALIDATED_MATRIX.md)，降速与启动问题见
[故障排查](docs/TROUBLESHOOTING.md)。

## English summary

Solution B packages guqiong96/Lsglang v1.4.15 for the official GLM-5.3-Flash FP8 checkpoint on
two RTX 4090 GPUs. It provides mutually exclusive Agent/tool-calling and Chinese-chat profiles,
both bound to loopback, limited to one running request, and configured for a 32K context window.

On the tested dual-EPYC host, a forced-air run kept ten consecutive measured 512-token requests
between 12.5915 and 12.7160 tok/s (median 12.6756, sample CV 0.300%). Earlier runs without that
airflow entered a deterministic slow regime. Airflow affected several components, so this is not
proof that DIMM temperature alone was the root cause. Treat thermal readiness as an operational
requirement and read the validation limits before deployment.
