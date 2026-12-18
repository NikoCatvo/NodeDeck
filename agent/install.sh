#!/usr/bin/env bash
# NodeDeck Agent 安装脚本（Linux，systemd）
# 用法：sudo ./install.sh [agent.json 路径]
#   默认读取同目录 agent.json；安装到 /opt/nodedeck/ 与 /etc/nodedeck/agent.json
#   幂等：重复执行只更新文件并重启服务，不会删改其它任何东西。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CFG_SRC="${1:-$HERE/agent.json}"
BIN_DIR=/opt/nodedeck
ETC_DIR=/etc/nodedeck
UNIT=/etc/systemd/system/nodedeck-agent.service

if [ "$(id -u)" -ne 0 ]; then echo "请用 root 运行（sudo）" >&2; exit 1; fi
if [ ! -f "$CFG_SRC" ]; then echo "找不到配置文件：$CFG_SRC" >&2; exit 1; fi
if ! python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); assert len(c.get("token",""))>=16' "$CFG_SRC" 2>/dev/null; then
  echo "配置文件无效：需要是 JSON 且 token 至少 16 位" >&2; exit 1
fi

install -d -m 755 "$BIN_DIR" "$ETC_DIR"
install -m 755 "$HERE/nodedeck_agent.py" "$BIN_DIR/nodedeck_agent.py"
install -m 600 "$CFG_SRC" "$ETC_DIR/agent.json"

cat > "$UNIT" <<'EOF'
[Unit]
Description=NodeDeck Agent (server service manager API)
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/env python3 /opt/nodedeck/nodedeck_agent.py --config /etc/nodedeck/agent.json
Restart=always
RestartSec=3
MemoryMax=96M
CPUQuota=30%
NoNewPrivileges=no
Environment=PYTHONUNBUFFERED=1
StandardOutput=journal
StandardError=journal
SyslogIdentifier=nodedeck-agent

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable nodedeck-agent >/dev/null 2>&1 || true
systemctl restart nodedeck-agent
sleep 1
systemctl --no-pager --full status nodedeck-agent | head -n 12 || true

PORT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("port",9787))' "$ETC_DIR/agent.json")"
if command -v curl >/dev/null 2>&1; then
  echo "本机健康检查: $(curl -sS -m 3 "http://127.0.0.1:${PORT}/api/v1/health" || echo '失败')"
fi
