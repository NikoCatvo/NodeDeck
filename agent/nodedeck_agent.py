#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
NodeDeck Agent —— 单文件、零依赖（仅 Python 3 标准库）的服务器服务管理代理。

对外提供 JSON API（默认只监听 127.0.0.1:9787，由本机 nginx 反代 + TLS 暴露）：
  GET  /api/v1/health                         健康检查（无需令牌）
  GET  /api/v1/overview                       主机指标 + 服务计数
  GET  /api/v1/services                       全部服务（docker / pm2 / systemd）+ 本站点清单 sites
  GET  /api/v1/sites                          本站点清单（agent.json 的 sites 配置，App 动态渲染）
  GET  /api/v1/services/<id>                  单个服务详情
  GET  /api/v1/services/<id>/logs?lines=120   日志尾部
  POST /api/v1/services/<id>/action           启停：{"action": "start|stop|restart"}

鉴权：请求头 X-ND-Token。除 health 外全部校验。
安全：令牌常量时间比较；连续失败锁定；服务 id 必须在实时枚举结果里；protected 名单拒绝启停；
      所有子进程用列表参数调用，不经过 shell。
"""
from __future__ import annotations

import argparse
import calendar
import hmac
import http.client
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, List, Optional, Tuple

VERSION = "1.1.0"
ALLOWED_ACTIONS = ("start", "stop", "restart")
MAX_BODY = 8192
MAX_SITES = 64
SITE_ICON_DEFAULT = "globe"
BASE_PATH = "/api/v1"
PROTECTED_BY_DEFAULT = "该服务受保护（停止或重启会切断管理通道 / 影响入口），已拒绝远程操作"

# systemd 自动发现时默认忽略的系统级单元
DEFAULT_SYSTEMD_EXCLUDE = (
    "systemd-", "user@", "user-runtime-dir@", "getty@", "serial-getty@", "container-getty@",
    "ssh@", "ssh", "sshd", "dbus", "dbus-", "polkit", "tuned", "watchdog", "qemu-guest-agent",
    "containerd", "docker", "nodedeck", "cron", "rsyslog", "networkd", "resolved",
    "timesyncd", "logind", "journald", "udevd", "modprobe", "kmod", "apparmor",
    "unattended-upgrades", "apt-daily", "dpkg-db", "e2scrub", "lvm2", "multipathd",
    "open-vm-tools", "cloud-init", "cloud-config", "cloud-final", "rpcbind", "rpc-statd",
    "nfs-", "blk-availability", "ifupdown", "networking", "procps", "binfmt-support",
    "irqbalance", "smartmontools", "smartd", "sysstat", "accountsservice", "avahi",
    "bluetooth", "cups", "ModemManager", "wpa_supplicant", "pm2-root", "pm2-debian",
    "ufw", "nftables", "apport", "whoopsie", "kerneloops",
)


# --------------------------------------------------------------------------- #
# 基础工具
# --------------------------------------------------------------------------- #
def run(cmd: List[str], timeout: float = 10, env: Optional[Dict[str, str]] = None) -> Tuple[int, str, str]:
    """执行命令，返回 (returncode, stdout, stderr)。异常统一折叠成 rc=124/127。"""
    try:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout,
            env=env,
            check=False,
        )
        return (
            proc.returncode,
            proc.stdout.decode("utf-8", "replace"),
            proc.stderr.decode("utf-8", "replace"),
        )
    except subprocess.TimeoutExpired:
        return 124, "", "timeout after %ss: %s" % (timeout, " ".join(cmd[:3]))
    except FileNotFoundError:
        return 127, "", "not found: %s" % cmd[0]
    except Exception as exc:  # noqa: BLE001
        return 1, "", str(exc)


def which(name: str, fallbacks: Tuple[str, ...] = ()) -> Optional[str]:
    found = shutil.which(name)
    if found:
        return found
    for cand in fallbacks:
        if os.path.exists(cand):
            return cand
    return None


class TTLCache:
    """带 TTL + 单飞的极简缓存，线程安全。同一 key 并发请求只计算一次。"""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._data: Dict[str, Tuple[int, float, Any]] = {}
        self._inflight: Dict[str, threading.Event] = {}
        self._gen = 0

    def get(self, key: str, ttl: float, producer) -> Any:
        while True:
            ev: Optional[threading.Event] = None
            leader = False
            with self._lock:
                hit = self._data.get(key)
                if hit is not None and hit[0] == self._gen and time.monotonic() - hit[1] < ttl:
                    return hit[2]
                ev = self._inflight.get(key)
                if ev is None:
                    ev = threading.Event()
                    self._inflight[key] = ev
                    leader = True
                    my_gen = self._gen
            if not leader:
                ev.wait(timeout=25.0)
                continue
            try:
                value = producer()
            except Exception:
                with self._lock:
                    self._inflight.pop(key, None)
                ev.set()
                raise
            with self._lock:
                self._data[key] = (my_gen, time.monotonic(), value)
                self._inflight.pop(key, None)
            ev.set()
            return value

    def clear(self, key_prefix: Optional[str] = None) -> None:
        with self._lock:
            if key_prefix is None:
                self._gen += 1
                self._data.clear()
            else:
                for k in [k for k in self._data if k.startswith(key_prefix)]:
                    self._data.pop(k, None)


CACHE = TTLCache()


def parse_size_mb(text: str) -> Optional[float]:
    """'48.3MiB' / '1.2GiB' / '512kB' / '0B' -> MB"""
    m = re.match(r"^\s*([0-9.]+)\s*([A-Za-z]+)\s*$", text or "")
    if not m:
        return None
    value = float(m.group(1))
    unit = m.group(2).lower()
    factor = {
        "b": 1.0 / (1024 * 1024),
        "kb": 1.0 / 1024,
        "kib": 1.0 / 1024,
        "mb": 1.0,
        "mib": 1.0,
        "gb": 1024.0,
        "gib": 1024.0,
        "tb": 1024.0 * 1024.0,
        "tib": 1024.0 * 1024.0,
    }.get(unit)
    if factor is None:
        return None
    return round(value * factor, 2)


def parse_pct(text: str) -> Optional[float]:
    m = re.match(r"^\s*([0-9.]+)\s*%", text or "")
    return round(float(m.group(1)), 2) if m else None


def read_first_line(path: str, default: str = "") -> str:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            return fh.readline().strip()
    except OSError:
        return default


def iso_now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%S%z", time.localtime())


def meta_of(cfg: Dict[str, Any], sid: str, fallback_title: str) -> Dict[str, str]:
    meta = (cfg.get("meta") or {}).get(sid) or {}
    return {
        "title": str(meta.get("title") or fallback_title),
        "desc": str(meta.get("desc") or ""),
    }


# --------------------------------------------------------------------------- #
# Docker
# --------------------------------------------------------------------------- #
def _docker_bin() -> Optional[str]:
    return which("docker", ("/usr/bin/docker", "/usr/local/bin/docker"))


class _UnixHTTPConnection(http.client.HTTPConnection):
    """通过 Unix Socket 直接访问 Docker Engine API，避免每次 fork CLI 的启动开销。"""

    def __init__(self, socket_path: str, timeout: float = 6.0) -> None:
        super().__init__("localhost", timeout=timeout)
        self._socket_path = socket_path

    def connect(self) -> None:  # type: ignore[override]
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(self.timeout)
        sock.connect(self._socket_path)
        self.sock = sock


def _docker_sock() -> Optional[str]:
    host = os.environ.get("DOCKER_HOST", "")
    if host.startswith("unix://"):
        path = host[len("unix://"):]
        return path if os.path.exists(path) else None
    for cand in ("/var/run/docker.sock", "/run/docker.sock"):
        if os.path.exists(cand):
            return cand
    return None


def _docker_api(sock: str, path: str, timeout: float = 8.0) -> Any:
    conn = _UnixHTTPConnection(sock, timeout=timeout)
    try:
        conn.request("GET", path)
        resp = conn.getresponse()
        body = resp.read()
        if resp.status >= 400:
            raise RuntimeError("docker api %s -> HTTP %s" % (path.split("?")[0], resp.status))
        return json.loads(body.decode("utf-8", "replace"))
    finally:
        conn.close()


def _docker_ports(ports: List[Dict[str, Any]]) -> List[str]:
    out: List[str] = []
    seen = set()
    for p in ports or []:
        priv = p.get("PrivatePort")
        pub = p.get("PublicPort")
        proto = p.get("Type") or "tcp"
        ip = str(p.get("IP") or "")
        if pub:
            if ip in ("::", "") and any(x.startswith("0.0.0.0:") and x.endswith("->%s/%s" % (priv, proto)) for x in seen):
                continue
            text = "%s:%s->%s/%s" % (ip or "0.0.0.0", pub, priv, proto)
        else:
            text = "%s/%s" % (priv, proto)
        if text not in seen:
            seen.add(text)
            out.append(text)
    # 去掉纯 IPv6 重复项（与 IPv4 同端口映射）
    compact = [t for t in out if not t.startswith("[::]:")]
    return compact or out


def _docker_one(sock: str, item: Dict[str, Any]) -> Tuple[Dict[str, Any], Dict[str, Any], Dict[str, Any]]:
    """返回 (inspect, stats, 无异常标记)。单个容器失败不影响整体。"""
    cid = str(item.get("Id") or "")
    info: Dict[str, Any] = {}
    stats: Dict[str, Any] = {}
    try:
        info = _docker_api(sock, "/containers/%s/json" % cid, 6)
    except Exception:  # noqa: BLE001
        info = {}
    if str(item.get("State") or "").lower() == "running":
        try:
            stats = _docker_api(sock, "/containers/%s/stats?stream=0&one-shot=1" % cid, 6)
        except Exception:  # noqa: BLE001
            stats = {}
    return info, stats, {}


def _docker_stats_metrics(stats: Dict[str, Any]) -> Tuple[Optional[float], Optional[float], Optional[float]]:
    if not stats:
        return None, None, None
    cpu: Optional[float] = None
    try:
        cs = stats.get("cpu_stats") or {}
        pcs = stats.get("precpu_stats") or {}
        cur = int((cs.get("cpu_usage") or {}).get("total_usage") or 0)
        pre = int((pcs.get("cpu_usage") or {}).get("total_usage") or 0)
        sys_cur = int(cs.get("system_cpu_usage") or 0)
        sys_pre = int(pcs.get("system_cpu_usage") or 0)
        online = cs.get("online_cpus") or len((cs.get("cpu_usage") or {}).get("percpu_usage") or []) or 1
        if sys_cur > sys_pre and cur >= pre:
            cpu = round((cur - pre) / float(sys_cur - sys_pre) * float(online) * 100.0, 2)
    except Exception:  # noqa: BLE001
        cpu = None
    mem_mb: Optional[float] = None
    limit_mb: Optional[float] = None
    try:
        ms = stats.get("memory_stats") or {}
        usage = float(ms.get("usage") or 0)
        sub = (ms.get("stats") or {})
        cache = 0.0
        for key in ("inactive_file", "total_inactive_file", "cache"):
            val = sub.get(key)
            if isinstance(val, (int, float)) and val > 0:
                cache = float(val)
                break
        used = max(0.0, usage - cache) if usage > 0 else 0.0
        mem_mb = round(used / 1048576.0, 2)
        lim = float(ms.get("limit") or 0)
        if 0 < lim < 1e15:
            limit_mb = round(lim / 1048576.0, 1)
    except Exception:  # noqa: BLE001
        pass
    return cpu, mem_mb, limit_mb


def _docker_services_api(cfg: Dict[str, Any], sock: str) -> List[Dict[str, Any]]:
    items = _docker_api(sock, "/containers/json?all=1", 9)
    if not isinstance(items, list):
        return []
    if not items:
        return []
    from concurrent.futures import ThreadPoolExecutor

    with ThreadPoolExecutor(max_workers=min(8, len(items))) as pool:
        extras = list(pool.map(lambda it: _docker_one(sock, it), items))

    now = time.time()
    excluded = set((cfg.get("exclude") or {}).get("docker") or [])
    result: List[Dict[str, Any]] = []
    for item, (info, stats, _x) in zip(items, extras):
        names = item.get("Names") or []
        name = str(names[0]).lstrip("/") if names else ""
        if not name or name in excluded:
            continue
        sid = "docker:" + name
        state_obj = info.get("State") if isinstance(info.get("State"), dict) else {}
        raw_state = str(state_obj.get("Status") or item.get("State") or "").lower()
        health_obj = state_obj.get("Health") if isinstance(state_obj.get("Health"), dict) else {}
        health = str(health_obj.get("Status") or "") or None
        exit_code = state_obj.get("ExitCode")
        oom = bool(state_obj.get("OOMKilled"))
        if raw_state == "running":
            if health == "unhealthy":
                status = "error"
            elif health == "starting":
                status = "degraded"
            else:
                status = "running"
        elif raw_state in ("exited", "created"):
            status = "error" if ((exit_code not in (None, 0)) or oom) else "stopped"
        elif raw_state == "restarting":
            status = "error"
        elif raw_state in ("paused", "removing"):
            status = "degraded"
        elif raw_state == "dead":
            status = "error"
        else:
            status = "stopped"

        cpu, mem_mb, limit_mb = _docker_stats_metrics(stats)
        started_raw = str(state_obj.get("StartedAt") or "")
        uptime_s = None
        if raw_state == "running" and started_raw:
            try:
                epoch = float(calendar.timegm(time.strptime(started_raw[:19], "%Y-%m-%dT%H:%M:%S")))
                if epoch > 0:
                    uptime_s = max(0, int(now - epoch))
            except Exception:  # noqa: BLE001
                pass
        pid = state_obj.get("Pid")
        restarts = info.get("RestartCount")
        meta = meta_of(cfg, sid, name)
        result.append({
            "id": sid,
            "kind": "docker",
            "name": name,
            "title": meta["title"],
            "desc": meta["desc"],
            "status": status,
            "detail": str(item.get("Status") or raw_state),
            "health": health,
            "cpu": cpu,
            "mem_mb": mem_mb,
            "mem_limit_mb": limit_mb,
            "pid": int(pid) if isinstance(pid, int) and pid > 0 else None,
            "uptime_seconds": uptime_s,
            "restarts": int(restarts) if isinstance(restarts, int) else None,
            "ports": _docker_ports(item.get("Ports") or []),
            "image": str(item.get("Image") or ""),
            "protected": sid in (cfg.get("protected") or []),
        })
    return result


def _docker_services_cli(cfg: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Docker Socket 不可用时的兜底：走 docker CLI。"""
    docker = _docker_bin()
    if not docker:
        return []
    rc, out, err = run([docker, "ps", "-a", "--no-trunc", "--format", "{{json .}}"], 8)
    if rc != 0:
        raise RuntimeError("docker ps 失败: %s" % (err.strip()[:200] or "rc=%s" % rc))
    items: List[Dict[str, str]] = []
    for line in out.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            items.append(json.loads(line))
        except ValueError:
            continue
    if not items:
        return []

    inspect: Dict[str, Dict[str, Any]] = {}
    ids = [d.get("ID", "") for d in items if d.get("ID")]
    rc_i, out_i, _ = run(
        [docker, "inspect", "--format",
         "{{.Name}}|{{.State.Pid}}|{{.RestartCount}}|{{if .State.Health}}{{.State.Health.Status}}{{end}}|{{.State.StartedAt}}|{{.State.ExitCode}}|{{.State.OOMKilled}}"]
        + ids,
        8,
    )
    if rc_i == 0:
        for line in out_i.splitlines():
            parts = line.split("|")
            if len(parts) < 7:
                continue
            name = parts[0].lstrip("/")
            try:
                started_epoch = 0.0
                raw = parts[4].strip()
                if raw and not raw.startswith("0001-"):
                    started_epoch = float(calendar.timegm(time.strptime(raw[:19], "%Y-%m-%dT%H:%M:%S")))
            except Exception:  # noqa: BLE001
                started_epoch = 0.0
            inspect[name] = {
                "pid": int(parts[1]) if parts[1].isdigit() and int(parts[1]) > 0 else None,
                "restarts": int(parts[2]) if parts[2].isdigit() else None,
                "health": parts[3].strip() or None,
                "started": started_epoch,
                "exit_code": int(parts[5]) if parts[5].lstrip("-").isdigit() else None,
                "oom": parts[6].strip().lower() == "true",
            }

    stats: Dict[str, Tuple[Optional[float], Optional[float], Optional[float]]] = {}
    running_names = [d.get("Names", "") for d in items if (d.get("State") or "") == "running"]
    if running_names:
        rc_s, out_s, _ = run(
            [docker, "stats", "--no-stream", "--no-trunc", "--format", "{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}|{{.MemPerc}}"],
            7,
        )
        if rc_s == 0:
            for line in out_s.splitlines():
                parts = line.split("|")
                if len(parts) < 4:
                    continue
                name = parts[0].strip()
                mem_parts = parts[2].split("/")
                mem_mb = parse_size_mb(mem_parts[0]) if mem_parts else None
                limit_mb = parse_size_mb(mem_parts[1]) if len(mem_parts) > 1 else None
                stats[name] = (parse_pct(parts[1]), mem_mb, limit_mb)

    now = time.time()
    excluded = set((cfg.get("exclude") or {}).get("docker") or [])
    result: List[Dict[str, Any]] = []
    for d in items:
        name = d.get("Names", "")
        if not name or name in excluded:
            continue
        sid = "docker:" + name
        state = (d.get("State") or "").lower()
        info = inspect.get(name, {})
        health = info.get("health")
        exit_code = info.get("exit_code")
        if state == "running":
            if health == "unhealthy":
                status = "error"
            elif health == "starting":
                status = "degraded"
            else:
                status = "running"
        elif state in ("exited", "created"):
            if exit_code not in (None, 0) or info.get("oom"):
                status = "error"
            else:
                status = "stopped"
        elif state == "restarting":
            status = "error"
        elif state in ("paused", "removing"):
            status = "degraded"
        elif state == "dead":
            status = "error"
        else:
            status = "stopped"

        cpu, mem_mb, limit_mb = stats.get(name, (None, None, None))
        uptime_s = None
        if state == "running" and info.get("started"):
            uptime_s = max(0, int(now - info["started"]))
        meta = meta_of(cfg, sid, name)
        ports = [p.strip() for p in (d.get("Ports") or "").split(",") if p.strip()]
        result.append({
            "id": sid,
            "kind": "docker",
            "name": name,
            "title": meta["title"],
            "desc": meta["desc"],
            "status": status,
            "detail": d.get("Status") or state,
            "health": health,
            "cpu": cpu,
            "mem_mb": mem_mb,
            "mem_limit_mb": limit_mb,
            "pid": info.get("pid"),
            "uptime_seconds": uptime_s,
            "restarts": info.get("restarts"),
            "ports": ports,
            "image": d.get("Image") or "",
            "protected": sid in (cfg.get("protected") or []),
        })
    return result


