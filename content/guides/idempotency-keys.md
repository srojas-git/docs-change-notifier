---
title: Idempotency keys
slug: idempotency-keys
---

# Idempotency keys

Network calls fail. An idempotency key lets you retry a request without creating a duplicate payment.

## How it works

1. Generate a unique value, such as a UUID, for each logical operation.
2. Send it in the `Idempotency-Key` header.
3. If the same key arrives again, Acme Payments returns the stored result of the first request instead of running it again.

## Rules

- Keys can be up to 255 characters.
- Keys expire after 24 hours.
- Reusing a key with different parameters returns `409 Conflict`.
- Only `POST` requests need a key. `GET` and `DELETE` are naturally idempotent.

## Example

```bash
curl https://api.example.com/v1/payments \
  -H "Authorization: Bearer sk_test_EXAMPLE" \
  -H "Idempotency-Key: order-1042-attempt" \
  -d amount=1200 -d currency=usd -d source=tok_example
```

## Best practices

- Derive the key from your own order or cart ID so retries after a crash reuse it.
- Store the key before you send the request.
- Do not reuse keys across different operations.
