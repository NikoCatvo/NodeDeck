#!/usr/bin/env python3
"""NodeDeck Agent 自测：解析函数 + 假数据源 + 真实 HTTP 往返（不依赖 docker/pm2/systemd）。"""
import importlib.util
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("nodedeck_agent", os.path.join(HERE, "nodedeck_agent.py"))
agent = importlib.util.module_from_spec(spec)
sys.modules["nodedeck_agent"] = agent
spec.loader.exec_module(agent)

PASS = 0
FAIL = 0


def check(name, cond, extra=""):
    global PASS, FAIL
    if cond:
        PASS += 1
        print("  ok   %s" % name)
    else:
        FAIL += 1
        print("  FAIL %s %s" % (name, extra))


# ---------------------------------------------------------------- 解析函数
def test_parsers():
    print("[parsers]")
    check("size MiB", agent.parse_size_mb("48.3MiB") == 48.3)
    check("size GiB", agent.parse_size_mb("1.5GiB") == 1536.0)
    check("size kB", agent.parse_size_mb("512kB") == 0.5)
    check("size bad", agent.parse_size_mb("abc") is None)
    check("pct", agent.parse_pct("0.12%") == 0.12)
    check("pct bad", agent.parse_pct("-") is None)

    cfg = {"include": {"systemd": ["captcha-verify.service", "x-ui.service"]}}
    check("wanted include", agent._systemd_wanted(cfg, "x-ui.service"))
    check("wanted include reject", not agent._systemd_wanted(cfg, "ssh.service"))
    cfg2 = {}
    check("default exclude ssh", not agent._systemd_wanted(cfg2, "ssh.service"))
    check("default exclude systemd-journald", not agent._systemd_wanted(cfg2, "systemd-journald.service"))
    check("default exclude nodedeck", not agent._systemd_wanted(cfg2, "nodedeck-agent.service"))
    check("default exclude docker", not agent._systemd_wanted(cfg2, "docker.service"))
    check("default keep app", agent._systemd_wanted(cfg2, "sing-box.service"))
    check("default keep fail2ban", agent._systemd_wanted(cfg2, "fail2ban.service"))

    stats = {"cpu_stats": {"cpu_usage": {"total_usage": 200}, "system_cpu_usage": 1000, "online_cpus": 2},
             "precpu_stats": {"cpu_usage": {"total_usage": 100}, "system_cpu_usage": 500},
             "memory_stats": {"usage": 100 * 1048576, "limit": 512 * 1048576, "stats": {"inactive_file": 20 * 1048576}}}
    cpu, mem, lim = agent._docker_stats_metrics(stats)
    check("docker stats cpu", cpu == 40.0, str(cpu))
    check("docker stats mem", mem == 80.0 and lim == 512.0, "%s %s" % (mem, lim))
    check("docker stats empty", agent._docker_stats_metrics({}) == (None, None, None))
    ports = agent._docker_ports([
        {"IP": "0.0.0.0", "PrivatePort": 25774, "PublicPort": 8083, "Type": "tcp"},
        {"IP": "::", "PrivatePort": 25774, "PublicPort": 8083, "Type": "tcp"},
        {"PrivatePort": 6888, "Type": "udp"},
    ])
    check("docker ports", ports == ["0.0.0.0:8083->25774/tcp", "6888/udp"], str(ports))


# ---------------------------------------------------------------- 假数据源
FAKE_DOCKER = [
    {"id": "docker:web", "kind": "docker", "name": "web", "title": "Web", "desc": "", "status": "running",
     "detail": "Up 2 hours", "health": None, "cpu": 1.5, "mem_mb": 32.0, "mem_limit_mb": 256.0, "pid": 100,
     "uptime_seconds": 7200, "restarts": 0, "ports": ["127.0.0.1:3010->3000/tcp"], "image": "nginx", "protected": True},
    {"id": "docker:broken", "kind": "docker", "name": "broken", "title": "Broken", "desc": "", "status": "error",
     "detail": "Exited (1)", "health": None, "cpu": None, "mem_mb": None, "mem_limit_mb": None, "pid": None,
     "uptime_seconds": None, "restarts": 4, "ports": [], "image": "x", "protected": False},
]
FAKE_PM2 = [
    {"id": "pm2:bot", "kind": "pm2", "name": "bot", "title": "Bot", "desc": "", "status": "running",
     "detail": "online", "health": None, "cpu": 0.3, "mem_mb": 88.0, "mem_limit_mb": None, "pid": 200,
     "uptime_seconds": 3600, "restarts": 1, "ports": [], "image": "", "protected": False},
]
FAKE_SYSTEMD = [
    {"id": "systemd:demo.service", "kind": "systemd", "name": "demo.service", "title": "Demo", "desc": "", "status": "stopped",
     "detail": "inactive (dead)", "health": None, "cpu": None, "mem_mb": None, "mem_limit_mb": None, "pid": None,
     "uptime_seconds": None, "restarts": None, "ports": [], "image": "", "protected": False},
]
CALLS = []


