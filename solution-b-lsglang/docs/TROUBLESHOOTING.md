# 方案 B 故障排查

## 构建阶段

### remote `ADD --checksum` 不可用

Dockerfile 需要支持 remote `ADD` checksum 的 BuildKit。先确认当前 Docker/BuildKit 版本；
不要删除 checksum 后继续构建，因为这样会失去 wheel 供应链固定。

### wheel 下载或 SHA256 失败

停止构建，核对上游 release 是否仍提供同一资产。不要把新下载文件的 hash 直接覆盖到
Dockerfile；版本或资产变化必须作为新的验证矩阵处理。

## 启动阶段

### `SYS_NICE` 或 NUMA 权限错误

方案 B 使用 `CAP_SYS_NICE`，没有使用上游示例中的全量 `--privileged`。如果本机安全策略
拒绝该 capability，先检查容器 runtime 与组织策略。不要为了省事改成 privileged。

### 长时间没有 ready

已测机器加载约 306 GiB 权重并建立 cache 需要数分钟，默认 readiness timeout 是 1200 秒。
同时检查：

```bash
./scripts/servicectl.sh agent logs 300
nvidia-smi
grep -E 'MemTotal|MemAvailable' /proc/meminfo
```

端口监听不等于模型 ready；以 `/health` HTTP 200 和启动脚本的三次 health gate 为准。

### OOM 或 swap 增长

启动前应有至少约 350 GiB 可用 RAM。不要用 swap 替代模型所需 DRAM。检查：

```bash
grep -E 'MemTotal|MemAvailable|SwapTotal|SwapFree' /proc/meminfo
journalctl -k -g 'oom|Out of memory'
```

## API 阶段

### Agent 没有产生结构化 tool call

确认启动的是 `agent` profile，并从日志检查 effective 参数包含：

```text
reasoning_parser=glm45
tool_call_parser=glm47
chat_template=/templates/chat_template.jinja
```

然后重新运行：

```bash
./scripts/servicectl.sh agent smoke
```

不要把 parser 改成 `glm`；固定模板使用函数名和 `<arg_key>` 紧邻的格式，已测 parser 是
`glm47`。

### thinking 仍出现在内容中

服务端默认传 `enable_thinking=false`，smoke 也在请求侧显式固定。如果客户端覆盖模板参数，
检查它发出的 JSON。不要只依据 UI 上的“思考开关”标签判断实际 wire payload。

## decode 从约 12 tok/s 跌到低于 5 tok/s

连续两个请求低于 5 tok/s 时，先停止发送新请求并保留容器取证：

```bash
nvidia-smi --query-gpu=index,name,utilization.gpu,power.draw,temperature.gpu,memory.used --format=csv
./scripts/servicectl.sh agent logs 500
vmstat 1
```

若系统提供 BMC/IPMI sensor 与 EDAC/RAS，只读采集 DIMM、CPU、VRM 温度和 corrected/
uncorrected memory error。确认机箱进排风、DIMM 风道和外部风扇仍在工作。现有证据支持
热环境/气流相关，但不支持把 GPU0/GPU1 利用率不对称或某根 DIMM 温度直接写成唯一根因。

不要在同一轮顺手修改 auto-NUMA、THP、governor、线程数、并发和 speculative 参数；多变量
变化会让证据无法归因。未经主机所有者明确授权，也不要修改 sysctl、BIOS 或 BMC 设置。

完成取证后停止服务：

```bash
./scripts/servicectl.sh agent stop
```

## 两个 profile 冲突

Agent 与 Chat 共用双卡，`servicectl.sh` 会拒绝并行启动。先停止当前 profile，并确认端口和
GPU compute process 已释放，再启动另一个。脚本不会自动停止其他模型服务。

## 网络与安全

服务默认只绑定 `127.0.0.1`，没有 API 鉴权。远程使用应走 SSH tunnel，或另行部署带 TLS、
鉴权、请求大小限制和限流的反向代理。不要把容器改为公网监听后直接使用。
