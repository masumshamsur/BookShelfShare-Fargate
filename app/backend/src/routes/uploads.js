const crypto = require('node:crypto');
const express = require('express');
const { S3Client, PutObjectCommand } = require('@aws-sdk/client-s3');
const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');
const config = require('../config');
const { validateImageType } = require('../validation');

const router = express.Router();
const s3 = new S3Client({ region: config.region });

// POST /api/uploads/cover-url  { contentType: "image/jpeg" }
//
// The browser should not send big image files through our API servers.
// Instead the API signs a URL that allows ONE upload to ONE key for 5 minutes,
// and the browser PUTs the file straight to S3.
//
// IAM detail: a presigned URL carries the signer's permissions. S3 accepts the upload
// only because the ECS task role has s3:PutObject on covers/*.
router.post('/cover-url', async (req, res) => {
  if (!config.coversBucket) {
    return res.status(503).json({ error: 'cover uploads are not configured (COVERS_BUCKET is empty)' });
  }
  const { value: ext, error } = validateImageType(req.body?.contentType);
  if (error) return res.status(400).json({ error });

  const key = `covers/${crypto.randomUUID()}.${ext}`;
  const uploadUrl = await getSignedUrl(
    s3,
    new PutObjectCommand({ Bucket: config.coversBucket, Key: key, ContentType: req.body.contentType }),
    { expiresIn: 300 },
  );

  // CloudFront serves the bucket, so the image will be visible at /covers/<uuid>.<ext>
  res.json({ uploadUrl, key });
});

module.exports = router;
