# NodeDeck

统一管理多台自托管服务器（当前为 **东京机** 与 **杭州机**）的 iOS 控制台：

- **NodeDeck Agent**：部署在每台服务器上的单文件 Python Agent（仅标准库），枚举 Docker / PM2 / systemd 服务状态、主机指标与日志，并执行启停操作。
- **NodeDeck iOS**：SwiftUI 应用（iOS 17+，iOS 26 上启用原生 Liquid Glass，旧系统使用自定义玻璃材质回退），实时轮询两台节点，提供总览、服务列表、节点/服务详情、日志查看与启停控制。
- **tools/** 与 **.github/workflows/ios.yml**：在 GitHub Actions `macos-26` 上生成 Xcode 工程、编译未签名 IPA；截图步骤为手动可选（`workflow_dispatch` 勾选 `screenshots`），可在 iPhone / 大屏 iPhone / iPad 的浅色与深色模式下批量截图。

---

## 功能

| 模块 | 能力 |
| --- | --- |
| 总览 | 两台节点的在线状态、服务运行/停止/异常/降级统计、CPU / 内存 / 磁盘进度条、需要关注的服务与离线告警；支持下拉刷新与定时自动刷新（2/5/10/15/30 秒） |
| 服务 | 全部服务列表，按节点与状态筛选，关键词搜索（名称 / 标识 / 描述），每行显示状态与 CPU 或内存；长按可快速重启/停止 |
| 站点 | 站点级控制（开启维护 / 恢复上线、重启、打开链接、进服务详情）。清单优先级：App 内自定义（站点页右上角管理，可新增/编辑/删除/排序，存本机）> 节点 `agent.json` 的 `sites` 配置（远端下发）> 内置兜底；服务标题/描述由 `meta` 下发 —— 加站点、改标题、改关联服务都不需要重新打包 IPA。每次打开 App（冷启动 / 回到前台）会把两台节点当前的服务与远端站点同上次记录的基线比对，发现新服务或新站点时弹窗询问是否添加到站点页（首次连上某节点只记基线不打扰；同一项只问一次） |
| 节点详情 | 系统、内核、主机名、IP、负载、运行时长、CPU 环形仪表、内存/Swap/磁盘、Agent 版本、该节点的服务列表与采集告警 |
| 服务详情 | 状态卡、受保护提示、启动/停止/重启（停止与重启需二次确认）、CPU/内存占用、PID、重启次数、镜像、端口映射、健康检查，以及最近 160 行日志（可复制、可刷新） |
| 设置 | 编辑两台节点的名称/区域/接口地址/访问令牌、开关节点、测试连接、保存并刷新；自动刷新与间隔、外观（跟随系统/浅色/深色）、强制演示模式、重置为预置配置 |
| 视觉 | Liquid Glass：原生玻璃（iOS 26 / Xcode 26 编译时走 `glassEffect`）+ 超薄材质/高光描边/折射色调回退；深色与浅色分别调整高光与阴影；自适应宽屏（iPhone 单列，iPad 居中双列网格） |

无配置时（未注入令牌且未填写设置）应用自动进入 **演示模式**，使用内置的两机示例数据展示全部界面。

---

## 目录结构

```
NodeDeck/
├── agent/
│   ├── nodedeck_agent.py     # 服务器端 Agent（Python 3 标准库）
│   ├── install.sh            # Linux 安装脚本（systemd 托管）
│   └── selftest.py           # Agent 自测（37 项）
├── ios/
│   ├── project.yml           # XcodeGen 工程定义
│   └── NodeDeck/             # SwiftUI 源码、Info.plist、Assets
├── tools/
│   ├── make_prefill.py       # 构建时从 CI Secrets 注入节点地址与令牌
│   ├── make_icon.py          # 生成 1024 应用图标
│   ├── pick_simulators.py    # 挑选截图用模拟器
│   ├── is_blank_shot.py      # 检测截图是否还是启动屏/纯色，触发重拍
│   └── run_screenshots.sh    # 模拟器编译 + 多尺寸/深浅色截图
├── .github/workflows/ios.yml # 云端构建 IPA + 截图 + 上传产物
└── .nodedeck/                # 本机生成的凭据与部署配置（.gitignore，不入库）
```

---

## 服务器接入

每台服务器运行一个 Agent，只监听 `127.0.0.1:9787`，由该机已有的 nginx 经随机前缀路径（`/__nd_<20位hex>/`）反向代理并终结 TLS：

```
https://<你的域名>/<随机 slug>/api/v1/...  ->  http://127.0.0.1:9787/api/v1/...
```

### 1. 生成配置

`agent.json` 字段：

```json
{
  "node_id": "tokyo",
  "name": "东京机",
  "region": "东京 · DMIT",
  "host": "127.0.0.1",
  "port": 9787,
  "slug": "__nd_xxxxxxxxxxxxxxxxxxxx",
  "token": "48 位十六进制随机令牌",
  "public_ip": "节点公网 IP",
  "protected": ["docker:nginx"],
  "include": { "systemd": ["fail2ban", "x-ui"] },
  "exclude": { "docker": [], "pm2": [], "systemd": [] },
  "meta": {
    "docker:nginx": { "title": "Nginx 网关", "desc": "反向代理 · TLS 终结（受保护）" }
  },
  "sites": [
    {
      "id": "blog",
      "title": "博客",
      "domain": "catvo.net",
      "url": "https://catvo.net/",
      "icon": "doc.richtext",
      "note": "停止 = 开启维护页并清理 CDN 缓存",
      "primary": "systemd:catvo-blog.service",
      "extra": ["docker:blog-admin", "docker:waline"]
    }
  ]
}
```

- `protected`：禁止在 App 内启停的服务（例如承载管理通道的 nginx 网关），操作返回 `403 protected`。
- `meta`：服务 ID → `{title, desc}`，覆盖 App 中该服务的显示标题与描述（改完重启 Agent 即生效，无需重新打包 App）。
- `sites`：本站点的站点清单（每个节点只写自己机器上的站点，App 按节点顺序合并）。`primary` 是决定站点状态和「开启维护 / 恢复上线」按钮的主控服务 ID（可为 `null` 表示只读入口），`extra` 是卡片上展示的关联服务，`icon` 为 SF Symbol 名称。改完配置 `systemctl restart nodedeck-agent`，App 下一次轮询即更新；Agent 未配置 `sites` 时 App 回退内置清单，旧版 Agent 不受影响。
- `include.systemd`：只纳入列出的 systemd 单元（自动忽略 `systemd-*`、`ssh`、`docker`、`getty@` 等噪声）；不填则按内置排除表自动挑选。
- Docker 优先走 `/var/run/docker.sock` 的 HTTP API（并发 inspect + stats），失败回退 CLI；所有采集带单飞（single-flight）TTL 缓存，避免多端并发重复采样。

### 2. 安装（服务器 root）

```bash
# 将 agent/nodedeck_agent.py、agent/install.sh 与你的 agent.json 上传到服务器后：
bash install.sh /path/to/agent.json
```

安装脚本会写入 `/opt/nodedeck/nodedeck_agent.py`、`/etc/nodedeck/agent.json`（600 权限）与 systemd 单元 `nodedeck-agent.service`（`Restart=always`、`MemoryMax=96M`、`CPUQuota=30%`），随后启动并自检本机 `/api/v1/health`。

### 3. nginx 反向代理

在对应站点的 `server { ... }`（HTTPS）中加入：

```nginx
location ^~ /<slug>/ {
    proxy_pass http://127.0.0.1:9787/;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_connect_timeout 5s;
    proxy_read_timeout 45s;
    proxy_send_timeout 45s;
    proxy_buffering off;
    client_max_body_size 16k;
    access_log off;
}
```

重载 nginx 后验证：

```bash
curl -s https://<域名>/<slug>/api/v1/health
# {"ok":true,"data":{"service":"nodedeck-agent","version":"..."}}
```

### Agent API

除 `/health` 外均需请求头 `X-ND-Token: <token>`。

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/v1/health` | 健康检查（免鉴权） |
| GET | `/api/v1/overview` | 主机指标 + 服务计数 + 采集告警 |
| GET | `/api/v1/services` | 服务列表 `{services, errors, node, sites}`（`sites` 为该节点 `agent.json` 规范化的站点清单） |
| GET | `/api/v1/sites` | 该节点站点清单 `{sites, node}` |
| GET | `/api/v1/services/<id>` | 单个服务 |
| GET | `/api/v1/services/<id>/logs?lines=160` | 最近日志（Docker / PM2 / journalctl） |
| POST | `/api/v1/services/<id>/action` | `{"action":"start|stop|restart"}` |

安全设计：令牌使用常量时间比较；60 秒内 6 次失败锁定 180 秒并返回 429；服务 ID 只能来自实时枚举结果并做字符白名单校验；子进程列表参数调用不经过 shell；请求体上限 8 KB。

---

## iOS 应用

### 构建（云端，推荐）

仓库已包含 `.github/workflows/ios.yml`，推送到 `main` 或 `nodedeck` 分支（或手动 `workflow_dispatch`）即可在 `macos-26` runner 上：

1. `xcodegen generate` 生成 Xcode 工程；
2. Release / device 构建未签名 `NodeDeck.app` 并打包为 `NodeDeck-unsigned.ipa`；
3. 上传产物 `NodeDeck-unsigned-ipa`（失败时附带 `NodeDeck-build-logs`）。

截图默认关闭以节省构建时间（整条流水线约 3 分钟）。需要截图时手动触发 `workflow_dispatch` 并勾选 `screenshots`，或在本地跑 `tools/run_screenshots.sh`（默认只截 iPhone 10 张，iPad 组用 `SHOOT_IPAD=1` 开启，大屏 iPhone 用 `SHOOT_LARGE=1`）。

可选 Secrets（不配置则 App 以演示模式打包，配置后安装即可直接看到两台真机）：

| Secret | 含义 |
| --- | --- |
| `ND_TOKYO_URL` | 东京机 Agent 接口地址，例如 `https://<域名>/<slug>` |
| `ND_TOKYO_TOKEN` | 东京机 `X-ND-Token` |
| `ND_HZ_URL` | 杭州机 Agent 接口地址 |
| `ND_HZ_TOKEN` | 杭州机 `X-ND-Token` |

`tools/make_prefill.py` 只在 CI 工作区改写 `ios/NodeDeck/Prefill.swift`，仓库内始终是空字符串版本。**包含 Secrets 的 IPA 已预置登录凭据，请仅私下安装，不要把产物上传到公开位置。**

### 安装 IPA

产物为**未签名 IPA**（构建环境没有 Apple 开发者证书）。在 iPhone / iPad 上安装需要自行重签或侧载：

- AltStore / SideStore / Sideloadly / TrollStore 等工具，用自己的 Apple ID 重签后安装；免费账号签名有效期为 7 天。
- 或者在有 Xcode 的 Mac 上打开 `ios/NodeDeck.xcodeproj`，在 Signing 中选择自己的 Team 后直接运行到设备。

### 本地构建

需要 macOS + Xcode 26（含 iOS 26 SDK 与模拟器）+ XcodeGen：

```bash
brew install xcodegen
cd ios && xcodegen generate

# 设备版（未签名）
xcodebuild -project NodeDeck.xcodeproj -scheme NodeDeck -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/device \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

# 模拟器编译 + 截图（可选 OUT_DIR 指定输出目录）
bash tools/run_screenshots.sh
```

### 演示模式与调试启动参数

- 任何节点只要「接口地址」或「访问令牌」为空，就会自动使用内置示例数据；设置里也可以打开「强制演示模式」。
- 启动参数（用于截图与调试）：`-ndDemo 1`、`-ndAutoRefresh 0`、`-ndScreen overview|sites|services|settings|detail|node`、`-ndServer <tokyo|hz>`、`-ndService <服务 id>`。

---

## 已知限制

- 仅支持 `start` / `stop` / `restart` 三类操作，不提供删除容器、修改配置等高风险动作；受保护服务一律拒绝。
- 状态为定时轮询（默认 5 秒），没有 APNs 推送；应用退到后台后不会持续刷新。
- 未签名 IPA 需要自行重签；重签后 Bundle ID 若改变，不影响功能（应用不依赖 Keychain、推送或 App Group）。

---

## 开发自测

```bash
python3 agent/selftest.py        # Agent：解析函数 / 假数据源 HTTP 往返 / 失败与锁定路径
python3 tools/make_icon.py       # 重新生成应用图标（需要 Pillow）
```
