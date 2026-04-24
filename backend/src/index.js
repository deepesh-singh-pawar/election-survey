import "dotenv/config";
import cors from "cors";
import express from "express";
import { ensureTable, getPool } from "./db.js";

const app = express();
const PORT = parseInt(process.env.PORT, 10) || 5000;

app.use(
  cors({
    origin: process.env.CORS_ORIGIN?.split(",") || true,
  })
);
app.use(express.json());

app.get("/api/health", (_req, res) => {
  res.json({ status: "ok" });
});

app.post("/api/surveys", async (req, res) => {
  const { name, age, email, state, city, country, vote } = req.body || {};
  const allowed = ["BJP", "Congress", "Other"];

  const str = (v) => (typeof v === "string" ? v.trim() : "");
  if (!str(name) || !str(email)) {
    return res.status(400).json({ error: "Name and email are required." });
  }
  if (!str(state) || !str(city) || !str(country)) {
    return res
      .status(400)
      .json({ error: "State, city, and country are required." });
  }

  const ageNum = Number(age);
  if (!Number.isInteger(ageNum) || ageNum < 1 || ageNum > 150) {
    return res
      .status(400)
      .json({ error: "Age must be a valid integer between 1 and 150." });
  }

  if (typeof vote !== "string" || !allowed.includes(vote)) {
    return res
      .status(400)
      .json({ error: `Vote must be one of: ${allowed.join(", ")}` });
  }

  const pool = getPool();
  const client = await pool.connect();
  try {
    await ensureTable(client);
    const result = await client.query(
      `INSERT INTO survey_responses (name, age, email, state, city, country, vote)
       VALUES ($1, $2, $3, $4, $5, $6, $7)
       RETURNING id, created_at`,
      [
        str(name),
        ageNum,
        str(email),
        str(state),
        str(city),
        str(country),
        vote,
      ]
    );
    res.status(201).json({
      id: result.rows[0].id,
      createdAt: result.rows[0].created_at,
    });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: "Failed to save response." });
  } finally {
    client.release();
  }
});

app.listen(PORT, "0.0.0.0", async () => {
  console.log(`API listening on ${PORT}`);
  try {
    const pool = getPool();
    const c = await pool.connect();
    try {
      await ensureTable(c);
    } finally {
      c.release();
    }
  } catch (e) {
    console.error("DB init error:", e.message);
  }
});
