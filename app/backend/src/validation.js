// Small, dependency-free input checks. Each function returns { value } or { error }.

function cleanText(input, { field, required = false, max = 200 }) {
  const value = typeof input === 'string' ? input.trim() : '';
  if (required && !value) return { error: `${field} is required` };
  if (value.length > max) return { error: `${field} must be at most ${max} characters` };
  return { value: value || null };
}

function validateBook(body = {}) {
  const fields = {
    title: cleanText(body.title, { field: 'title', required: true }),
    author: cleanText(body.author, { field: 'author', required: true }),
    owner_name: cleanText(body.owner_name, { field: 'owner_name', required: true, max: 100 }),
    description: cleanText(body.description, { field: 'description', max: 1000 }),
    cover_key: cleanText(body.cover_key, { field: 'cover_key', max: 200 }),
  };

  if (fields.cover_key.value && !/^covers\/[a-f0-9-]{36}\.(jpg|png|webp)$/.test(fields.cover_key.value)) {
    return { error: 'cover_key is not a valid upload key' };
  }

  return collect(fields);
}

function validateRequest(body = {}) {
  return collect({
    borrower_name: cleanText(body.borrower_name, { field: 'borrower_name', required: true, max: 100 }),
    message: cleanText(body.message, { field: 'message', max: 500 }),
  });
}

const IMAGE_TYPES = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };

function validateImageType(contentType) {
  const ext = IMAGE_TYPES[contentType];
  return ext ? { value: ext } : { error: 'contentType must be image/jpeg, image/png or image/webp' };
}

function parseId(raw) {
  const id = Number(raw);
  return Number.isInteger(id) && id > 0 ? id : null;
}

function collect(fields) {
  const value = {};
  for (const [name, result] of Object.entries(fields)) {
    if (result.error) return { error: result.error };
    value[name] = result.value;
  }
  return { value };
}

module.exports = { validateBook, validateRequest, validateImageType, parseId };