def docker_services(cfg: Dict[str, Any]) -> List[Dict[str, Any]]:
    sock = _docker_sock()
    if sock:
        try:
            return _docker_services_api(cfg, sock)
        except Exception:  # noqa: BLE001
            # Socket 路径异常时退回 CLI；两者都失败则把错误抛给上层
            pass
    return _docker_services_cli(cfg)


# --------------------------------------------------------------------------- #
# PM2
# --------------------------------------------------------------------------- #
def _pm2_bin() -> Optional[str]:
    return which("pm2", ("/usr/local/bin/pm2", "/usr/bin/pm2", "/usr/local/node/bin/pm2", "/opt/node/bin/pm2"))


def _pm2_env() -> Dict[str, str]:
    env = dict(os.environ)
    env.setdefault("PM2_HOME", "/root/.pm2")
    base = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/node/bin"
    env["PATH"] = base + ":" + env.get("PATH", "")
    return env


def _pm2_list(cfg: Dict[str, Any]) -> List[Dict[str, Any]]:
    pm2 = _pm2_bin()
    if not pm2:
        return []
    rc, out, err = run([pm2, "jlist"], 10, env=_pm2_env())
    if rc != 0:
        raise RuntimeError("pm2 jlist 失败: %s" % (err.strip()[:200] or "rc=%s" % rc))
    start = out.find("[")
    if start < 0:
        return []
    try:
        data = json.loads(out[start:])
    except ValueError:
        return []
    return data if isinstance(data, list) else []


