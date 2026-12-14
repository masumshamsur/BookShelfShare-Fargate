const fs = require('node:fs');
const { Pool } = require('pg');
const config = require('./config');

let pool;

// Where do the database credentials come from?
//  - On AWS: ECS reads them from Secrets Manager when the task starts and passes them in
//    as the DB_USER / DB_PASSWORD environment variables (the "secrets" block of the task
//    definition). ECS does this with the task EXECUTION role, so the app itself needs
//    no Secrets Manager permission and no AWS SDK call for it.
//  - Locally: DB_USER / DB_PASSWORD from docker-compose.yml or .env
function getCredentials() {
  return { user: config.db.user, password: config.db.password };
}

function sslOptions() {
  if (!config.db.ssl) return false;
  if (config.db.caPath) {
    // Verify the server certificate against the RDS certificate bundle.
    return { ca: fs.readFileSync(config.db.caPath, 'utf8'), rejectUnauthorized: true };
  }
  return { rejectUnauthorized: false }; // encrypted, but certificate not verified
}

async function getPool() {
  if (pool) return pool;
  const { user, password } = getCredentials();
  pool = new Pool({
    host: config.db.host,
    port: config.db.port,
    database: config.db.name,
    user,
    password,
    ssl: sslOptions(),
    max: 10,
    idleTimeoutMillis: 30000,
  });
  return pool;
}

// Postgres error 28P01 = wrong password. RDS rotates the managed password (every 7 days
// by default), but ECS only injects it when a task STARTS. Exiting makes ECS start a
// fresh task, which picks up the new password. Self-healing instead of a 500 forever.
function exitIfPasswordRotated(err) {
  if (err && err.code === '28P01') {
    console.error(JSON.stringify({ level: 'fatal', message: 'database password rejected (rotated?), exiting so ECS starts a fresh task' }));
    process.exit(1);
  }
}

async function query(text, params) {
  const p = await getPool();
  try {
    return await p.query(text, params);
  } catch (err) {
    exitIfPasswordRotated(err);
    throw err;
  }
}

// Creates the tables on first start. Two tasks may start at the same moment,
// so a Postgres advisory lock makes sure only one of them runs this at a time.
async function migrate() {
  const p = await getPool();
  const client = await p.connect();
  try {
    await client.query('SELECT pg_advisory_lock(424242)');
    await client.query(`
      CREATE TABLE IF NOT EXISTS books (
        id          SERIAL PRIMARY KEY,
        title       TEXT NOT NULL,
        author      TEXT NOT NULL,
        owner_name  TEXT NOT NULL,
        description TEXT,
        cover_key   TEXT,
        status      TEXT NOT NULL DEFAULT 'available',
        created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
      );

      CREATE TABLE IF NOT EXISTS borrow_requests (
        id            SERIAL PRIMARY KEY,
        book_id       INTEGER NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        borrower_name TEXT NOT NULL,
        message       TEXT,
        status        TEXT NOT NULL DEFAULT 'pending',
        created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
      );

      CREATE INDEX IF NOT EXISTS idx_requests_book ON borrow_requests(book_id);
    `);
  } finally {
    await client.query('SELECT pg_advisory_unlock(424242)');
    client.release();
  }
}

module.exports = { query, migrate, getPool };
