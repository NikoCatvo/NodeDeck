import Foundation

/// 演示数据：未配置服务器地址或手动开启「演示模式」时使用，数值随刷新轻微波动，便于观察实时刷新效果。
enum DemoData {

    static func services(for server: ServerConfig, at date: Date = Date()) -> [ServiceInfo] {
        let t = date.timeIntervalSince1970
        let running = server.id == "hz" ? hzTemplates(t) : tokyoTemplates(t)
        return running
    }

    private static func jitter(_ t: TimeInterval, _ seed: Int, _ base: Double, _ amp: Double) -> Double {
        let v = base + sin(t * 0.35 + Double(seed) * 1.7) * amp + sin(t * 1.3 + Double(seed) * 0.6) * amp * 0.35
        return max(0, (v * 100).rounded() / 100)
    }

    private static func svc(_ id: String, kind: String, name: String, title: String, desc: String,
                            status: String = "running", detail: String = "Up 3 days", health: String? = nil,
                            cpu: Double? = 0.1, mem: Double? = 4, limit: Double? = nil, pid: Int? = 1000,
                            uptime: Int? = 262020, restarts: Int? = 0, ports: [String] = [], image: String = "",
                            protected: Bool = false) -> ServiceInfo {
        ServiceInfo(id: id, kind: kind, name: name, title: title, desc: desc, status: status, detail: detail,
                    health: health, cpu: cpu, memMb: mem, memLimitMb: limit, pid: pid, uptimeSeconds: uptime,
                    restarts: restarts, ports: ports, image: image, protected: protected)
    }

