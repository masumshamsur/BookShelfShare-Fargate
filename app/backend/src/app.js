const path = require('node:path');
const express = require('express');
const config = require('./config');
const db = require('./db');
const booksRouter = require('./routes/books');
const uploadsRouter = require('./routes/uploads');

const app = express();
app.disable('x-powered-by');
app.use(express.json({ limit: '20kb' }));

// Simple access log. ECS sends everything on stdout to CloudWatch Logs (awslogs driver).
app.use((req, res, next) => {
  const started = Date.now();
  res.on('finish', () => {
    console.log(JSON.stringify({
      time: new Date().toISOString(),
      method: req.method,
      path: req.originalUrl.split('?')[0], // full path, without the query string
      status: res.statusCode,
      ms: Date.now() - started,
    }));
  });
  next();
});

// ALB health check. Deliberately does NOT touch the database: if RDS has a hiccup,
// we do not want ECS to start replacing healthy tasks.
app.get('/api/health', (req, res) => {
  res.json({ status: 'ok, v2', instance: process.env.HOSTNAME || 'local' });
});

// Deeper check you can call by hand: is the database reachable?
app.get('/api/health/db', async (req, res) => {
  await db.query('SELECT 1');
  res.json({ database: 'ok' });
});

app.use('/api/books', booksRouter);
app.use('/api/uploads', uploadsRouter);

app.use('/api', (req, res) => res.status(404).json({ error: 'not found' }));

if (config.serveFrontend) {
  app.use(express.static(path.resolve(config.serveFrontend)));
}

// Express 5 forwards errors from async handlers here automatically.
app.use((err, req, res, next) => {
  console.error(JSON.stringify({ level: 'error', message: err.message, path: req.originalUrl.split('?')[0] }));
  if (res.headersSent) return next(err);
  res.status(err.status || 500).json({ error: err.status ? err.message : 'internal server error' });
});

module.exports = app;