def pm2_services(cfg: Dict[str, Any]) -> List[Dict[str, Any]]:
    data = _pm2_list(cfg)
    excluded = set((cfg.get("exclude") or {}).get("pm2") or [])
    now = time.time()
    result: List[Dict[str, Any]] = []
    for proc in data:
        name = str(proc.get("name") or "")
        if not name or name in excluded:
            continue
        env = proc.get("pm2_env") or {}
        monit = proc.get("monit") or {}
        sid = "pm2:" + name
        raw_status = str(env.get("status") or "").lower()
        if raw_status == "online":
            status = "running"
        elif raw_status in ("errored",):
            status = "error"
        elif raw_status in ("launching", "stopping"):
            status = "degraded"
        elif raw_status in ("stopped", "stop"):
            status = "stopped"
        else:
            status = "stopped" if raw_status else "unknown"

        cpu = monit.get("cpu")
        mem_bytes = monit.get("memory")
        mem_mb = round(mem_bytes / 1048576.0, 2) if isinstance(mem_bytes, (int, float)) and mem_bytes > 0 else None
        uptime_ms = env.get("pm_uptime")
        uptime_s = None
        if status == "running" and isinstance(uptime_ms, (int, float)) and uptime_ms > 1e12:
            uptime_s = max(0, int(now - uptime_ms / 1000.0))
        restarts = env.get("restart_time")
        pid = proc.get("pid")
        meta = meta_of(cfg, sid, name)
        result.append({
            "id": sid,
            "kind": "pm2",
            "name": name,
            "title": meta["title"],
            "desc": meta["desc"],
            "status": status,
            "detail": raw_status or "unknown",
            "health": None,
            "cpu": float(cpu) if isinstance(cpu, (int, float)) else None,
            "mem_mb": mem_mb,
            "mem_limit_mb": None,
            "pid": int(pid) if isinstance(pid, int) and pid > 0 else None,
            "uptime_seconds": uptime_s,
            "restarts": int(restarts) if isinstance(restarts, int) else None,
            "ports": [],
            "image": str(env.get("pm_exec_path") or ""),
            "protected": sid in (cfg.get("protected") or []),
        })
    return result