    private static func tokyoTemplates(_ t: TimeInterval) -> [ServiceInfo] {
        [
            svc("docker:aria2", kind: "docker", name: "aria2", title: "Aria2 下载器", desc: "Cloudreve 离线下载后端",
                cpu: jitter(t, 1, 0.02, 0.03), mem: jitter(t, 2, 1.1, 0.3), limit: 128, pid: 2190, uptime: intUptime(t, 262020),
                ports: ["6800/tcp", "6888/tcp", "6888/udp"], image: "p3terx/aria2-pro"),
            svc("docker:blog-admin", kind: "docker", name: "blog-admin", title: "博客后台", desc: "catvo.net 内容管理后台 · 127.0.0.1:3001",
                cpu: jitter(t, 3, 0.03, 0.04), mem: jitter(t, 4, 2.0, 0.5), limit: 768, pid: 2181, uptime: intUptime(t, 262020),
                ports: ["127.0.0.1:3001->3001/tcp"], image: "blog-admin:latest"),
            svc("docker:cloudreve", kind: "docker", name: "cloudreve", title: "Cloudreve 网盘", desc: "drive.catvo.net 私有网盘 · 5212",
                cpu: jitter(t, 5, 0.25, 0.2), mem: jitter(t, 6, 3.9, 0.4), limit: 256, pid: 2201, uptime: intUptime(t, 262020),
                ports: ["127.0.0.1:5212->5212/tcp"], image: "cloudreve/cloudreve:latest"),
            svc("docker:ghproxy", kind: "docker", name: "ghproxy", title: "GitHub 加速", desc: "github.catvo.net 反代 · 8046",
                status: "stopped", detail: "Exited (0) 2 hours ago", cpu: nil, mem: nil, limit: 128, pid: nil, uptime: nil,
                ports: ["0.0.0.0:8046->8080/tcp"], image: "wjqserver/ghproxy:latest"),
            svc("docker:komari", kind: "docker", name: "komari", title: "Komari 探针", desc: "status.catvo.net 监控面板 · 8083",
                cpu: jitter(t, 7, 0.55, 0.25), mem: jitter(t, 8, 6.6, 0.5), limit: nil, pid: 2188, uptime: intUptime(t, 262020),
                ports: ["0.0.0.0:8083->25774/tcp"], image: "ghcr.io/komari-monitor/komari:latest"),
            svc("docker:nginx", kind: "docker", name: "nginx", title: "Nginx 网关", desc: "反向代理 · TLS 终结 · 全站流量入口（受保护）",
                cpu: jitter(t, 9, 0.2, 0.12), mem: jitter(t, 10, 11.2, 1.2), limit: nil, pid: 2179, uptime: intUptime(t, 262020),
                ports: ["0.0.0.0:80->80/tcp", "0.0.0.0:443->443/tcp"], image: "nginx:alpine", protected: true),
            svc("docker:waline", kind: "docker", name: "waline", title: "Waline 评论", desc: "博客评论系统 · 127.0.0.1:8360",
                cpu: jitter(t, 11, 0.45, 0.25), mem: jitter(t, 12, 58.0, 3.0), limit: 256, pid: 2184, uptime: intUptime(t, 262020),
                ports: ["127.0.0.1:8360->8360/tcp"], image: "waline-patched:latest"),
            svc("systemd:catvo-blog.service", kind: "systemd", name: "catvo-blog.service", title: "博客（catvo.net）", desc: "catvo.net / ovoblog.net · 停止即切维护页 503，启停后台与评论容器",
                detail: "active (exited)", cpu: 0, mem: jitter(t, 32, 1.5, 0.2), pid: 1210, uptime: intUptime(t, 262000)),
            svc("docker:zipline", kind: "docker", name: "zipline", title: "Zipline 图床", desc: "image / up.catvo.net 图片托管 · 3010",
                cpu: jitter(t, 13, 0.04, 0.04), mem: jitter(t, 14, 6.7, 0.6), limit: 560, pid: 2186, uptime: intUptime(t, 262020),
                ports: ["127.0.0.1:3010->3000/tcp"], image: "ghcr.io/diced/zipline:latest"),
            svc("docker:zipline-db", kind: "docker", name: "zipline-db", title: "Zipline 数据库", desc: "PostgreSQL 16 · 图床元数据",
                detail: "Up 3 days (healthy)", health: "healthy", cpu: jitter(t, 15, 0.5, 0.2), mem: jitter(t, 16, 7.2, 0.4), limit: 128, pid: 2182,
                uptime: intUptime(t, 262020), ports: ["5432/tcp"], image: "postgres:16-alpine"),
            svc("pm2:telebox", kind: "pm2", name: "telebox", title: "Telebox", desc: "Telegram 消息中转 · PM2 托管",
                detail: "online", cpu: jitter(t, 17, 0.02, 0.03), mem: jitter(t, 18, 2.4, 0.3), pid: 1381, uptime: intUptime(t, 262020),
                restarts: 2, image: "/root/telebox"),
            svc("systemd:captcha-verify.service", kind: "systemd", name: "captcha-verify.service", title: "验证码校验", desc: "图床上传人机验证 · 127.0.0.1:3011",
                detail: "active (running)", cpu: jitter(t, 19, 0.02, 0.02), mem: jitter(t, 20, 0.5, 0.1), pid: 1201, uptime: intUptime(t, 262000)),
            svc("systemd:docker-cdn-purge.service", kind: "systemd", name: "docker-cdn-purge.service", title: "CDN 自动刷新", desc: "监听容器事件清理 CDN 缓存",
                detail: "active (running)", cpu: 0, mem: jitter(t, 21, 2.1, 0.2), pid: 1204, uptime: intUptime(t, 262000)),
            svc("systemd:fail2ban.service", kind: "systemd", name: "fail2ban.service", title: "Fail2Ban 防护", desc: "SSH 与扫描器自动封禁",
                detail: "active (running)", cpu: jitter(t, 22, 0.12, 0.08), mem: jitter(t, 23, 5.2, 0.3), pid: 1009, uptime: intUptime(t, 262000)),
            svc("systemd:fanout.service", kind: "systemd", name: "fanout.service", title: "fanout 出口网关", desc: "VPN Gate 出口扇出",
                status: "stopped", detail: "inactive (dead)", cpu: nil, mem: nil, pid: nil, uptime: nil),
            svc("systemd:komari-agent.service", kind: "systemd", name: "komari-agent.service", title: "Komari Agent", desc: "探针数据上报",
                detail: "active (running)", cpu: jitter(t, 24, 0.02, 0.02), mem: jitter(t, 25, 1.2, 0.2), pid: 1310, uptime: intUptime(t, 262000)),
            svc("systemd:sing-box.service", kind: "systemd", name: "sing-box.service", title: "sing-box", desc: "代理内核",
                detail: "active (running)", cpu: jitter(t, 26, 0.05, 0.05), mem: jitter(t, 27, 39.5, 2.5), pid: 1333, uptime: intUptime(t, 262000)),
            svc("systemd:tg-username-update.service", kind: "systemd", name: "tg-username-update.service", title: "TG 用户名更新", desc: "Telegram Name Updating bot",
                detail: "active (running)", cpu: jitter(t, 28, 0.01, 0.01), mem: jitter(t, 29, 10.6, 0.6), pid: 1466, uptime: intUptime(t, 262000)),
            svc("systemd:x-ui.service", kind: "systemd", name: "x-ui.service", title: "3x-UI 面板", desc: "代理节点管理 · 端口 20505",
                detail: "active (running)", cpu: jitter(t, 30, 1.1, 0.7), mem: jitter(t, 31, 58.0, 3.0), pid: 1388, uptime: intUptime(t, 262000)),
        ]
    }

