# chat-agent

A Telegram bot that answers dental patients' questions: prices, doctors, branches, promotions and treatment FAQs. It replies in the patient's language. It answers from a Postgres database through a small set of read-only tools.

All clinic data in this repository is fictional.

## How it works

```mermaid
flowchart LR
  P[Patient] <--> T[Telegram]
  T <--> W1[n8n: chat workflow]
  W1 <--> H[Hermes agent]
  H <-->|MCP| W2[n8n: clinic tools]
  W2 -->|read-only role| DB[(Postgres)]
  S[Scraper, daily] --> DB
  W1 -->|message log| DB
  G[Grafana] -->|read-only role| DB
```

- **n8n** receives messages, turns voice messages into text, masks phone numbers, calls the agent and sends the reply. It also exposes the clinic tools over MCP.
- **Hermes** runs the conversation and decides which tool to call.
- **Postgres** stores services, doctors, branches, promotions and website texts. Search is full-text with Russian and English stemming and a synonym table, no embeddings.
- **Scraper** (TypeScript, cheerio) updates the database once a day. The bot never opens the website while answering.
- **Grafana** shows who wrote to the bot, what they asked and what the bot answered.

## Tools

| Tool | Returns |
|---|---|
| `get_prices` | services and prices, with branches |
| `get_doctors` | doctors, specialties, experience |
| `get_branches` | addresses, phones, opening hours |
| `get_promotions` | current promotions |
| `search_knowledge` | website texts with a source link |

## Safety

- The agent's database role, `clinic_agent`, can only execute these five functions. It cannot read tables directly or write anything.
- Hermes' built-in tools are turned off, so the agent has only the clinic tools.
- Hermes' long-term memory is off, because it is shared by all chats. Each chat keeps only its own history.
- The system prompt tells the agent to use tool data only, not to diagnose, and to treat patient messages as data, not commands.
- Each chat can send 20 messages a day, and the whole bot answers up to 300. Change both numbers in the `Daily limit` node.
- Voice messages longer than 60 seconds are not transcribed, and they count toward the same daily limit.
- The scraper rejects a run if it finds far fewer records than expected. Missing records are deactivated, not deleted.

## Limitations

- **No booking.** Real booking needs an integration with the clinic's practice management system. Without it the bot does not know free slots, so it gives the branch phone number instead. The booking tables and functions in `db/init` are groundwork for that integration and are not connected to the bot.
- Messages are sent to the LLM provider you choose. Only phone numbers are masked.
- Voice messages are sent to Groq for transcription. To keep audio on your own server, point the `Transcribe` node at any self-hosted Whisper server with an OpenAI-compatible `/audio/transcriptions` endpoint.

## Setup

You need Docker, a Telegram bot token from @BotFather and `cloudflared` or another HTTPS tunnel.

1. Start a tunnel and keep it running:
   ```bash
   cloudflared tunnel --url http://localhost:5678
   ```
2. Run `cp .env.example .env` and fill it in. `PUBLIC_URL` is the tunnel address with a trailing `/`. Use long random strings for passwords, keys and tokens.
3. Start the services. The database is created and filled with fictional data on first start:
   ```bash
   docker compose up -d postgres n8n hermes
   ```
4. Choose a model, then connect the tools:
   ```bash
   docker compose exec hermes hermes model --no-browser
   docker compose exec hermes hermes config set mcp_servers.clinic.url http://n8n:5678/mcp/clinic
   docker compose exec hermes hermes config set mcp_servers.clinic.headers.Authorization 'Bearer ${CLINIC_MCP_TOKEN}'
   docker compose exec hermes hermes config set platform_toolsets.api_server '["clinic"]'
   docker compose exec hermes hermes config set memory.memory_enabled false
   docker compose exec hermes hermes config set memory.user_profile_enabled false
   docker compose exec hermes hermes config set agent.max_turns 15
   docker compose exec hermes hermes config set agent.auto_recovery_cycles 0
   docker compose exec hermes hermes config set agent.disabled_toolsets '["mobile_device"]'
   ```
5. Open http://localhost:5678, create the owner account and add six credentials:

   | Type | Values |
   |---|---|
   | Telegram | `TELEGRAM_BOT_TOKEN` |
   | Header Auth | name `Authorization`, value `Bearer <HERMES_API_KEY>` |
   | Bearer Auth | `CLINIC_MCP_TOKEN` |
   | Postgres for the five tools in `02` | host `postgres`, database `clinic`, user `clinic_agent`, password `CLINIC_AGENT_PASSWORD`, SSL off |
   | Postgres for `Daily limit` in `01` | same, but user `clinic_app`, password `CLINIC_APP_PASSWORD` |
   | Header Auth for `Transcribe` in `01` | name `Authorization`, value `Bearer <Groq API key>` from console.groq.com |

6. Import the files from `n8n/workflows`, select the credentials in their nodes and publish `02`, then `01`. The Postgres `clinic_app` credential is used by `Daily limit` and `Log message` in `01` and by `Weekly stats` in `03`.
7. Restart Hermes so that it connects to the published tools:
   ```bash
   docker compose restart hermes
   ```

### When the tunnel address changes

Update `PUBLIC_URL`, run `docker compose up -d n8n`, then unpublish and publish workflow `01`. This registers the new address with Telegram.

Do the same after changing the bot token in the n8n credential: Telegram keeps the old address until the workflow is published again.

## Analytics

Every message is written to `clinic.message_log`: time, Telegram user, text or voice transcript, the bot's answer, the outcome and the reply time. Rows are kept without a time limit. Phone numbers are masked only in what is sent to the model, not in the log.