# --------------------------------------------------------------------------- #
# systemd
# --------------------------------------------------------------------------- #
_SYS_CPU_LOCK = threading.Lock()
_SYS_CPU_PREV: Dict[str, Tuple[int, float]] = {}


def _systemctl_bin() -> Optional[str]:
    return which("systemctl", ("/usr/bin/systemctl", "/bin/systemctl"))


def _systemd_wanted(cfg: Dict[str, Any], unit: str) -> bool:
    inc = (cfg.get("include") or {}).get("systemd")
    if inc:
        return unit in set(inc)
    exc = set((cfg.get("exclude") or {}).get("systemd") or [])
    base = unit[:-8] if unit.endswith(".service") else unit
    if unit in exc or base in exc:
        return False
    for p in DEFAULT_SYSTEMD_EXCLUDE:
        p = p.strip()
        if p.endswith("@") or p.endswith("-"):
            if base.startswith(p):
                return False
        elif base == p or base.startswith(p + "@") or base.startswith(p + "-"):
            return False
    return True


def systemd_services(cfg: Dict[str, Any]) -> List[Dict[str, Any]]:
    systemctl = _systemctl_bin()
    if not systemctl:
        return []
    rc, out, err = run(
        [systemctl, "list-units", "--type=service", "--all", "--no-legend", "--plain", "--no-pager"], 8
    )
    if rc != 0:
        raise RuntimeError("systemctl list-units 失败: %s" % (err.strip()[:200] or "rc=%s" % rc))
    units: List[Tuple[str, str, str, str, str]] = []
    for line in out.splitlines():
        parts = line.strip().split(None, 4)
        if len(parts) < 5:
            continue
        unit, load, active, sub, desc = parts[0], parts[1], parts[2], parts[3], parts[4]
        if not unit.endswith(".service") or load != "loaded":
            continue
        if not _systemd_wanted(cfg, unit):
            continue
        units.append((unit, load, active, sub, desc))
    if not units:
        return []

    props: Dict[str, Dict[str, str]] = {}
    rc_p, out_p, _ = run(
        [systemctl, "show", *[u[0] for u in units], "--timestamp=unix", "--no-pager", "-p",
         "Id,MainPID,MemoryCurrent,CPUUsageNSec,ActiveEnterTimestamp"],
        8,
    )
    if rc_p == 0:
        block: Dict[str, str] = {}
        for line in out_p.splitlines() + [""]:
            if not line.strip():
                if block.get("Id"):
                    props[block["Id"]] = block
                block = {}
                continue
            if "=" in line:
                key, value = line.split("=", 1)
                block[key.strip()] = value.strip()

    now_mono = time.monotonic()
    now_epoch = time.time()
    result: List[Dict[str, Any]] = []
    for unit, _load, active_state, sub_state, desc in units:
        p = props.get(unit, {})
        sid = "systemd:" + unit
        if active_state == "active":
            status = "running"
        elif active_state == "failed":
            status = "error"
        elif active_state in ("activating", "reloading"):
            status = "degraded"
        else:
            status = "stopped"

        try:
            pid = int(p.get("MainPID") or 0)
        except ValueError:
            pid = 0
        mem_mb = None
        raw_mem = str(p.get("MemoryCurrent") or "")
        if raw_mem.lstrip("-").isdigit():
            mem_int = int(raw_mem)
            if 0 < mem_int < 10 ** 15:
                mem_mb = round(mem_int / 1048576.0, 2)
        cpu = None
        try:
            cpu_ns = int(p.get("CPUUsageNSec") or 0)
        except ValueError:
            cpu_ns = 0
        if cpu_ns > 0:
            with _SYS_CPU_LOCK:
                prev = _SYS_CPU_PREV.get(unit)
                _SYS_CPU_PREV[unit] = (cpu_ns, now_mono)
            if prev and now_mono > prev[1] and cpu_ns >= prev[0]:
                cpu = round(min(400.0, (cpu_ns - prev[0]) / 1e9 / (now_mono - prev[1]) * 100.0), 2)
        uptime_s = None
        raw_ts = str(p.get("ActiveEnterTimestamp") or "")
        if status == "running" and raw_ts.startswith("@"):
            try:
                epoch = int(raw_ts[1:])
                if epoch > 0:
                    uptime_s = max(0, int(now_epoch - epoch))
            except ValueError:
                pass
        meta = meta_of(cfg, sid, desc or unit)
        result.append({
            "id": sid,
            "kind": "systemd",
            "name": unit,
            "title": meta["title"],
            "desc": meta["desc"] or desc or "",
            "status": status,
            "detail": "%s (%s)" % (active_state, sub_state),
            "health": None,
            "cpu": cpu,
            "mem_mb": mem_mb,
            "mem_limit_mb": None,
            "pid": pid if pid > 0 else None,
            "uptime_seconds": uptime_s,
            "restarts": None,
            "ports": [],
            "image": "",
            "protected": sid in (cfg.get("protected") or []),
        })
    return result