    private static func hzTemplates(_ t: TimeInterval) -> [ServiceInfo] {
        [
            svc("docker:allparse", kind: "docker", name: "allparse", title: "AllParse 解析", desc: "链接解析服务 · 7777",
                detail: "Up 6 days (healthy)", health: "healthy", cpu: jitter(t, 41, 0.03, 0.03), mem: jitter(t, 42, 12.6, 0.8),
                pid: 2870, uptime: intUptime(t, 540000), ports: ["0.0.0.0:7777->7777/tcp"], image: "allparse:v1.0.2"),
            svc("docker:new-api", kind: "docker", name: "new-api", title: "API 中转站（new-api）", desc: "api.catvo.net · LLM API 中转网关 · 127.0.0.1:3002",
                cpu: jitter(t, 71, 0.18, 0.12), mem: jitter(t, 72, 86.0, 6.0), limit: 512, pid: 3101, uptime: intUptime(t, 14000),
                ports: ["127.0.0.1:3002->3000/tcp"], image: "ghcr.nju.edu.cn/futureppo/new-api:latest"),
            svc("docker:wb2api", kind: "docker", name: "wb2api", title: "WB2API 账号池", desc: "wb.catvo.net · WorkBuddy 转 API 上游 · 127.0.0.1:7863",
                detail: "Up 2 hours (healthy)", health: "healthy", cpu: jitter(t, 73, 0.12, 0.08), mem: jitter(t, 74, 64.0, 4.0), limit: 384, pid: 3104, uptime: intUptime(t, 7200),
                ports: ["127.0.0.1:7863->7863/tcp"], image: "ghcr.nju.edu.cn/linguo2625469/workbuddy2api-panel:latest"),
            svc("docker:promptshim", kind: "docker", name: "promptshim", title: "PromptShim 改写", desc: "wb2api 上游提示词改写 · 127.0.0.1:7864",
                cpu: jitter(t, 75, 0.03, 0.02), mem: jitter(t, 76, 18.0, 1.5), limit: 128, pid: 3107, uptime: intUptime(t, 6800),
                ports: ["127.0.0.1:7864->7864/tcp"], image: "ghcr.nju.edu.cn/linguo2625469/workbuddy2api-panel:latest"),
            svc("docker:promptshim-nsfw", kind: "docker", name: "promptshim-nsfw", title: "PromptShim NSFW", desc: "wb2api 上游提示词改写（NSFW）· 127.0.0.1:7865",
                cpu: jitter(t, 77, 0.03, 0.02), mem: jitter(t, 78, 18.0, 1.5), limit: 128, pid: 3109, uptime: intUptime(t, 4200),
                ports: ["127.0.0.1:7865->7865/tcp"], image: "ghcr.nju.edu.cn/linguo2625469/workbuddy2api-panel:latest"),
            svc("docker:snowluma", kind: "docker", name: "snowluma", title: "SnowLuma 框架", desc: "QQ 机器人框架 · snow.catvo.net · 5099",
                cpu: jitter(t, 43, 1.2, 0.7), mem: jitter(t, 44, 735.0, 18.0), pid: 2950, uptime: intUptime(t, 1040000),
                ports: ["0.0.0.0:5099->5099/tcp", "0.0.0.0:3001->3001/tcp"], image: "72d9d31597df"),
            svc("pm2:qqbot", kind: "pm2", name: "qqbot", title: "咔咔珂框架", desc: "kakake QQ 机器人 · mk.catvo.net · 8787",
                detail: "online", cpu: jitter(t, 45, 0.05, 0.06), mem: jitter(t, 46, 4.6, 0.5), pid: 2846228, uptime: intUptime(t, 6650000),
                restarts: 5, image: "/root/kakake"),
            svc("systemd:abf-relay.service", kind: "systemd", name: "abf-relay.service", title: "ABF 中继", desc: "Abstract Brawl WebSocket Relay",
                detail: "active (running)", cpu: jitter(t, 47, 0.03, 0.03), mem: jitter(t, 48, 6.4, 0.4), pid: 1571, uptime: intUptime(t, 6650000)),
            svc("systemd:fail2ban.service", kind: "systemd", name: "fail2ban.service", title: "Fail2Ban 防护", desc: "SSH 与扫描器自动封禁",
                detail: "active (running)", cpu: jitter(t, 49, 0.04, 0.03), mem: jitter(t, 50, 12.6, 0.4), pid: 1012, uptime: intUptime(t, 6650000)),
            svc("systemd:komari-agent.service", kind: "systemd", name: "komari-agent.service", title: "Komari Agent", desc: "探针数据上报",
                detail: "active (running)", cpu: jitter(t, 51, 0.02, 0.02), mem: jitter(t, 52, 22.6, 0.8), pid: 1033, uptime: intUptime(t, 6650000)),
            svc("systemd:nginx.service", kind: "systemd", name: "nginx.service", title: "Nginx 网关", desc: "站点反代 · TLS 终结（受保护）",
                detail: "active (running)", cpu: jitter(t, 53, 0.06, 0.05), mem: jitter(t, 54, 6.6, 0.4), pid: 1571736, uptime: intUptime(t, 6650000),
                protected: true),
        ]
    }

