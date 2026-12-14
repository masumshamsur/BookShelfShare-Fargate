// BookShelfShare frontend. Plain JavaScript, no build step.
// All API calls use relative paths (/api/...), so the same files work locally and
// behind CloudFront, which forwards /api/* to the load balancer.

const $ = (sel) => document.querySelector(sel);
const booksEl = $('#books');
const statusEl = $('#status');
const template = $('#book-card');

async function api(path, options = {}) {
  const res = await fetch(`/api${path}`, {
    headers: { 'Content-Type': 'application/json' },
    ...options,
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.error || `Request failed (${res.status})`);
  return body;
}

// ---------- List + search ----------

async function loadBooks(search = '') {
  statusEl.textContent = 'Loading books…';
  try {
    const query = search ? `?search=${encodeURIComponent(search)}` : '';
    const books = await api(`/books${query}`);
    renderBooks(books);
    statusEl.textContent = books.length
      ? `${books.length} book${books.length === 1 ? '' : 's'} on the shelf`
      : search ? 'No books match that search.' : 'The shelf is empty. Share the first book!';
  } catch (err) {
    statusEl.textContent = `Could not load books: ${err.message}`;
  }
}

function renderBooks(books) {
  booksEl.replaceChildren(...books.map((book) => {
    const card = template.content.cloneNode(true);
    const cover = card.querySelector('.cover');
    if (book.cover_key) {
      const img = document.createElement('img');
      img.src = `/${book.cover_key}`; // served by CloudFront from the S3 bucket
      img.alt = `Cover of ${book.title}`;
      img.loading = 'lazy';
      cover.append(img);
    } else {
      cover.textContent = '📖';
    }
    card.querySelector('.book-title').textContent = book.title;
    card.querySelector('.book-author').textContent = `by ${book.author}`;
    card.querySelector('.book-desc').textContent = book.description || '';
    const requests = book.request_count ? ` · ${book.request_count} pending request${book.request_count === 1 ? '' : 's'}` : '';
    card.querySelector('.book-meta').textContent = `Shared by ${book.owner_name}${requests}`;
    card.querySelector('.borrow').addEventListener('click', () => openRequest(book));
    return card;
  }));
}

$('#search-form').addEventListener('submit', (e) => {
  e.preventDefault();
  loadBooks($('#search').value.trim());
});

// ---------- Share a book (with optional cover upload) ----------

const addDialog = $('#add-dialog');
const addForm = $('#add-form');

$('#open-add').addEventListener('click', () => {
  addForm.reset();
  $('#add-error').textContent = '';
  addDialog.showModal();
});

// Step 1: ask the API for a presigned URL. Step 2: PUT the file directly to S3.
async function uploadCover(file) {
  const { uploadUrl, key } = await api('/uploads/cover-url', {
    method: 'POST',
    body: JSON.stringify({ contentType: file.type }),
  });
  const res = await fetch(uploadUrl, { method: 'PUT', headers: { 'Content-Type': file.type }, body: file });
  if (!res.ok) throw new Error(`Cover upload failed (${res.status})`);
  return key;
}

addForm.addEventListener('submit', async (e) => {
  e.preventDefault();
  const submit = addForm.querySelector('[type=submit]');
  submit.disabled = true;
  $('#add-error').textContent = '';
  try {
    const data = Object.fromEntries(new FormData(addForm));
    const file = data.cover;
    delete data.cover;
    if (file && file.size) {
      if (file.size > 5 * 1024 * 1024) throw new Error('Cover must be smaller than 5 MB');
      data.cover_key = await uploadCover(file);
    }
    await api('/books', { method: 'POST', body: JSON.stringify(data) });
    addDialog.close();
    loadBooks();
  } catch (err) {
    $('#add-error').textContent = err.message;
  } finally {
    submit.disabled = false;
  }
});

// ---------- Request to borrow ----------

const requestDialog = $('#request-dialog');
const requestForm = $('#request-form');
let currentBook = null;

function openRequest(book) {
  currentBook = book;
  requestForm.reset();
  $('#request-error').textContent = '';
  $('#request-title').textContent = `"${book.title}"`;
  requestDialog.showModal();
}

requestForm.addEventListener('submit', async (e) => {
  e.preventDefault();
  const submit = requestForm.querySelector('[type=submit]');
  submit.disabled = true;
  try {
    const data = Object.fromEntries(new FormData(requestForm));
    await api(`/books/${currentBook.id}/requests`, { method: 'POST', body: JSON.stringify(data) });
    requestDialog.close();
    statusEl.textContent = `Request sent to ${currentBook.owner_name}.`;
    loadBooks($('#search').value.trim());
  } catch (err) {
    $('#request-error').textContent = err.message;
  } finally {
    submit.disabled = false;
  }
});

document.querySelectorAll('[data-close]').forEach((btn) =>
  btn.addEventListener('click', () => btn.closest('dialog').close()));

// Shows which Fargate task answered: refresh a few times to watch the load balancer at work.
api('/health')
  .then((h) => { $('#served-by').textContent = `Served by ${h.instance}`; })
  .catch(() => {});

loadBooks();
