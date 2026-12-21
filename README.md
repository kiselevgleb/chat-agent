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
```

- **n8n** receives messages, masks phone numbers, calls the agent and sends the reply. It also exposes the clinic tools over MCP.
- **Hermes** runs the conversation and decides which tool to call.
- **Postgres** stores services, doctors, branches, promotions and website texts. Search is full-text with Russian and English stemming and a synonym table, no embeddings.
- **Scraper** (TypeScript, cheerio) updates the database once a day. The bot never opens the website while answering.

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
- The scraper rejects a run if it finds far fewer records than expected. Missing records are deactivated, not deleted.

## Limitations

- **No booking.** Real booking needs an integration with the clinic's practice management system. Without it the bot does not know free slots, so it gives the branch phone number instead. The booking tables and functions in `db/init` are groundwork for that integration and are not connected to the bot.
- Messages are sent to the LLM provider you choose. Only phone numbers are masked.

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
5. Open http://localhost:5678, create the owner account and add five credentials:

   | Type | Values |
   |---|---|
   | Telegram | `TELEGRAM_BOT_TOKEN` |
   | Header Auth | name `Authorization`, value `Bearer <HERMES_API_KEY>` |
   | Bearer Auth | `CLINIC_MCP_TOKEN` |
   | Postgres for the five tools in `02` | host `postgres`, database `clinic`, user `clinic_agent`, password `CLINIC_AGENT_PASSWORD`, SSL off |
   | Postgres for `Daily limit` in `01` | same, but user `clinic_app`, password `CLINIC_APP_PASSWORD` |

6. Import both files from `n8n/workflows`, select the credentials in their nodes and publish `02`, then `01`.
7. Restart Hermes so that it connects to the published tools:
   ```bash
   docker compose restart hermes
   ```

### When the tunnel address changes

Update `PUBLIC_URL`, run `docker compose up -d n8n`, then unpublish and publish workflow `01`. This registers the new address with Telegram.

Do the same after changing the bot token in the n8n credential: Telegram keeps the old address until the workflow is published again.

## Running several bots

Each bot gets its own stack: n8n, Hermes, Postgres and secrets. Copy `.env.example` to `.env.<name>`, set a unique `COMPOSE_PROJECT_NAME`, `PG_PORT` and `N8N_PORT`, and start a separate tunnel to that n8n port. Then add `--env-file .env.<name>` to every `docker compose` command:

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