def fake_docker(cfg):
    return [dict(s) for s in FAKE_DOCKER]


def fake_pm2(cfg):
    return [dict(s) for s in FAKE_PM2]


def fake_systemd(cfg):
    return [dict(s) for s in FAKE_SYSTEMD]


def fake_run(cmd, timeout=10, env=None):
    CALLS.append(list(cmd))
    if len(cmd) >= 2 and cmd[1] in ("start", "stop", "restart"):
        return 0, "done: " + " ".join(cmd[1:]), ""
    return 0, "", ""


def req(base, method, path, token=None, body=None, raw_token=None):
    url = base + path
    data = json.dumps(body).encode() if body is not None else None
    r = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        r.add_header("Content-Type", "application/json")
    if raw_token is not None:
        r.add_header("X-ND-Token", raw_token)
    elif token is not None:
        r.add_header("X-ND-Token", token)
    try:
        with urllib.request.urlopen(r, timeout=5) as resp:
            return resp.status, json.loads(resp.read().decode())
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read().decode())


def test_http():
    print("[http]")
    token = "t" * 40
    cfg = {"node_id": "demo", "name": "演示机", "region": "测试", "public_ip": "203.0.113.9",
           "token": token, "host": "127.0.0.1", "port": 0, "protected": ["docker:web"],
           "sites": [
               {"id": "web", "title": "演示站", "domain": "demo.example.com", "url": "https://demo.example.com/",
                "primary": "docker:web", "extra": ["docker:web", " pm2:bot ", ""]},
               {"id": "web", "title": "重复 id 应被跳过"},
               {"title": "缺 id 应被跳过"},
               "not-an-object",
               {"id": "readonly"},
           ]}
    agent.AppState.cfg = cfg
    agent.AppState.token = token
    agent.docker_services = fake_docker
    agent.pm2_services = fake_pm2
    agent.systemd_services = fake_systemd
    agent.run = fake_run
    agent._docker_bin = lambda: "/usr/bin/docker"
    agent._pm2_bin = lambda: "/usr/bin/pm2"
    agent._systemctl_bin = lambda: "/usr/bin/systemctl"
    agent.CACHE.clear()

    server = agent.Server(("127.0.0.1", 0), agent.Handler)
    port = server.server_address[1]
    t = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)
    t.start()
    base = "http://127.0.0.1:%d" % port
    try:
        st, js = req(base, "GET", "/api/v1/health")
        check("health 200 open", st == 200 and js["ok"] and js["data"]["service"] == "nodedeck-agent")

        st, js = req(base, "GET", "/api/v1/overview")
        check("overview 401 without token", st == 401 and js["error"]["code"] == "unauthorized")

        st, js = req(base, "GET", "/api/v1/overview", token=token)
        d = js.get("data", {})
        check("overview 200", st == 200 and js["ok"])
        check("overview counts", d.get("counts") == {"total": 4, "running": 2, "stopped": 1, "error": 1, "degraded": 0}, str(d.get("counts")))
        linux = os.path.exists("/proc/meminfo")
        check("overview fields", d.get("name") == "演示机" and d.get("ip") == "203.0.113.9" and d.get("cpu_cores", 0) >= 1
              and (d.get("mem_total_mb", 0) > 0 if linux else True) and d.get("disk_total_gb", 0) > 0, str({k: d.get(k) for k in ("name", "ip", "cpu_cores", "mem_total_mb", "disk_total_gb")}))

        st, js = req(base, "GET", "/api/v1/services", token=token)
        check("services 200", st == 200 and len(js["data"]["services"]) == 4 and js["data"]["errors"] == [])
        sites = js["data"].get("sites")
        check("services embeds sites", isinstance(sites, list) and len(sites) == 2, str(sites))
        check("site normalized", bool(sites) and sites[0] == {
            "id": "web", "title": "演示站", "domain": "demo.example.com", "url": "https://demo.example.com/",
            "icon": "globe", "note": "", "primary": "docker:web", "extra": ["docker:web", "pm2:bot"],
        }, str(sites[:1]))
        check("site defaults", len(sites) == 2 and sites[1] == {
            "id": "readonly", "title": "readonly", "domain": "", "url": "",
            "icon": "globe", "note": "", "primary": None, "extra": [],
        }, str(sites[1:2]))

        st, js = req(base, "GET", "/api/v1/sites", token=token)
        check("sites 200", st == 200 and js["data"]["node"]["id"] == "demo" and len(js["data"]["sites"]) == 2)
        st, js = req(base, "GET", "/api/v1/sites")
        check("sites 401 without token", st == 401)

        st, js = req(base, "GET", "/api/v1/services/pm2%3Abot", token=token)
        check("service detail", st == 200 and js["data"]["id"] == "pm2:bot")

        st, js = req(base, "GET", "/api/v1/services/nope%3Ax", token=token)
        check("service 404", st == 404 and js["error"]["code"] == "not_found")

        # 日志：systemd 走 fake journalctl 输出
        def fake_log_run(cmd, timeout=10, env=None):
            CALLS.append(list(cmd))
            return 0, "2026-12-18 line one\n2026-12-18 line two\n", ""
        agent.run = fake_log_run
        st, js = req(base, "GET", "/api/v1/services/systemd%3Ademo.service/logs?lines=50", token=token)
        check("logs 200", st == 200 and "line two" in js["data"]["text"] and js["data"]["lines"] == 2)

        # 操作
        agent.run = fake_run
        CALLS.clear()
        st, js = req(base, "POST", "/api/v1/services/pm2%3Abot/action", token=token, body={"action": "restart"})
        check("action restart 200", st == 200 and js["data"]["action"] == "restart" and js["data"]["service"]["id"] == "pm2:bot")
        check("action called pm2 restart bot", any(c[-2:] == ["restart", "bot"] for c in CALLS if len(c) >= 3), str(CALLS))

        st, js = req(base, "POST", "/api/v1/services/docker%3Aweb/action", token=token, body={"action": "stop"})
        check("protected 403", st == 403 and js["error"]["code"] == "protected")

        st, js = req(base, "POST", "/api/v1/services/pm2%3Abot/action", token=token, body={"action": "rm -rf"})
        check("bad action 400", st == 400 and js["error"]["code"] == "bad_action")

        st, js = req(base, "POST", "/api/v1/services/pm2%3Abot/action", token=token, body={"action": "stop"})
        check("action stop 200", st == 200)

        st, js = req(base, "POST", "/api/v1/services/pm2%3Abot/action", token=token, body={"action": "start"})
        check("action start 200", st == 200)

        # 失败的命令 -> 502
        def failing_run(cmd, timeout=10, env=None):
            return 1, "", "Unit not found"
        agent.run = failing_run
        st, js = req(base, "POST", "/api/v1/services/systemd%3Ademo.service/action", token=token, body={"action": "start"})
        check("failed action 502", st == 502 and js["error"]["code"] == "action_failed")

        # 锁定：连续 6 次错令牌
        for _ in range(6):
            st, _js = req(base, "GET", "/api/v1/overview", raw_token="wrong-token-xxxxxxxx")
        st, js = req(base, "GET", "/api/v1/overview", raw_token="wrong-token-xxxxxxxx")
        check("lockout 429", st == 429 and js["error"]["code"] == "locked", "st=%s" % st)
        agent.AppState.locked_until = 0.0
    finally:
        server.shutdown()
        server.server_close()

    # 假动作输出校验（通过 wrapper 检查 perform_action 错误路径）
    print("[misc]")
    check("_split_id ok", agent._split_id("docker:web") == ("docker", "web"))
    try:
        agent._split_id("docker:web;rm -rf /")
        ok = False
    except agent.ApiError:
        ok = True
    check("_split_id rejects junk", ok)


if __name__ == "__main__":
    test_parsers()
    test_http()
    print("\n%d passed, %d failed" % (PASS, FAIL))
    sys.exit(1 if FAIL else 0)