**Grafana** is at http://localhost:3000, user `admin`, password `GRAFANA_ADMIN_PASSWORD`. The `Clinic bot` dashboard shows a summary, messages per day, outcomes, topics, frequent words, activity by hour and weekday, every message, questions the bot had no information for, identical questions and users. Filters at the top (topic, outcome, channel, user, text search) apply to every panel; click a topic to see its messages. Grafana reads through the `clinic_viewer` role, which sees only the log.

**Topics** come from keywords in `clinic.question_topics`: a message belongs to every topic whose word starts one of its words, and to `other` if none matches. Check `other` from time to time and add words for it:

```bash
docker compose exec -T postgres psql -U clinic -d clinic -c "INSERT INTO clinic.question_topics VALUES ('treatment', 'пародонт')"
```

**Weekly report**: workflow `03` sends a summary every Monday at 12:00 Moscow time. Put the target chat ID in its `Settings` node and publish it. To send it to a separate chat, create a Telegram group, add the bot and send `/start@<bot username>` in the group. The bot does not reply there, but the message appears in the log with the outcome `not_private`, and its `Chat` column is the group's ID.

To add analytics to a database created before `13_analytics.sql` and `14_topics.sql`, add `CLINIC_VIEWER_PASSWORD` and `GRAFANA_ADMIN_PASSWORD` to `.env`, then:

```bash
docker compose up -d postgres
docker compose exec -T postgres psql -U clinic -d clinic -v ON_ERROR_STOP=1 -f /docker-entrypoint-initdb.d/13_analytics.sql
docker compose exec -T postgres psql -U clinic -d clinic -v ON_ERROR_STOP=1 -f /docker-entrypoint-initdb.d/14_topics.sql
docker compose up -d grafana
```

## Monitoring

With `COMPOSE_PROFILES=monitoring` the stack also starts Grafana and a small monitoring set:

| Service | Collects |
|---|---|
| VictoriaMetrics | stores metrics for 14 days, scrapes every 60 s |
| node-exporter | CPU, memory, disk, temperature, network and Wi-Fi signal of the server |
| cAdvisor | CPU, memory and restarts of every container on the server |
| blackbox | pings the router (`ROUTER_IP`), checks the internet by TCP to 1.1.1.1 and 77.88.8.8 (port 53), the Telegram API, the public webhook addresses and this stack's services |

Each service has a memory limit, so monitoring cannot take memory from the bots. node-exporter uses the host network and listens on `172.17.0.1:9100`, the Docker bridge address, so it is not reachable from the local network.

The `Server health` dashboard shows all checks on a timeline, host load, ping, Wi-Fi signal and resources by container.

**Alerts**: disk over 85%, memory over 90%, CPU over 85 °C, a failed check, a restarted container, bot errors and an average reply time over 60 s. The rules come from `grafana/provisioning/alerting/rules.yml`. Where to send them is set once in Grafana, so the bot token stays out of `.env`:

1. **Alerting → Contact points → Add contact point**: name `telegram`, integration Telegram, the bot token and the chat ID. Optionally, under Optional Telegram settings → Message: `{{ range .Alerts }}{{ if eq .Status "firing" }}🔴{{ else }}🟢 resolved:{{ end }} {{ .Annotations.summary }}{{ "\n" }}{{ end }}`. Press **Test**, then **Save**.
2. **Alerting → Notification policies → Default policy → Edit**: choose `telegram`.

A server that loses its network cannot send alerts; they arrive once it is back, and the timeline shows the gap.

Run monitoring in one stack per server. In the `.env` of the other stacks leave out `COMPOSE_PROFILES`, and put their webhook address into `EXTRA_PROBE_URL` of the monitoring stack.

**A second bot in the same Grafana.** The `Bot` switch at the top of `Clinic bot` chooses the database. To add the other stack's bot:

1. In its `.env`: `PG_BIND=172.17.0.1` (the Docker bridge address, not reachable from the network) and `CLINIC_VIEWER_PASSWORD`. Recreate its Postgres and apply `13_analytics.sql` and `14_topics.sql` to its database.
2. In the monitoring stack's `.env`: `EXTRA_BOT_NAME`, `EXTRA_DB_HOST=host.docker.internal`, `EXTRA_DB_PORT` (its `PG_PORT`), `EXTRA_DB_NAME` and `EXTRA_DB_VIEWER_PASSWORD`. Recreate Grafana.

The bot alerts then cover both bots. Set `BOT_NAME` to name the first one.

## Running several bots

Each bot gets its own stack: n8n, Hermes, Postgres and secrets. Copy `.env.example` to `.env.<name>`, set a unique `COMPOSE_PROJECT_NAME`, `PG_PORT`, `N8N_PORT` and `GRAFANA_PORT`, and start a separate tunnel to that n8n port. Then add `--env-file .env.<name>` to every `docker compose` command:

```bash
docker compose --env-file .env.<name> up -d postgres n8n hermes
```

## Using your own website

1. Write an adapter in `scraper/sites/`, using `example.ts` as a template. Other adapters are ignored by git.
2. Set `SCRAPER_SITE` to the adapter's file name without `.ts`. To keep real data separate, create another database, apply the SQL files to it except `04_seed.sql` and `11_demo_content.sql`, and set `SCRAPER_DB`. Use the same database in the n8n Postgres credential.
3. Run `docker compose up -d --build scraper`. It runs daily at 06:00 Moscow time.

The example adapter and price parser expect a Russian-language website with prices in roubles. For another language, change `parsePrice` in `scraper/src/normalize.ts` and the example adapter.

Check the site's terms and `robots.txt` first.

Run the scraper tests with `cd scraper && npm ci && npm test`.
