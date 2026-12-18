# Home Server & Job-Search Automation Agent

An old ASUS computer repurposed as an always-on **Kali Linux home server**, managed remotely over a **Tailscale VPN**, running a scheduled AI job-search agent that sends daily progress reports to **Telegram**.

> This folder lives inside my fork of [naumov-alex/LinkedIn-AI-Job-Applier-Ultimate](https://github.com/naumov-alex/LinkedIn-AI-Job-Applier-Ultimate), an open-source project released under the MIT License (see the `LICENSE` file at the root of this repository). The job-application agent itself is the upstream authors' work. This folder documents **my server setup, my own automation scripts, and my customizations** around it.

---

## Architecture

```
 Laptop / Phone (anywhere)
        │  Termius (SSH client)
        ▼
 ┌─────────────────────┐   Tailscale VPN   ┌────────────────────────────┐
 │  My devices         │ ◄───────────────► │  Home server (old ASUS PC) │
 └─────────────────────┘                   │  Kali Linux                │
                                           │  ├─ cron (2 runs / day)    │
                                           │  ├─ run_daily.sh           │
                                           │  └─ AI job-search agent    │
                                           └──────────────┬─────────────┘
                                                          │ Telegram Bot API
                                                          ▼
                                              Daily summaries + failure alerts
```

## What I built

- **Home server:** wiped the old operating system on a spare ASUS computer and installed Kali Linux, turning it into an always-on server.
- **Remote access:** connected the server to my MacBook and phone over a **Tailscale** VPN and manage it through the terminal using **Termius**. The server keeps a stable Tailscale address, so I can connect from any network without reconfiguring anything.
- **Scheduled automation:** `cron` runs the agent twice a day (08:30 and 20:00).
- **Wrapper script (`scripts/run_daily.sh`)** that I wrote to run the agent safely and unattended:
  - Loads secrets from a protected `.env` file (never hard-coded in the script)
  - Checks the server timezone and internet connectivity before running
  - Enforces a daily limit on the number of actions and tracks the count per day
  - Random start delay (0–20 minutes)
  - Single-instance lock (`flock`) and a 90-minute timeout
  - Log rotation at 5 MB and memory usage logging at start and end
  - Exit-code handling for timeouts and failures
- **Telegram reporting:** a Telegram bot I created sends a summary after every run (jobs found, applications sent, skipped, errors, duration) and instant alerts on failure or timeout.
- **Customization of the agent:** adjusted its configuration for headless operation and per-run / per-day limits, and replaced an interactive confirmation prompt so it can run without a person at the keyboard.

## Screenshots

**The server:** an old ASUS laptop running Kali Linux

<img src="images/home-server-laptop.jpg" alt="Old ASUS laptop running Kali Linux as a home server" width="480">

**Hardware and schedule:** server specs and the two daily cron runs

<img src="images/server-specs-and-schedule.png" alt="Server specs and cron schedule" width="640">

**Dry-run test:** the wrapper script running end to end without launching the agent

<img src="images/dry-run-log.png" alt="Dry-run log output" width="640">

## Security practices

- Secrets (`TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`) are kept in `.env` with `chmod 600`, and `.env` is excluded from version control through `.gitignore`.
- Remote administration goes through the Tailscale VPN, only from my own devices (MacBook and phone).
- Backups (`.bak`) of configuration files were taken before key modifications.
- The script supports a dry-run mode (`DRY_RUN=1`) that exercises the whole flow, including the Telegram report, without launching the agent.

## Contents of this folder

```
home-server/
├── README.md
├── images/                 # photos and screenshots
├── scripts/
│   └── run_daily.sh        # wrapper script: limits, locking, logging, Telegram reports
├── config/
│   └── .env.example        # template for secrets (placeholders only)
└── docs/
    └── crontab.txt         # schedule
```

## Setup (summary)

1. Install a Linux distribution on the server and install Tailscale on the server and on your devices.
2. Install the agent and its dependencies (see the upstream project).
3. Create a Telegram bot with BotFather and copy `config/.env.example` to `.env`, then fill in your own values and run `chmod 600 .env`.
4. Place `scripts/run_daily.sh` next to the agent and make it executable (`chmod +x`).
5. Test with: `SKIP_DELAY=1 DRY_RUN=1 ./run_daily.sh`
6. Add the lines from `docs/crontab.txt` using `crontab -e`.

## Responsible use

Automating actions on third-party platforms may be restricted by their terms of service. Review the platform's rules and use any such tool at your own risk.