# --------------------------------------------------------------------------- #
# 聚合
# --------------------------------------------------------------------------- #
def collect_services(cfg: Dict[str, Any], force: bool = False) -> Tuple[List[Dict[str, Any]], List[str]]:
    """返回 (服务列表, 采集错误列表)。单个数据源失败不影响其它来源。"""
    if force:
        CACHE.clear()

    def produce() -> Tuple[List[Dict[str, Any]], List[str]]:
        services: List[Dict[str, Any]] = []
        errors: List[str] = []
        for name, fn in (("docker", docker_services), ("pm2", pm2_services), ("systemd", systemd_services)):
            try:
                services.extend(fn(cfg))
            except Exception as exc:  # noqa: BLE001
                errors.append("%s: %s" % (name, str(exc)[:160]))
        order = {"error": 0, "degraded": 1, "running": 2, "stopped": 3, "unknown": 4}
        kind_order = {"docker": 0, "pm2": 1, "systemd": 2}
        services.sort(key=lambda s: (kind_order.get(s["kind"], 9), order.get(s["status"], 9), s["name"].lower()))
        return services, errors

    return CACHE.get("services", 4.0, produce)


def _clean_text(value: Any, limit: int) -> str:
    if value is None:
        return ""
    return " ".join(str(value).split())[:limit]


