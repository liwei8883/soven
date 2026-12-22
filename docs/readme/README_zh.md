<p align="center">
  <img src="https://raw.githubusercontent.com/liwei8883/soven/main/assets/brand/soven-cover.png" alt="Soven：人人可用、开源且隐私优先的独立个人智能体">
</p>

<p align="center">
  <a href="https://github.com/liwei8883/soven/blob/main/README.md">English</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_zh.md">简体中文</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_zh-TW.md">繁體中文</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_es.md">Español</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_fr.md">Français</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_id.md">Bahasa Indonesia</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_ja.md">日本語</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_ko.md">한국어</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_ru.md">Русский</a> |
  <a href="https://github.com/liwei8883/soven/blob/main/docs/readme/README_vi.md">Tiếng Việt</a>
</p>

<p align="center">
  <a href="https://github.com/liwei8883/soven/stargazers"><img src="https://img.shields.io/github/stars/liwei8883/soven?style=flat&label=stars" alt="GitHub stars"></a>
  <img src="https://hits.sh/github.com/liwei8883/soven.svg?label=visitors&color=0a66e4" alt="Visitors">
  <a href="https://github.com/liwei8883/soven/actions/workflows/ci.yml"><img src="https://github.com/liwei8883/soven/actions/workflows/ci.yml/badge.svg?branch=main" alt="Test Suite"></a>
  <a href="https://github.com/liwei8883/soven/blob/main/LICENSE"><img src="https://img.shields.io/github/license/liwei8883/soven?label=license" alt="GPL-3.0-or-later"></a>
</p>

**Soven**（*Sovereign* + *Haven*，自主避风港）是一个开源、隐私优先、人人可用的独立个人智能体。它运行在你自己的设备上，模型与工具完全由你选择，支持自由接入个人自定义 MCP 服务与可配置安全护栏，在执行不可撤销的操作前停下来向你确认。

