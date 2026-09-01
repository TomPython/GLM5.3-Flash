# 方案 B 验证矩阵与性能边界

## 已验证环境

| 项目 | 已验证值 |
| --- | --- |
| GPU | 2 × NVIDIA GeForce RTX 4090, SM89, 24 GiB each |
| CPU | 2 × AMD EPYC 7532, 64 physical cores total, AVX2 |
| NUMA | 2 nodes |
| RAM | 1 TiB, 16 × 64 GB DDR4 registered DIMMs |
| OS / kernel | Ubuntu 22.04.5 / Linux 5.15 |
| Model | `zai-org/GLM-5.3-Flash` official FP8 |
| Model revision | `04c4e9e95c5da8862dced7e5056455116f83a7e0` |
| Lsglang | `1.4.15`, upstream commit `3c1425f685c55cabef89b9fece791039c4a72043` |
| External template | `zai-org/GLM-5.2@b4734de4facf877f85769a911abafc5283eab3d9` |

模型 index 引用 62 个权重 shard，权重文件总计 `328337455672` bytes。公开包不包含模型
权重或 chat template；两者由使用者从固定上游 revision 获取。

## 服务功能门禁

| Profile | 通过项 | Tool parser |
| --- | --- | --- |
| Agent API | 普通回答、非流式工具调用、SSE 工具调用、工具结果回传 | `glm47` |
| Chat API | 中文直接回答、多轮事实连续性、SSE | 关闭 |

两套服务均通过完整冷启动、health HTTP 200 ×3、`/v1/models`、停止、端口释放与 GPU
释放。验证时使用 32768 context / 36000 token pool，但功能 smoke 都是短请求，因此不能把
这一项外推为 near-limit 32K 长 prompt 质量或稳定性验证。

## regular decode 性能

测试协议为固定 prompt、thinking off、512 completion tokens、实际客户端并发 1。

| 条件 | 结果 | 判读 |
| --- | --- | --- |
| 每次请求使用全新 server | 5 measured 全在 `12.6850–12.8734 tok/s`；median `12.6917`，CV `0.627%` | 证明快速态可重复；代价是每次重新加载 |
| 单 server，`max-running-requests=1`，原热条件 | 依次 `12.6934, 12.6979, 12.7596, 0.9251, 0.8222, 1.3334` | 参数把首次塌陷推迟，但没有修复 |
| 单 server，强制风冷 | warmup + 10 measured 全部 ≥12.59；measured median `12.6756`，range `12.5915–12.7160`，CV `0.300%` | 当前推荐运行条件 |

强制风冷轮中 16 根 DIMM 的最高观测温度从开工前 22–30°C 上升到 59°C，decode 仍保持
快速；EDAC corrected/uncorrected error、RAS/MCE、swap 和 kernel error delta 均为零或无
新增。这个结果排除了“44°C 左右的简单绝对 DIMM 阈值”，但没有隔离风扇究竟改善了
DIMM、CPU、内存控制器、VRM 还是其他局部气流。

用户决定不做关闭风扇的反向复测。因此，公开结论必须保持为：

> 强制风冷与稳定快速态同时出现，热环境/气流是当前最强方向；具体热敏组件和因果机制
> 尚未定案。

## EAGLE 边界

早期 regular 和 EAGLE 各自都形成快速/慢速双峰。双峰上的单一 whole-run median 只反映
塌陷发生在第几个样本，不能描述稳态；两个双峰 median 相除也不能作为 EAGLE speedup。
EAGLE 只有一个快速样本，尽管方向上高于 regular 快速样本，仍不足以宣布加速比。

本服务包因此固定 regular decode，不启用 speculative algorithm。社区若重测 EAGLE，必须
先取得稳定 regime，至少报告样本列表、min–max、组内 CV、TTFT、ITL、acceptance 和所有
慢 gap。组内 CV 高于 5% 时不得宣布加速比。

## 已知慢态特征

- 在无额外风冷的单 server 测试中，一至三个快速请求后进入低于 1 tok/s 附近的慢态；
- 慢态可稳定锁在约 `0.82–0.87 tok/s`，不是普通随机波动；
- 曾观察到两卡利用率不对称，但这只是症状，现有证据不能把 GPU 负载不平衡写成根因；
- `max-running-requests=2 → 1` 只改变触发时间；
- 无 OOM、Xid、EDAC error、swap 或明显 GPU 温度异常。

## 尚未验证

- 单卡、RTX 4060/4070/4080、其他 CPU/NUMA/内存布局；
- 并发大于 1；
- 32K near-limit prompt 与官方更长 context；
- 图片、视频与混合多模态；
- 长时间生产 soak；
- EAGLE/DSPARK 的稳定加速比；
- 不使用 `SYS_NICE` 的 matched 对照；
- 关闭强制风冷的随机化反向 A/B；
- 热敏组件的唯一根因。
