<p align="center">
  <img src="https://raw.githubusercontent.com/liwei8883/soven/main/assets/brand/soven-cover.png" alt="Soven: an open-source, privacy-first personal agent for every device you own">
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

**Soven** (*Sovereign* + *Haven*) is an open-source, privacy-first personal AI agent built for everyone. It runs on your own devices with the model and tools you choose, connects to your personal MCP servers, enforces configurable safety guardrails, and stops to ask before irreversible actions.

Everything lives in one repository under **GPL-3.0-or-later**: the Python runtime (`soven`), the mobile-first web console (`web/`), the desktop app (`harness/`), the phone apps (`android/`), and the self-hostable relay (`cloud/`). Soven is an independent fork evolved from [nanoMuse](https://github.com/nano-muse/nanoMuse).

## What Soven does

<table>
  <tr>
    <td width="50%" valign="top"><b>Personal custom MCP connections.</b><br>Connect stdio, SSE, or Streamable HTTP MCP servers with encrypted custom HTTP headers (stored via <code>{{vault:NAME}}</code>), non-persistent connection probing, live reconnect, expandable tool inspection, and <code>mcpServers</code> JSON import.</td>
    <td width="50%" valign="top"><b>Sentinel gate &amp; declarative guardrails.</b><br>Stops before irreversible actions with configurable safety levels, plus optional user-defined <code>[[guardrails.rules]]</code>, serial execution locks, and SQLite idempotency tracking.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><b>Local tools &amp; media preprocessing.</b><br>Linux shell, browser automation, file tools, skills, local image preprocessing (<code>image_enhance</code>), and screen-based <i>Hands</i> for apps without an API.</td>
    <td width="50%" valign="top"><b>Cross-device reach &amp; background work.</b><br>Send tasks across your phone, desktop, and server via a self-hosted relay; run scheduled goals, routines, and morning feeds while the app is closed.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><b>Readable memory &amp; persona docs.</b><br>Who the agent is, what it remembers, and how it behaves live in plain Markdown files (<code>SOUL.md</code>, <code>USER.md</code>, <code>MEMORY.md</code>, <code>IDENTITY.md</code>, <code>AGENTS.md</code>) under <code>~/.soven</code>.</td>
    <td width="50%" valign="top"><b>Bring your own model.</b><br>Works with 31+ model providers (OpenAI, Anthropic, Gemini, DeepSeek, Bailian, OpenRouter, local Ollama/vLLM, and more), chat channels (Feishu, DingTalk, WeCom, Telegram), or your own relay.</td>
  </tr>
</table>

## Quickstart

### Python runtime & Web console

```bash
git clone https://github.com/liwei8883/soven.git
cd soven
uv venv && uv pip install --python .venv/bin/python -e ".[dev]"

# Start the always-on web console (default http://127.0.0.1:8787)
.venv/bin/soven serve

# Or chat directly in the terminal
.venv/bin/soven chat
```

Configuration lives in `~/.soven/config.toml` (template: [config/config.example.toml](config/config.example.toml)). Secrets stay in the encrypted local Vault and are referenced as `{{vault:NAME}}`.

### Self-hosted Docker / Relay

```bash
# Self-host your own relay locally or on a VPS
bash scripts/self-host.sh --local

# Or run the web console container
docker compose up -d app
```

See [docs/self-hosting.md](docs/self-hosting.md), [docs/configuration.md](docs/configuration.md), and [docs/architecture.md](docs/architecture.md) for full details.

## Repository layout

```text
soven/                  Python runtime: agent loop, Sentinel, guardrails, tools, MCP, hands, web server
web/                    Web console (Vite + React); builds into soven/server/static/
cloud/                  Soven Cloud relay (FastAPI + SQLite) and admin console
harness/dsh-soven/      Desktop plugin for DeepSeek Harness
harness/desktop/        Electron shell bundling the desktop app and runtime
android/                Android and iOS apps (built on OpenMinis)
docs/                   Documentation in English and Chinese
scripts/                Self-hosting, packaging, persona-doc import, and rebrand scripts
tests/                  Pytest suite for the Python runtime
```

## Contributing

Issues and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md).

## Maintainers

<table>
  <tr>
    <td align="center"><a href="https://github.com/liwei8883"><img src="https://avatars.githubusercontent.com/liwei8883?s=80" width="80" height="80" alt="liwei8883"><br><strong>liwei8883</strong></a></td>
  </tr>
</table>

## Community Contributors

<!-- contributors:start -->
<p>
<a href="https://github.com/lgy0404"><img src="https://avatars.githubusercontent.com/u/63797388?v=4&s=48" width="48" height="48" alt="lgy0404"></a>
<a href="https://github.com/Yicheng-Mark"><img src="https://avatars.githubusercontent.com/u/250364610?v=4&s=48" width="48" height="48" alt="Yicheng-Mark"></a>
<a href="https://github.com/cutey-none"><img src="https://avatars.githubusercontent.com/u/47075002?v=4&s=48" width="48" height="48" alt="cutey-none"></a>
<a href="https://github.com/blap"><img src="https://avatars.githubusercontent.com/u/913963?v=4&s=48" width="48" height="48" alt="blap"></a>
<a href="https://github.com/Longfellow1"><img src="https://avatars.githubusercontent.com/u/53395614?v=4&s=48" width="48" height="48" alt="Longfellow1"></a>
</p>
<!-- contributors:end -->

## Upstream Attribution & Acknowledgements

Soven is derived from and grateful to these open-source projects (see [NOTICE](NOTICE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for full copyright and licence terms):

- [nanoMuse](https://github.com/nano-muse/nanoMuse) (GPL-3.0-or-later, [arXiv:2610.08699](https://arxiv.org/abs/2610.08699)): the upstream personal agent codebase Soven is forked from.
- [OpenMinis](https://github.com/OpenMinis/OpenMinis) (GPL-3.0): the on-device agent the phone app is built on, with [proot](https://github.com/nano-muse/proot) and [Alpine Linux](https://alpinelinux.org/).
- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness): the agent harness powering the desktop plugin.
- [UI-TARS-desktop](https://github.com/bytedance/UI-TARS-desktop), [Mika](https://github.com/wangzan101/Mika) (Apache-2.0), and [Remodex](https://github.com/emanueledipietro/remodex) (Apache-2.0).

## Disclaimer

Soven is an independent open-source project and is not affiliated with or endorsed by the nanoMuse authors or Meta Platforms, Inc.

## License

[GPL-3.0-or-later](LICENSE). See [NOTICE](NOTICE) for copyright and modification history.

<p align="center">
  <em>Soven · Sovereign Haven for Your Personal Agent</em><br><br>
  <img src="https://hits.sh/github.com/liwei8883/soven.svg?label=visitors&color=0a66e4" alt="Visitors">
</p>
