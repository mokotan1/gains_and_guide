# Records Worker database

Use a dedicated PostgreSQL 17 records database. The records Worker calls the existing SQL functions inside each request transaction.

1. On a fresh database, run `bootstrap.sql` as the administrator with `psql -v ON_ERROR_STOP=1`. Set separate credentials for `records_auth` and `records_worker` through your database provider or interactive `psql` using `\password`.
2. Start GoTrue with `records_auth` in its database URL and wait for it to create `auth.users` and report healthy.
3. Run [claims.sql](../local/claims.sql) as the database administrator, then run the three [records migrations](../supabase/migrations) in filename order with `ON_ERROR_STOP=1`.
4. Configure the Worker’s `RECORDS_DB` Hyperdrive binding with `records_worker` as the origin login. Disable Hyperdrive query caching for this binding so version checks and reads always observe the database state.

`records_worker` switches to `authenticated` within the transaction. The Worker passes the verified user UUID to `auth.uid()` using transaction-local settings. PostgreSQL applies the existing row-level security policies, conflict checks, and replay receipts. The Worker uses the original `{ "p_input": … }` request and response shapes.

## Staging identity service

[auth-compose.yaml](auth-compose.yaml) pins the same GoTrue image as the disposable test stack. Set `GG_API_ORIGIN` and `GG_WEB_ORIGIN` to HTTPS origins without a trailing slash. Supply `GG_AUTH_DATABASE_URL`, `GG_AUTH_SIGNING_KEY` and the SMTP settings through the staging host's secret manager. Never use the competition signing key here. The database connection must use TLS and the dedicated `records_auth` login. Use a separate database for each environment.

Bind the reverse proxy to the local service on port 9999. Restrict ingress to the Worker through a private connection or authenticated proxy, exclude authorization headers, credentials and callback queries from logs, and configure rate limits for signups and recovery. Configure `GG_RECORDS_AUTH_URL` as the TLS origin of that proxy. The public callback is `GG_API_ORIGIN/auth/v1/callback`. Configure the selected social providers there before enabling them. Keep email confirmation on and test redirects for confirmation and recovery. The proxy must never expose admin endpoints directly.

The [CI overlay](test-compose.yaml) is only for the temporary database in [compose.yaml](../compose.yaml). It opens a loopback database port for Miniflare, with randomized credentials and synthetic accounts. Do not apply that overlay to staging.
