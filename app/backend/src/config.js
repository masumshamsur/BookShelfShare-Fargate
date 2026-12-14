// All settings come from environment variables.
// On AWS they come from the ECS task definition (terraform/modules/app/ecs.tf):
//   - "environment" for normal values (DB_HOST, COVERS_BUCKET, ...)
//   - "secrets" for DB_USER / DB_PASSWORD, which ECS reads from Secrets Manager at task start
// Locally they come from docker-compose.yml or app/backend/.env (copy .env.example).

const config = {
  port: Number(process.env.PORT || 3000),
  region: process.env.AWS_REGION || 'us-east-1',

  db: {
    host: process.env.DB_HOST || 'localhost',
    port: Number(process.env.DB_PORT || 5432),
    name: process.env.DB_NAME || 'bookshelf',
    // The app never calls Secrets Manager itself: on AWS, ECS injects these two values.
    user: process.env.DB_USER || '',
    password: process.env.DB_PASSWORD || '',
    ssl: process.env.DB_SSL !== 'false',
    caPath: process.env.DB_CA_PATH || '',
  },

  coversBucket: process.env.COVERS_BUCKET || '',

  // Local development only: serve the frontend from the same server.
  serveFrontend: process.env.SERVE_FRONTEND || '',
};

module.exports = config;
