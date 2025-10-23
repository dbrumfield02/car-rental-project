// server.js
require('dotenv').config();
const express = require('express');
const cors = require('cors');
const mysql = require('mysql2/promise');

const app = express();
app.use(cors());
app.use(express.json());

// ---- MySQL connection pool ----
const pool = mysql.createPool({
  host: process.env.DB_HOST || 'localhost',
  user: process.env.DB_USER || 'root',
  password: process.env.DB_PASS || '',
  database: process.env.DB_NAME || 'car_rental',
  port: Number(process.env.DB_PORT) || 3306,   // IMPORTANT: we set this in .env = 3307
  waitForConnections: true,
  connectionLimit: 10
});

// ---- Health check ----
app.get('/api/health', async (_req, res) => {
  try {
    const [rows] = await pool.query('SELECT 1 AS ok');
    res.json({ ok: rows[0].ok === 1 });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

/* =========================
   CUSTOMERS
   ========================= */
app.post('/api/customers', async (req, res) => {
  try {
    const {
      first_name, last_name, user_name, email, phone,
      address_line1, address_line2, city, state_code, country_code,
      region, postal_code, zip_code, drivers_license_no, birth_date
    } = req.body;

    const sql = `
      INSERT INTO customer
      (first_name, last_name, user_name, email, phone,
       address_line1, address_line2, city, state_code, country_code,
       region, postal_code, zip_code, drivers_license_no, birth_date, is_customer)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,TRUE)
    `;
    const [result] = await pool.execute(sql, [
      first_name, last_name, user_name, email, phone,
      address_line1 || '', address_line2 || null, city, state_code || null, country_code,
      region, postal_code || null, zip_code || null, drivers_license_no || null, birth_date || null
    ]);

    res.status(201).json({ customer_id: result.insertId, message: 'Customer created' });
  } catch (e) {
    res.status(400).json({ error: e.message });
  }
});

/* =========================
   VEHICLES (Search)
   ========================= */
// Example: GET /api/vehicles?type=SUV&maxRate=70&make=Honda&status=AVAILABLE
app.get('/api/vehicles', async (req, res) => {
  try {
    const { type, make, model, status = 'AVAILABLE', maxRate, location } = req.query;
    const where = ['1=1'];
    const params = [];

    if (status)   { where.push('v.status = ?'); params.push(status); }
    if (type)     { where.push('v.vehicle_type = ?'); params.push(type); }
    if (make)     { where.push('v.make = ?'); params.push(make); }
    if (model)    { where.push('v.model = ?'); params.push(model); }
    if (location) { where.push('v.location_code = ?'); params.push(location); }
    if (maxRate)  { where.push('v.daily_rate <= ?'); params.push(Number(maxRate)); }

    const sql = `
      SELECT v.vehicle_id, v.make, v.model, v.model_year, v.daily_rate, v.color,
             v.vehicle_type, v.transmission, v.seats, v.location_code, v.status
      FROM vehicle v
      WHERE ${where.join(' AND ')}
      ORDER BY v.daily_rate, v.model_year DESC
      LIMIT 200
    `;
    const [rows] = await pool.query(sql, params);
    res.json(rows);
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

/* =========================
   RENTALS
   ========================= */
app.post('/api/rentals', async (req, res) => {
  const conn = await pool.getConnection();
  try {
    const {
      customer_id, vehicle_id, start_datetime, end_datetime,
      pickup_location, dropoff_location, agreement_no
    } = req.body;

    await conn.beginTransaction();

    // 1) Insert agreement
    const [ra] = await conn.execute(
      `INSERT INTO rental_agreement
       (customer_id, agreement_no, start_datetime, end_datetime, pickup_location, dropoff_location, status)
       VALUES (?,?,?,?,?,?, 'ACTIVE')`,
      [customer_id, agreement_no, start_datetime, end_datetime, pickup_location, dropoff_location]
    );
    const rental_id = ra.insertId;

    // 2) Get vehicle rate & lock row
    const [[veh]] = await conn.query(
      `SELECT daily_rate, status FROM vehicle WHERE vehicle_id=? FOR UPDATE`,
      [vehicle_id]
    );
    if (!veh) throw new Error('Vehicle not found');
    if (veh.status !== 'AVAILABLE') throw new Error('Vehicle not available');

    // 3) Days (min 1)
    const days = Math.max(
      1,
      Math.ceil((new Date(end_datetime) - new Date(start_datetime)) / (1000*60*60*24))
    );

    await conn.execute(
      `INSERT INTO rental_agreement_item (rental_id, vehicle_id, daily_rate, planned_days)
       VALUES (?,?,?,?)`,
      [rental_id, vehicle_id, veh.daily_rate, days]
    );

    // 4) Totals
    await conn.execute(
      `UPDATE rental_agreement ra
       JOIN (SELECT rental_id, SUM(planned_amount) base
             FROM rental_agreement_item WHERE rental_id=? GROUP BY rental_id) x
         ON ra.rental_id = x.rental_id
       SET ra.base_amount = x.base,
           ra.tax_amount  = ROUND(x.base * 0.08, 2),
           ra.fee_amount  = 15.00,
           ra.total_amount= ROUND(x.base * 1.08, 2) + 15.00`,
      [rental_id]
    );

    // 5) Mark vehicle as RENTED
    await conn.execute(`UPDATE vehicle SET status='RENTED' WHERE vehicle_id=?`, [vehicle_id]);

    await conn.commit();
    res.status(201).json({ rental_id });
  } catch (e) {
    await conn.rollback();
    res.status(400).json({ error: e.message });
  } finally {
    conn.release();
  }
});

/* =========================
   REPORTS
   ========================= */
app.get('/api/reports/daily-revenue', async (_req, res) => {
  try {
    const [rows] = await pool.query(`
      SELECT DATE(start_datetime) AS rental_date,
             SUM(total_amount)    AS total_revenue,
             COUNT(*)             AS agreements
      FROM rental_agreement
      WHERE status IN ('ACTIVE','CLOSED')
      GROUP BY DATE(start_datetime)
      ORDER BY rental_date DESC
      LIMIT 365
    `);
    res.json(rows);
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

const PORT = Number(process.env.PORT) || 3001;
app.listen(PORT, () => console.log('API listening on port ' + PORT));