def normalize_sites(cfg: Dict[str, Any]) -> List[Dict[str, Any]]:
    """把 agent.json 的 sites 配置规范化为 App 可直接渲染的站点清单。

    配置示例（每个节点只写自己机器上的站点，App 会把各节点的清单合并展示）：
      "sites": [
        {"id": "blog", "title": "博客", "domain": "catvo.net", "url": "https://catvo.net/",
         "icon": "doc.richtext", "note": "停止 = 开启维护页并清理 CDN 缓存",
         "primary": "systemd:catvo-blog.service", "extra": ["docker:blog-admin", "docker:waline"]}
      ]
    缺省字段补默认值，非法条目（非对象 / 无 id / 重复 id）跳过。
    改完配置重启 Agent 即可，App 下一次轮询就能看到新站点，无需重新打包 IPA。
    """
    raw = cfg.get("sites")
    if not isinstance(raw, list):
        return []
    out: List[Dict[str, Any]] = []
    seen = set()
    for item in raw:
        if not isinstance(item, dict):
            continue
        sid = _clean_text(item.get("id"), 48)
        if not sid or sid in seen:
            continue
        seen.add(sid)
        extra: List[str] = []
        extra_raw = item.get("extra")
        if isinstance(extra_raw, list):
            for e in extra_raw:
                ref = _clean_text(e, 96)
                if ref and ref not in extra:
                    extra.append(ref)
        out.append({
            "id": sid,
            "title": _clean_text(item.get("title"), 60) or sid,
            "domain": _clean_text(item.get("domain"), 120),
            "url": _clean_text(item.get("url"), 240),
            "icon": _clean_text(item.get("icon"), 60) or SITE_ICON_DEFAULT,
            "note": _clean_text(item.get("note"), 300),
            "primary": _clean_text(item.get("primary"), 96) or None,
            "extra": extra,
        })
        if len(out) >= MAX_SITES:
            break
    return out


def host_ip(cfg: Dict[str, Any]) -> str:
    if cfg.get("public_ip"):
        return str(cfg["public_ip"])
    try:
        rc, out, _ = run(["hostname", "-I"], 2)
        if rc == 0 and out.strip():
            return out.split()[0]
    except Exception:  # noqa: BLE001
        pass
    return "127.0.0.1"


def cpu_percent() -> float:
    def sample() -> Tuple[int, int]:
        with open("/proc/stat", "r", encoding="utf-8") as fh:
            parts = fh.readline().split()
        vals = [int(x) for x in parts[1:11]]
        idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
        return idle, sum(vals)

    try:
        idle_a, total_a = sample()
        time.sleep(0.15)
        idle_b, total_b = sample()
        dt = total_b - total_a
        if dt <= 0:
            return 0.0
        return round(max(0.0, min(100.0, (1.0 - (idle_b - idle_a) / dt) * 100.0)), 1)
    except Exception:  # noqa: BLE001
        return 0.0


def meminfo() -> Dict[str, int]:
    out: Dict[str, int] = {}
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as fh:
            for line in fh:
                if ":" not in line:
                    continue
                key, rest = line.split(":", 1)
                m = re.match(r"\s*(\d+)", rest)
                if m:
                    out[key] = int(m.group(1))  # kB
    except OSError:
        pass
    return out


def os_pretty_name() -> str:
    try:
        with open("/etc/os-release", "r", encoding="utf-8") as fh:
            for line in fh:
                if line.startswith("PRETTY_NAME="):
                    return line.split("=", 1)[1].strip().strip('"')
    except OSError:
        pass
    return "Linux"


def overview(cfg: Dict[str, Any]) -> Dict[str, Any]:
    services, errors = collect_services(cfg)
    counts = {"total": len(services), "running": 0, "stopped": 0, "error": 0, "degraded": 0}
    for svc in services:
        counts[svc["status"]] = counts.get(svc["status"], 0) + 1

    try:
        with open("/proc/uptime", "r", encoding="utf-8") as fh:
            uptime_s = int(float(fh.read().split()[0]))
    except Exception:  # noqa: BLE001
        uptime_s = 0
    try:
        load = [round(x, 2) for x in os.getloadavg()]
    except OSError:
        load = [0.0, 0.0, 0.0]

    mi = meminfo()
    mem_total_mb = round(mi.get("MemTotal", 0) / 1024.0, 1)
    mem_avail_mb = round(mi.get("MemAvailable", mi.get("MemFree", 0)) / 1024.0, 1)
    mem_used_mb = round(max(0.0, mem_total_mb - mem_avail_mb), 1)
    swap_total_mb = round(mi.get("SwapTotal", 0) / 1024.0, 1)
    swap_free_mb = round(mi.get("SwapFree", 0) / 1024.0, 1)

    disk_total_gb = disk_used_gb = disk_pct = 0.0
    try:
        st = os.statvfs("/")
        total = st.f_blocks * st.f_frsize
        free = st.f_bfree * st.f_frsize
        used = max(0, total - free)
        disk_total_gb = round(total / 1024 ** 3, 1)
        disk_used_gb = round(used / 1024 ** 3, 1)
        disk_pct = round(used / total * 100.0, 1) if total else 0.0
    except OSError:
        pass

    return {
        "id": str(cfg.get("node_id") or "node"),
        "name": str(cfg.get("name") or socket.gethostname()),
        "region": str(cfg.get("region") or ""),
        "hostname": socket.gethostname(),
        "ip": host_ip(cfg),
        "os": os_pretty_name(),
        "kernel": os.uname().release,
        "arch": os.uname().machine,
        "uptime_seconds": uptime_s,
        "load": load,
        "cpu_percent": cpu_percent(),
        "cpu_cores": os.cpu_count() or 1,
        "mem_total_mb": mem_total_mb,
        "mem_used_mb": mem_used_mb,
        "mem_percent": round(mem_used_mb / mem_total_mb * 100.0, 1) if mem_total_mb else 0.0,
        "swap_total_mb": swap_total_mb,
        "swap_used_mb": round(max(0.0, swap_total_mb - swap_free_mb), 1),
        "disk_total_gb": disk_total_gb,
        "disk_used_gb": disk_used_gb,
        "disk_percent": disk_pct,
        "counts": counts,
        "errors": errors,
        "agent_version": VERSION,
        "ts": int(time.time()),
        "time": iso_now(),
    }


