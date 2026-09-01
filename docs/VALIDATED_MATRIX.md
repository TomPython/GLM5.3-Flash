# 方案 A：验证矩阵与性能边界

本文只描述 KTransformers + SGLang-KT 路线。方案 B 的独立矩阵见
[Lsglang v1.4.15 验证矩阵](../solution-b-lsglang/docs/VALIDATED_MATRIX.md)。

## 已验证环境

| 项目 | 已验证值 |
| --- | --- |
| GPU | 2 × NVIDIA GeForce RTX 4090, SM89, 24 GiB each |
| CPU | 2 × AMD EPYC 7532, 64 physical cores total, AVX2 |
| NUMA | 2 nodes |
| RAM | 1 TiB DDR4 |
| OS | Ubuntu 22.04.5, Linux 5.15 |
| Python | 3.12（上游要求 3.11+） |
| Model | `zai-org/GLM-5.3-Flash` official FP8 |
| Model revision | `04c4e9e95c5da8862dced7e5056455116f83a7e0` |
| KTransformers | `0.7.0.post3` |
| SGLang-KT | `0.7.0.post3` |
| KT Kernel | `0.7.0.post2` |
| Torch / Triton | `2.9.1` / `3.5.1` |

模型快照包含 62 个权重 shard，权重文件总计 `328337455672` bytes。启动日志确认使用
`sm89_fp8` GPU profile 和 released AVX2 CPU extension；没有修改 capability guard 来伪造
兼容性。

## 通过范围

- TP2；
- 8192 context / 8192 max total tokens；
- 单并发 regular-text 请求；
- OpenAI-compatible `/v1/models` 与 `/v1/chat/completions`；
- CUDA Graph batch 1/2/4；
- 完整停止与重启；
- 中文问答和简单编程请求；
- 推荐 C60 配置已验证的最长单次输出为 192 completion tokens。

8K context 表示上下文容量配置，不等于已经验证任意长度的连续生成。推荐 C60 baseline
尚未完成 512-token 重复基准；相邻 C48 与 E8/C32/D1 候选在 320–448 token 区间出现过
重复长停顿。

## 观测结果

| 指标 | 观测值 |
| --- | ---: |
| 首次容器启动到服务 ready | 约 522 s |
| 重启到服务 ready | 约 404 s |
| 稳态 server decode | 5.31–5.44 tok/s |
| 192 completion tokens E2E | 43.94 s / 4.37 tok/s |
| 主机内存使用 | 约 322 GB |
| GPU0 / GPU1 显存使用 | 约 12.0 / 11.4 GiB |

这些是单台机器上的未调优工程观测，不是通用性能承诺，也不是 15 tok/s 的复现。

## 已淘汰候选

| 候选 | 结果 | 裁决 |
| --- | --- | --- |
| C48 / E0 / D0 | 正常阶段约 4.94–5.02 tok/s；三次 512-token 请求后两次 240 s 超时 | 淘汰；恢复 C60 |
| C32 / uniform E8 / deferred=1 | 唯一完整 512-token 请求 4.095 E2E tok/s，后续长尾超时 | 淘汰 |
| MTP / EAGLE | 固定版本在 GLM-5.3 参数校验阶段拒绝 | 不支持，不报告 MTP 性能 |

`Cxx` 表示每个 TP rank 的 `--kt-cpuinfer`；`Exx` 表示 resident GPU expert 数；
`D1` 表示每 token 最多一个 deferred expert。

`--kt-expert-placement-strategy` 的默认 `uniform` 是每层选择 expert ID 的前 N 个，不会
自动寻找热点。E8 只覆盖每层 288 个 experts 中的 8 个（2.78%）；top-8 路由在均匀假设下
每 token 期望只命中约 0.22 个 resident experts，却额外占用约 4 GiB/卡。热点布局必须用
真实路由统计驱动 `frequency` placement，并报告实测 hit coverage。

## 已知未解：长生成停顿

C48 与 E8/C32/D1 候选曾在 server log 的约 320/384/448 token 位置停止正常推进，吞吐
短时降到约 `0.25–0.48 tok/s`，并最终触发客户端超时。由于两组候选包含不同变量，当前
证据不能把问题归因到某一个参数；推荐 C60 只验证到 192 completion tokens，也不能据此
宣称 C60 不受影响。

这是公开的待复现问题。社区结果应明确报告“最长成功输出长度”，即使没有复现停顿也很有
价值。

## 尚未验证

- 4060/4070/4080 和单 4090；
- 8K 以上至官方 1M context；
- 图片、视频和混合多模态请求；
- reasoning parser 与 tool-call parser；
- 并发大于 1；
- 长时间 soak；
- resident expert 的 frequency placement；
- MTP/speculative decoding；
- 任何宣称达到 15 tok/s 的配置。

社区提交新结果时，请同时提供完整启动参数、软件版本、CPU/GPU/RAM/NUMA、实际
completion token 数、至少三次重复结果和异常日志，避免只提交一个最好数字。