    private static func intUptime(_ t: TimeInterval, _ base: Int) -> Int {
        base + Int(t.truncatingRemainder(dividingBy: 86400))
    }

    static func overview(for server: ServerConfig, services: [ServiceInfo], at date: Date = Date()) -> NodeOverview {
        let t = date.timeIntervalSince1970
        let isHZ = server.id == "hz"
        let cores = 1
        let total = services.count
        let runningCount = services.filter { $0.status == "running" }.count
        let stopped = services.filter { $0.status == "stopped" }.count
        let errorCount = services.filter { $0.status == "error" }.count
        let degraded = services.filter { $0.status == "degraded" }.count
        let memTotal: Double = isHZ ? 1893.0 : 963.2
        let svcMem = services.compactMap { $0.memMb }.reduce(0, +)
        let memUsed = isHZ ? jitter(t, 61, 1432, 24) : jitter(t, 62, 690, 22)
        _ = svcMem
        let cpu = isHZ ? jitter(t, 63, 6.5, 4.0) : jitter(t, 64, 22.0, 12.0)
        let diskUsed: Double = isHZ ? 26.8 : 14.3
        let diskTotal: Double = isHZ ? 40.0 : 19.6
        let uptime = isHZ ? (6660000 + Int(t.truncatingRemainder(dividingBy: 86400))) : (262020 + Int(t.truncatingRemainder(dividingBy: 86400)))
        let loadBase: Double = isHZ ? 0.14 : 0.82
        return NodeOverview(
            id: server.id,
            name: server.name,
            region: server.region,
            hostname: isHZ ? "iZbp1fhg0d8g5b9c2k7nZ" : "DMIT-Tokyovo",
            ip: isHZ ? "112.124.3.218" : "191.222.210.99",
            os: isHZ ? "Debian GNU/Linux 13 (trixie)" : "Ubuntu 26.04.1 LTS",
            kernel: isHZ ? "6.8.0-88-generic" : "7.3.9-bbrv3-max",
            arch: "x86_64",
            uptimeSeconds: uptime,
            load: [jitter(t, 65, loadBase, 0.2), jitter(t, 66, loadBase * 0.8, 0.15), jitter(t, 67, loadBase * 0.7, 0.1)],
            cpuPercent: cpu,
            cpuCores: cores,
            memTotalMb: memTotal,
            memUsedMb: memUsed,
            memPercent: (memUsed / memTotal * 1000).rounded() / 10,
            swapTotalMb: isHZ ? 0 : 2048,
            swapUsedMb: isHZ ? 0 : 960,
            diskTotalGb: diskTotal,
            diskUsedGb: diskUsed,
            diskPercent: (diskUsed / diskTotal * 1000).rounded() / 10,
            counts: NodeCounts(total: total, running: runningCount, stopped: stopped, error: errorCount, degraded: degraded),
            errors: [],
            agentVersion: "1.0.3"
        )
    }

