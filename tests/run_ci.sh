#!/usr/bin/env bash
# CI 功能测试入口：构建 + 起服务 + 三个测试（在 vless-ci 镜像内执行）
# 依赖（g++/cmake/liburing/libssl/python3）已由 tests/Dockerfile.ci 安装
# 用法: bash tests/run_ci.sh
set -e

echo "== build =="
# 强制静态链接 liburing（避免运行期符号名冲突），复用 build.sh 方法
rm -f /usr/lib/x86_64-linux-gnu/liburing.so* /lib/x86_64-linux-gnu/liburing.so*
cmake -B build -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CXX_COMPILER=g++-12 \
  -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc" >/dev/null
cmake --build build -j"$(nproc)"
ls -la build/src/vless_server build/src/vless_client build/tests/test_socket_echo

echo "== start target HTTP service =="
python3 tests/target_http.py 18080 &
TARGET_PID=$!
sleep 1

echo "== start vless server (plain 1080 + tls 8848) =="
UUID=$(cat /proc/sys/kernel/random/uuid)
echo "Test UUID: $UUID"
mkdir -p /tmp/vless
cat > /tmp/vless/config.json <<CFG
{
  "port": 1080,
  "host": "127.0.0.1",
  "log_level": "warn",
  "workers": 0,
  "tls": {"enabled": true, "port": 8848, "cert_dir": "/tmp/vless/certs", "cert_days": 30},
  "users": [{"uuid": "${UUID}", "name": "test"}]
}
CFG
VLESS_NO_AUTO_HOST=1 ./build/src/vless_server --config /tmp/vless/config.json --admin-port 19090 &
SERVER_PID=$!
sleep 2

echo "== test 1: socket echo =="
# socket echo test 内置 server 不应阻塞 CI；用 timeout 保护门禁
if ! timeout 30 ./build/tests/test_socket_echo; then
  echo "socket echo test failed or timed out" >&2
  exit 1
fi

echo "== test 2: vless http (plain, direct VLESS) =="
VLESS_TEST_UUID=$UUID python3 tests/vless_http_test.py \
  127.0.0.1:1080 127.0.0.1:18080 20 concurrent

echo "== test 3: vless tls =="
VLESS_TEST_UUID=$UUID python3 tests/vless_tls_test.py \
  127.0.0.1:8848 127.0.0.1:18080

echo "== test 4: loopback admin /v1/stats & /metrics =="
VLESS_TEST_UUID=$UUID python3 - <<'PY'
import json
import os
import re
import urllib.request

uuid = os.environ["VLESS_TEST_UUID"]

with urllib.request.urlopen("http://127.0.0.1:19090/v1/stats", timeout=3) as resp:
    assert resp.status == 200
    assert resp.headers.get("Content-Type", "").startswith("application/json")
    stats = json.loads(resp.read().decode())

gen = stats.get("generation", "")
assert gen and gen != "unknown", f"bad generation: {stats}"
rows = {u["uuid"]: u for u in stats.get("users", [])}
assert uuid in rows, f"uuid missing in stats: {rows}"
assert rows[uuid]["up"] > 0 and rows[uuid]["down"] > 0, f"expected positive traffic: {rows[uuid]}"
assert rows[uuid]["conns"] == 0, f"expected 0 open conns after tests: {rows[uuid]}"

with urllib.request.urlopen("http://127.0.0.1:19090/metrics", timeout=3) as resp:
    assert resp.status == 200
    ctype = resp.headers.get("Content-Type", "")
    assert "text/plain" in ctype and "version=0.0.4" in ctype, f"unexpected content-type: {ctype}"
    body = resp.read().decode()

assert "# TYPE vless_user_bytes_total counter" in body, body
assert "# TYPE vless_user_connections gauge" in body, body
assert "# TYPE vless_process_info gauge" in body, body
assert f'vless_user_bytes_total{{uuid="{uuid}",direction="receive"}} {rows[uuid]["up"]}\n' in body, body
assert f'vless_user_bytes_total{{uuid="{uuid}",direction="transmit"}} {rows[uuid]["down"]}\n' in body, body
assert f'vless_user_connections{{uuid="{uuid}"}} 0\n' in body, body
assert f'vless_process_info{{generation="{gen}"}} 1\n' in body, body
print(f"metrics check OK: gen={gen} up={rows[uuid]['up']} down={rows[uuid]['down']}")
PY

echo "== ALL TESTS PASSED =="
kill "$SERVER_PID" "$TARGET_PID"
