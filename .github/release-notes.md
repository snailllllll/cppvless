> 本文件随版本更新：发版前重写内容，作为该 Release 的说明正文（见 `.github/workflows/release.yml` 的 `body_path`）。
> 只写对外有意义的变化，**文档类提交不写入**。

## v0.0.8

### 功能

- **回环管理面新增 Prometheus `/metrics` 端点**（`--admin-port <port>`，默认关闭，仅监听 `127.0.0.1`）
  - `GET /metrics` 返回 Prometheus 0.0.4 文本格式（`Content-Type: text/plain; version=0.0.4; charset=utf-8`）：
    - `vless_user_bytes_total{uuid="...",direction="receive|transmit"}`（Counter：按用户记录启动以来的上行/下行累计字节）
    - `vless_user_connections{uuid="..."}`（Gauge：按用户记录当前活跃连接数）
    - `vless_process_info{generation="..."}`（Gauge：恒为 `1`，标识当前进程启动代际）
  - 保留 `GET /v1/stats`、`GET /v1/users/:uuid/link`、`POST /v1/users`、`DELETE /v1/users/:uuid`（均在 `127.0.0.1` 回环生效）。
- **测试覆盖**：CI 测试套件新增回环 `/v1/stats` 与 `/metrics` 端到端校验。

### 产物

| 文件 | 说明 |
|---|---|
| `cppvless-linux-<arch>.tar.gz` | `vless_server` + `vless_client` 打包（`install.sh` 使用，保持兼容） |
| `cppvless-server-linux-<arch>` | `vless_server` 裸二进制 |
| `cppvless-client-linux-<arch>` | `vless_client` 裸二进制 |
| `*.sha256` | 每个产物各自的 SHA256 校验 |

`<arch>` = `amd64` | `arm64`。产物为容器内静态编译，仅依赖 glibc + OpenSSL3。

### 升级

```bash
# 一键安装/升级（默认 VLESS_SOURCE=binary，从本 Release 取 amd64/arm64 产物）
curl -fsSL https://raw.githubusercontent.com/snailllllll/cppvless/main/install.sh | sudo bash
```

旧 `config.json` 无需修改；未配置 `admin_port` / `--admin-port` 时管理面保持关闭。