    static func logs(for service: ServiceInfo, server: ServerConfig) -> String {
        let now = Date()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let base = now.addingTimeInterval(-300)
        let lines: [String]
        switch service.kind {
        case "docker":
            lines = [
                "\(formatter.string(from: base)) [info] starting \(service.name) (image: \(service.image.isEmpty ? "n/a" : service.image))",
                "\(formatter.string(from: base.addingTimeInterval(2))) [info] configuration loaded, listening on configured ports",
                "\(formatter.string(from: base.addingTimeInterval(12))) [info] health check passed",
                "\(formatter.string(from: base.addingTimeInterval(64))) [info] request handled 200 GET /",
                "\(formatter.string(from: base.addingTimeInterval(128))) [warn] slow upstream response 1.82s",
                "\(formatter.string(from: base.addingTimeInterval(131))) [info] request handled 200 GET /api/status",
                "\(formatter.string(from: base.addingTimeInterval(240))) [info] \(service.detail)",
            ]
        case "pm2":
            lines = [
                "[PM2] \(service.title) online · pid \(service.pid ?? 0) · restarts \(service.restarts ?? 0)",
                "\(formatter.string(from: base.addingTimeInterval(5))) INFO  [runtime] boot sequence complete, cwd \(service.image)",
                "\(formatter.string(from: base.addingTimeInterval(20))) INFO  [plugin] loaded 4 plugins",
                "\(formatter.string(from: base.addingTimeInterval(90))) INFO  [ws] connected upstream gateway",
                "\(formatter.string(from: base.addingTimeInterval(180))) INFO  [heartbeat] ok",
            ]
        default:
            lines = [
                "\(formatter.string(from: base)) \(service.name): Started \(service.title)",
                "\(formatter.string(from: base.addingTimeInterval(1))) systemd[1]: Started \(service.name) - \(service.desc)",
                "\(formatter.string(from: base.addingTimeInterval(30))) \(service.name)[\(service.pid ?? 0)]: ready",
                "\(formatter.string(from: base.addingTimeInterval(120))) \(service.name)[\(service.pid ?? 0)]: tick ok",
            ]
        }
        return (["== 演示日志 · \(server.name) · \(service.title) =="] + lines).joined(separator: "\n")
    }
}
