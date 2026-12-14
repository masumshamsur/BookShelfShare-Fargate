const express = require('express');
const db = require('../db');
const { validateBook, validateRequest, parseId } = require('../validation');

const router = express.Router();

// GET /api/books?search=dune
router.get('/', async (req, res) => {
  const search = typeof req.query.search === 'string' ? req.query.search.trim() : '';
  const params = [];
  let where = '';
  if (search) {
    params.push(`%${search}%`);
    where = 'WHERE b.title ILIKE $1 OR b.author ILIKE $1';
  }
  const { rows } = await db.query(
    `SELECT b.*, COUNT(r.id)::int AS request_count
       FROM books b
       LEFT JOIN borrow_requests r ON r.book_id = b.id AND r.status = 'pending'
       ${where}
      GROUP BY b.id
      ORDER BY b.created_at DESC
      LIMIT 100`,
    params,
  );
  res.json(rows);
});

// GET /api/books/42
router.get('/:id', async (req, res) => {
  const id = parseId(req.params.id);
  if (!id) return res.status(400).json({ error: 'invalid id' });
  const { rows } = await db.query('SELECT * FROM books WHERE id = $1', [id]);
  if (!rows.length) return res.status(404).json({ error: 'book not found' });
  res.json(rows[0]);
});

// POST /api/books  { title, author, owner_name, description?, cover_key? }
router.post('/', async (req, res) => {
  const { value, error } = validateBook(req.body);
  if (error) return res.status(400).json({ error });
  const { rows } = await db.query(
    `INSERT INTO books (title, author, owner_name, description, cover_key)
     VALUES ($1, $2, $3, $4, $5) RETURNING *`,
    [value.title, value.author, value.owner_name, value.description, value.cover_key],
  );
  res.status(201).json(rows[0]);
});

// GET /api/books/42/requests
router.get('/:id/requests', async (req, res) => {
  const id = parseId(req.params.id);
  if (!id) return res.status(400).json({ error: 'invalid id' });
  const { rows } = await db.query(
    'SELECT * FROM borrow_requests WHERE book_id = $1 ORDER BY created_at DESC',
    [id],
  );
  res.json(rows);
});

// POST /api/books/42/requests  { borrower_name, message? }
router.post('/:id/requests', async (req, res) => {
  const id = parseId(req.params.id);
  if (!id) return res.status(400).json({ error: 'invalid id' });
  const { value, error } = validateRequest(req.body);
  if (error) return res.status(400).json({ error });

  const book = await db.query('SELECT id FROM books WHERE id = $1', [id]);
  if (!book.rows.length) return res.status(404).json({ error: 'book not found' });

  const { rows } = await db.query(
    `INSERT INTO borrow_requests (book_id, borrower_name, message)
     VALUES ($1, $2, $3) RETURNING *`,
    [id, value.borrower_name, value.message],
  );
  res.status(201).json(rows[0]);
});

module.exports = router;
