---
title: Handling declines
slug: handling-declines
---

# Handling declines

A decline is a normal outcome. This tutorial shows how to test and handle each case in the sandbox.

## Decline test cards

| Card number | Result |
|-------------|--------|
| `4000 0000 0000 0002` | Generic decline |
| `4000 0000 0000 9995` | Insufficient funds |
| `4000 0000 0000 0069` | Expired card |

## Reading the error

A declined payment returns `402` with a body like:

```json
{ "error": { "type": "card_error", "code": "insufficient_funds", "message": "Your card has insufficient funds." } }
```

## What to do for each code

- `insufficient_funds`: ask the customer to try another payment method.
- `expired_card`: ask the customer to update the card details.
- `generic_decline`: do not retry automatically. Ask the customer to contact their bank.

## Guidelines

- Never show raw error messages for unknown codes. Use a friendly fallback.
- Do not retry a decline with the same idempotency key; you will get the same result. Use a new key for a new attempt.
- Log the `code`, never the card data.

See [Create a payment](/api-reference/create-payment) for the full error list.
