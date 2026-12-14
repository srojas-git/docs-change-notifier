---
title: Getting started with Acme Payments
slug: getting-started
---

# Getting started

This guide takes you from a new account to your first API call.

## 1. Create an account

Sign up at the Acme Payments dashboard and verify your email. Your account starts in sandbox mode, where no real money moves.

## 2. Get your API keys

Open **Developers > API keys**. You get two keys per mode:

- A publishable key (`pk_test_...`) for client-side code.
- A secret key (`sk_test_...`) for your server. Never commit it to source control.

## 3. Make your first call

```bash
curl https://api.example.com/v1/ping \
  -H "Authorization: Bearer sk_test_EXAMPLE"
```

A `200` response with `{"ok": true}` confirms your key works.

## 4. Next steps

- Follow [First payment in the sandbox](/tutorials/first-payment-in-sandbox).
- Read about [Idempotency keys](/guides/idempotency-keys) before going live.
- Browse the [Create a payment](/api-reference/create-payment) reference.

## Going live

Switch to live keys only after you have tested decline and refund flows in the sandbox.

## Sandbox keys

Sandbox API keys start with `sk_test_` and never move real money.