# --------------------------------------------------------------------------- #
# 操作 / 日志
# --------------------------------------------------------------------------- #
class ApiError(Exception):
    def __init__(self, status: int, code: str, message: str) -> None:
        super().__init__(message)
        self.status = status
        self.code = code
        self.message = message


def _split_id(sid: str) -> Tuple[str, str]:
    if ":" not in sid:
        raise ApiError(400, "bad_id", "服务 id 格式应为 kind:name")
    kind, name = sid.split(":", 1)
    if kind not in ("docker", "pm2", "systemd") or not re.match(r"^[A-Za-z0-9_.@:-]+$", name):
        raise ApiError(400, "bad_id", "非法的服务 id")
    return kind, name


def _find_service(cfg: Dict[str, Any], sid: str, force: bool = False) -> Dict[str, Any]:
    services, _errors = collect_services(cfg, force=force)
    for svc in services:
        if svc["id"] == sid:
            return svc
    raise ApiError(404, "not_found", "未找到服务 %s" % sid)


def perform_action(cfg: Dict[str, Any], sid: str, action: str) -> Dict[str, Any]:
    if action not in ALLOWED_ACTIONS:
        raise ApiError(400, "bad_action", "仅支持 start / stop / restart")
    kind, name = _split_id(sid)
    _find_service(cfg, sid, force=True)
    if sid in (cfg.get("protected") or []):
        raise ApiError(403, "protected", PROTECTED_BY_DEFAULT)

    if kind == "docker":
        binary = _docker_bin()
        cmd = [binary or "docker", action, name]
    elif kind == "pm2":
        binary = _pm2_bin()
        if not binary:
            raise ApiError(500, "no_pm2", "本机未找到 pm2")
        cmd = [binary, action, name]
    else:
        binary = _systemctl_bin()
        if not binary:
            raise ApiError(500, "no_systemctl", "本机未找到 systemctl")
        cmd = [binary, action, name]

    # systemd 单元可能包着耗时的启停脚本（如 catvo-blog.service 调 blog stop/start，
    # 含等维护页生效 + 清 CDN + docker stop 10s×2，单次约 30–45s），给足 90s 再判超时。
    if kind == "docker":
        timeout = 35
    elif kind == "systemd":
        timeout = 90
    else:
        timeout = 25
    rc, out, err = run(cmd, timeout, env=_pm2_env() if kind == "pm2" else None)
    CACHE.clear()
    tail = (out + err).strip()[-600:]
    if rc != 0:
        raise ApiError(502, "action_failed", "命令执行失败（rc=%s）：%s" % (rc, tail or "无输出"))
    svc = _find_service(cfg, sid, force=True)
    return {"action": action, "service": svc, "output": tail}


def read_logs(cfg: Dict[str, Any], sid: str, lines: int) -> Dict[str, Any]:
    lines = max(5, min(lines, 400))
    kind, name = _split_id(sid)
    _find_service(cfg, sid)
    text = ""
    if kind == "docker":
        docker = _docker_bin() or "docker"
        rc, out, err = run([docker, "logs", "--tail", str(lines), "--timestamps", name], 12)
        text = out + err
    elif kind == "pm2":
        for proc in _pm2_list(cfg):
            if str(proc.get("name")) != name:
                continue
            env = proc.get("pm2_env") or {}
            chunks: List[str] = []
            for key in ("pm_out_log_path", "pm_err_log_path"):
                path = env.get(key)
                if path and os.path.exists(path):
                    try:
                        with open(path, "rb") as fh:
                            fh.seek(0, os.SEEK_END)
                            size = fh.tell()
                            fh.seek(max(0, size - 128 * 1024))
                            data = fh.read().decode("utf-8", "replace")
                        chunks.append("== %s ==\n%s" % (os.path.basename(path), "\n".join(data.splitlines()[-lines:])))
                    except OSError as exc:
                        chunks.append("读取 %s 失败: %s" % (path, exc))
            if not chunks:
                pm2 = _pm2_bin() or "pm2"
                _rc, out, err = run([pm2, "logs", name, "--lines", str(lines), "--nostream"], 12, env=_pm2_env())
                chunks.append(out + err)
            text = "\n".join(chunks)
            break
        if not text:
            raise ApiError(404, "no_logs", "未找到 pm2 进程日志")
    else:
        journalctl = which("journalctl", ("/usr/bin/journalctl", "/bin/journalctl")) or "journalctl"
        rc, out, err = run([journalctl, "-u", name, "-n", str(lines), "--no-pager", "-o", "short-iso"], 12)
        if rc != 0 and not out:
            raise ApiError(502, "logs_failed", err.strip()[:200] or "journalctl 失败")
        text = out
    if len(text) > 48000:
        text = text[-48000:]
    return {"id": sid, "lines": len(text.splitlines()), "text": text.rstrip("\n")}


# --------------------------------------------------------------------------- #
# HTTP 层
# --------------------------------------------------------------------------- #
class AppState:
    cfg: Dict[str, Any] = {}
    token: str = ""
    failures: List[float] = []
    locked_until: float = 0.0
    lock: threading.Lock = threading.Lock()


def _client_ip(handler: "Handler") -> str:
    return handler.headers.get("X-Real-IP") or handler.client_address[0]