整套系统都在同一个仓库中以 **GPL-3.0-or-later** 开源：Python 运行时（`soven`）、移动优先网页控制台（`web/`）、桌面端（`harness/`）、手机端（`android/`）以及可自建的中继服务（`cloud/`）。Soven 基于开源项目 [nanoMuse](https://github.com/nano-muse/nanoMuse) 独立演进而来。

## 核心能力

<table>
  <tr>
    <td width="50%" valign="top"><b>个人自定义 MCP 连接。</b><br>支持 stdio、SSE 与 Streamable HTTP 三种协议；自定义 HTTP Headers 自动加密存入本地 Vault（<code>{{vault:NAME}}</code>），支持非持久化连通测试、在线重连、工具列表展开查看与 <code>mcpServers</code> JSON 导入。</td>
    <td width="50%" valign="top"><b>Sentinel 审批门控与通用声明式护栏。</b><br>支持多档本地安全级别与操作确认，同时提供可选的 <code>[[guardrails.rules]]</code> 声明式校验规则、串行动作锁与 SQLite 幂等防重存储。</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><b>本地工具与图像预处理。</b><br>内置 Shell、浏览器、文件读写、Skills、本地图片预处理工具（<code>image_enhance</code>：自动纠偏/旋转/裁剪/放大/锐化），以及面向无 API 软件的屏幕操作 <i>Hands</i>。</td>
    <td width="50%" valign="top"><b>多端协同与后台持续执行。</b><br>通过自建中继在手机、电脑与服务器之间协作派发任务，支持定时目标、例行任务与晨报推送。</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><b>透明可读的人格与记忆文档。</b><br>智能体的人设、记忆与规则都以纯 Markdown 文件（<code>SOUL.md</code>、<code>USER.md</code>、<code>MEMORY.md</code>、<code>IDENTITY.md</code>、<code>AGENTS.md</code>）存放在本地 <code>~/.soven</code>，随时可读可改。</td>
    <td width="50%" valign="top"><b>自由自带模型与聊天渠道。</b><br>兼容 31+ 主流模型服务商（DeepSeek、百炼、OpenAI、Anthropic、Gemini、OpenRouter、本地 Ollama/vLLM 等），支持接入飞书、钉钉、企业微信与 Telegram。</td>
  </tr>
</table>

## 快速开始

### Python 运行时与网页控制台

```bash
git clone https://github.com/liwei8883/soven.git
cd soven
uv venv && uv pip install --python .venv/bin/python -e ".[dev]"

# 启动常驻网页控制台（默认 http://127.0.0.1:8787）
.venv/bin/soven serve

# 或直接在终端对话
.venv/bin/soven chat
```

配置文件位于 `~/.soven/config.toml`（参考模板：[config/config.example.toml](../../config/config.example.toml)）。所有密钥仅存放在本地加密 Vault 中，通过 `{{vault:NAME}}` 引用。

### 自建中继 / Docker 部署

```bash
# 在本地或自己的 VPS 上部署中继
bash scripts/self-host.sh --local

# 或使用 Docker 运行网页控制台
docker compose up -d app
```

更多说明见 [自建部署](../zh/self-hosting.md)、[配置参考](../zh/configuration.md) 与 [架构设计](../zh/architecture.md)。

## 仓库结构

```text
soven/                  Python 运行时：智能体循环、Sentinel、护栏、工具、MCP、Hands、Web 服务
web/                    网页控制台（Vite + React），构建产物输出至 soven/server/static/
cloud/                  Soven Cloud 中继服务（FastAPI + SQLite）与管理台
harness/dsh-soven/      桌面端 DeepSeek Harness 插件
harness/desktop/        桌面端 Electron 壳与运行时打包
android/                Android 与 iOS 客户端（基于 OpenMinis）
docs/                   中英文文档
scripts/                自建部署、打包、人格文档导入与移动端换标脚本
tests/                  Python 运行时 pytest 测试集
```

## 参与贡献

欢迎提交 Issue 或 Pull Request：请先阅读 [CONTRIBUTING-zh.md](../../CONTRIBUTING-zh.md) 与 [AGENTS.md](../../AGENTS.md)。

## 维护者

<table>
  <tr>
    <td align="center"><a href="https://github.com/liwei8883"><img src="https://avatars.githubusercontent.com/liwei8883?s=80" width="80" height="80" alt="liwei8883"><br><strong>liwei8883</strong></a></td>
  </tr>
</table>

## 社区贡献者

<!-- contributors:start -->
<p>
<a href="https://github.com/lgy0404"><img src="https://avatars.githubusercontent.com/u/63797388?v=4&s=48" width="48" height="48" alt="lgy0404"></a>
<a href="https://github.com/Yicheng-Mark"><img src="https://avatars.githubusercontent.com/u/250364610?v=4&s=48" width="48" height="48" alt="Yicheng-Mark"></a>
<a href="https://github.com/cutey-none"><img src="https://avatars.githubusercontent.com/u/47075002?v=4&s=48" width="48" height="48" alt="cutey-none"></a>
<a href="https://github.com/blap"><img src="https://avatars.githubusercontent.com/u/913963?v=4&s=48" width="48" height="48" alt="blap"></a>
<a href="https://github.com/Longfellow1"><img src="https://avatars.githubusercontent.com/u/53395614?v=4&s=48" width="48" height="48" alt="Longfellow1"></a>
</p>
<!-- contributors:end -->

## 上游致谢

Soven 基于以下优秀开源项目构建并在此致谢（完整版权与许可条款见 [NOTICE](../../NOTICE) 与 [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md)）：

- [nanoMuse](https://github.com/nano-muse/nanoMuse)（GPL-3.0-or-later，[arXiv:2610.08699](https://arxiv.org/abs/2610.08699)）：Soven 的上游个人智能体代码库。
- [OpenMinis](https://github.com/OpenMinis/OpenMinis)（GPL-3.0）：手机端所基于的端侧智能体框架，配合 [proot](https://github.com/nano-muse/proot) 与 [Alpine Linux](https://alpinelinux.org/)。
- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)：桌面端插件底座。
- [UI-TARS-desktop](https://github.com/bytedance/UI-TARS-desktop)、[Mika](https://github.com/wangzan101/Mika)（Apache-2.0）与 [Remodex](https://github.com/emanueledipietro/remodex)（Apache-2.0）。

## 免责声明

Soven 是一个独立维护的开源项目，与 nanoMuse 原作者及 Meta Platforms, Inc. 无隶属或背书关系。

## 许可证

采用 [GPL-3.0-or-later](../../LICENSE) 开源协议，版权与修改记录见 [NOTICE](../../NOTICE)。

<p align="center">
  <em>Soven · 属于每个人的自主个人智能体</em><br><br>
  <img src="https://hits.sh/github.com/liwei8883/soven.svg?label=visitors&color=0a66e4" alt="Visitors">
</p>
