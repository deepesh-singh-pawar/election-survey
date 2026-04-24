import pg from "pg";

const { Pool } = pg;

function buildConfig() {
  const {
    DB_HOST = "localhost",
    DB_PORT = "5432",
    DB_NAME,
    DB_USER,
    DB_PASSWORD,
  } = process.env;

  if (!DB_NAME || !DB_USER || !DB_PASSWORD) {
    throw new Error(
      "Database credentials required: set DB_NAME, DB_USER, DB_PASSWORD"
    );
  }

  return {
    host: DB_HOST,
    port: parseInt(DB_PORT, 10),
    database: DB_NAME,
    user: DB_USER,
    password: DB_PASSWORD,
  };
}

let pool;

export function getPool() {
  if (!pool) {
    pool = new Pool(buildConfig());
  }
  return pool;
}

export async function ensureTable(client) {
  await client.query(`
    CREATE TABLE IF NOT EXISTS survey_responses (
      id SERIAL PRIMARY KEY,
      name VARCHAR(255) NOT NULL,
      age INTEGER NOT NULL,
      email VARCHAR(255) NOT NULL,
      state VARCHAR(255) NOT NULL,
      city VARCHAR(255) NOT NULL,
      country VARCHAR(255) NOT NULL,
      vote VARCHAR(50) NOT NULL
        CHECK (vote IN ('BJP', 'Congress', 'Other')),
      created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
    );
  `);
  await client.query(`
    ALTER TABLE survey_responses
      ADD COLUMN IF NOT EXISTS state VARCHAR(255) NOT NULL DEFAULT '';
  `);
  await client.query(`
    ALTER TABLE survey_responses
      ADD COLUMN IF NOT EXISTS city VARCHAR(255) NOT NULL DEFAULT '';
  `);
  await client.query(`
    ALTER TABLE survey_responses
      ADD COLUMN IF NOT EXISTS country VARCHAR(255) NOT NULL DEFAULT '';
  `);
}
