---
title: Create a payment
slug: create-payment
---

# Create a payment

Use `POST /v1/payments` to create a payment with the Acme Payments API.

## Request

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `amount` | integer | yes | Amount in the smallest currency unit (cents). |
| `currency` | string | yes | Three-letter ISO currency code, for example `usd`. |
| `source` | string | yes | Token of the payment method to charge. |
| `description` | string | no | Free text shown in the dashboard. |

Send an `Idempotency-Key` header to make retries safe. See [Idempotency keys](/guides/idempotency-keys).

## Example

```bash
curl https://api.example.com/v1/payments \
  -H "Authorization: Bearer sk_test_EXAMPLE" \
  -H "Idempotency-Key: 6f1c0a52-example" \
  -d amount=2500 -d currency=usd -d source=tok_example
```

## Response

A successful call returns `201 Created` with the payment object and `status` set to `succeeded` or `pending`.

## Errors

- `400` the request is malformed.
- `402` the payment was declined. See [Handling declines](/tutorials/handling-declines).
- `409` an idempotency key was reused with different parameters.
