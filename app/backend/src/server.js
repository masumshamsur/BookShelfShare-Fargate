const os = require('node:os');
const app = require('./app');
const config = require('./config');
const db = require('./db');

process.env.HOSTNAME = process.env.HOSTNAME || os.hostname();

async function start() {
  // Retry the first database connection: on a fresh deploy the app can boot
  // a little before the network path to RDS is ready.
  for (let attempt = 1; ; attempt++) {
    try {
      await db.migrate();
      break;
    } catch (err) {
      console.error(`database not ready (attempt ${attempt}): ${err.message}`);
      if (attempt >= 10) throw err;
      await new Promise((r) => setTimeout(r, 5000));
    }
  }

  app.listen(config.port, () => {
    console.log(`BookShelfShare API listening on port ${config.port}`);
  });
}

start().catch((err) => {
  console.error('failed to start:', err);
  process.exit(1); // ECS notices the stopped task and starts a new one
});