class Handler(BaseHTTPRequestHandler):
    server_version = "NodeDeck/" + VERSION
    sys_version = ""
    protocol_version = "HTTP/1.1"

    # -- 响应工具 ---------------------------------------------------------- #
    def _send_json(self, status: int, payload: Dict[str, Any]) -> None:
        body = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _ok(self, data: Any) -> None:
        self._send_json(200, {"ok": True, "data": data, "ts": int(time.time())})

    def _err(self, status: int, code: str, message: str) -> None:
        self._send_json(status, {"ok": False, "error": {"code": code, "message": message}, "ts": int(time.time())})

    # -- 鉴权 -------------------------------------------------------------- #
    def _auth(self) -> bool:
        now = time.time()
        with AppState.lock:
            if AppState.locked_until > now:
                self._err(429, "locked", "鉴权失败次数过多，请稍后再试")
                return False
        supplied = self.headers.get("X-ND-Token", "")
        token = AppState.token
        if token and supplied and hmac.compare_digest(supplied.encode("utf-8"), token.encode("utf-8")):
            with AppState.lock:
                AppState.failures.clear()
            return True
        with AppState.lock:
            AppState.failures = [t for t in AppState.failures if now - t < 60.0]
            AppState.failures.append(now)
            if len(AppState.failures) >= 6:
                AppState.locked_until = now + 180.0
                AppState.failures.clear()
        self._err(401, "unauthorized", "令牌无效")
        return False

    # -- 路由 -------------------------------------------------------------- #
    def do_GET(self) -> None:  # noqa: N802
        try:
            self._route_get()
        except ApiError as exc:
            self._err(exc.status, exc.code, exc.message)
        except Exception as exc:  # noqa: BLE001
            self._err(500, "internal", "服务端异常: %s" % str(exc)[:200])

    def _route_get(self) -> None:
        parsed = urllib.parse.urlsplit(self.path)
        path = parsed.path.rstrip("/") or "/"
        query = urllib.parse.parse_qs(parsed.query)
        if path in ("/api/v1/health", "/health"):
            self._ok({"service": "nodedeck-agent", "version": VERSION})
            return
        if not path.startswith(BASE_PATH + "/"):
            self._err(404, "not_found", "未知路径")
            return
        if not self._auth():
            return
        rest = path[len(BASE_PATH) + 1:]
        segments = [urllib.parse.unquote(s) for s in rest.split("/")]
        cfg = AppState.cfg
        if segments == ["overview"]:
            self._ok(overview(cfg))
        elif segments == ["services"]:
            services, errors = collect_services(cfg)
            self._ok({"services": services, "errors": errors, "node": {"id": cfg.get("node_id"), "name": cfg.get("name")}, "sites": normalize_sites(cfg)})
        elif segments == ["sites"]:
            self._ok({"sites": normalize_sites(cfg), "node": {"id": cfg.get("node_id"), "name": cfg.get("name")}})
        elif len(segments) == 2 and segments[0] == "services":
            self._ok(_find_service(cfg, segments[1]))
        elif len(segments) == 3 and segments[0] == "services" and segments[2] == "logs":
            try:
                lines = int(query.get("lines", ["120"])[0])
            except ValueError:
                lines = 120
            self._ok(read_logs(cfg, segments[1], lines))
        else:
            self._err(404, "not_found", "未知路径")

    def do_POST(self) -> None:  # noqa: N802
        try:
            self._route_post()
        except ApiError as exc:
            self._err(exc.status, exc.code, exc.message)
        except Exception as exc:  # noqa: BLE001
            self._err(500, "internal", "服务端异常: %s" % str(exc)[:200])

    def _route_post(self) -> None:
        parsed = urllib.parse.urlsplit(self.path)
        path = parsed.path.rstrip("/")
        if not path.startswith(BASE_PATH + "/"):
            self._err(404, "not_found", "未知路径")
            return
        if not self._auth():
            return
        rest = path[len(BASE_PATH) + 1:]
        segments = [urllib.parse.unquote(s) for s in rest.split("/")]
        if not (len(segments) == 3 and segments[0] == "services" and segments[2] == "action"):
            self._err(404, "not_found", "未知路径")
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_BODY:
            raise ApiError(400, "bad_body", "请求体为空或过大")
        raw = self.rfile.read(length)
        try:
            body = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            raise ApiError(400, "bad_json", "请求体不是合法 JSON")
        action = str((body or {}).get("action") or "")
        self._ok(perform_action(AppState.cfg, segments[1], action))

    def do_OPTIONS(self) -> None:  # noqa: N802
        self._err(405, "method_not_allowed", "不支持跨域访问")

    def log_message(self, fmt: str, *args) -> None:  # noqa: A003
        sys.stderr.write("[nodedeck] %s %s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), _client_ip(self), fmt % args))


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True


# --------------------------------------------------------------------------- #
# 配置 / 启动
# --------------------------------------------------------------------------- #
def load_config(path: str) -> Dict[str, Any]:
    with open(path, "r", encoding="utf-8") as fh:
        cfg = json.load(fh)
    if not isinstance(cfg, dict):
        raise ValueError("配置文件必须是 JSON 对象")
    if not cfg.get("token") or len(str(cfg.get("token"))) < 16:
        raise ValueError("token 缺失或过短（至少 16 字符）")
    cfg.setdefault("node_id", "node")
    cfg.setdefault("name", socket.gethostname())
    cfg.setdefault("host", "127.0.0.1")
    cfg.setdefault("port", 9787)
    return cfg


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="NodeDeck Agent")
    parser.add_argument("--config", default=os.environ.get("NODEDECK_CONFIG", "/etc/nodedeck/agent.json"))
    parser.add_argument("--version", action="store_true")
    args = parser.parse_args(argv)
    if args.version:
        print(VERSION)
        return 0
    try:
        cfg = load_config(args.config)
    except Exception as exc:  # noqa: BLE001
        print("加载配置失败: %s" % exc, file=sys.stderr)
        return 2
    AppState.cfg = cfg
    AppState.token = str(cfg["token"])

    host, port = str(cfg["host"]), int(cfg["port"])
    try:
        server = Server((host, port), Handler)
    except OSError as exc:
        print("监听 %s:%s 失败: %s" % (host, port, exc), file=sys.stderr)
        return 1

    def _stop(_signum, _frame) -> None:
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)
    print("[nodedeck] agent %s listening on %s:%s (node=%s)" % (VERSION, host, port, cfg.get("node_id")), flush=True)
    try:
        server.serve_forever(poll_interval=0.4)
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
