---
title: Your first payment in the sandbox
slug: first-payment-in-sandbox
---

# Your first payment in the sandbox

In this tutorial you create and confirm a test payment. It takes about 10 minutes.

## Before you begin

- A sandbox account and a secret key. See [Getting started](/guides/getting-started).
- `curl` or any HTTP client.

## Step 1: Create a test token

Use the built-in test card number `4242 4242 4242 4242` with any future expiry date and any CVC. The dashboard turns it into a token such as `tok_example`.

## Step 2: Create the payment

```bash
curl https://api.example.com/v1/payments \
  -H "Authorization: Bearer sk_test_EXAMPLE" \
  -H "Idempotency-Key: tutorial-001" \
  -d amount=2500 -d currency=usd -d source=tok_example
```

## Step 3: Check the result

Look for `"status": "succeeded"` in the response. The payment also appears in **Payments** in the dashboard.

## Step 4: Refund it

```bash
curl -X POST https://api.example.com/v1/refunds \
  -H "Authorization: Bearer sk_test_EXAMPLE" \
  -d payment=pay_example
```

Learn how to react when a card is refused in [Handling declines](/tutorials/handling-declines).
