# Contributing

欢迎提交 RTX 40 系列的复现结果、修复和文档改进。请注明结果属于方案 A
（KTransformers + SGLang-KT）还是方案 B（Lsglang v1.4.15 + `lk_moe`）；不要跨 runtime
直接计算加速比。

## 结果提交要求

性能或兼容性 PR 至少应包含：

- GPU 型号、数量、显存与 compute capability；
- CPU、物理核心数、NUMA 节点、RAM 容量和内存通道信息；
- OS、driver、Python、KTransformers、SGLang-KT、KT Kernel、Torch 和 Triton 版本；
- 模型 revision；
- 完整启动参数；
- prompt/completion token 数与至少三次重复结果；
- 客户端 E2E 和 server-side decode；
- 超时、OOM、答案差异和停止恢复状态。

## Public-data rule

Do not commit credentials, tokens, private IP addresses, SSH configuration, internal hostnames,
absolute home paths, model weights, container dumps, or raw logs that reveal private topology.
Use `/path/to/...`, `127.0.0.1`, and environment variables in examples.

Before opening a PR:

```bash
./scripts/check.sh
```

For additional non-public patterns specific to your environment, create
`.check-patterns.local` in the repository root with one Python regular expression per line.
Blank lines and lines beginning with `#` are ignored. The file is excluded by `.gitignore`
and must not be committed.
