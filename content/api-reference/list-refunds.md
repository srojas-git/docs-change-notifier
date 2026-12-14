---
title: List refunds
slug: list-refunds
---

# List refunds

Use `GET /v1/refunds` to list refunds, newest first.

## Query parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `payment` | string | Only return refunds for this payment ID. |
| `limit` | integer | Number of results, 1 to 100. Default is 10. |
| `starting_after` | string | Cursor: a refund ID to start after. |
| `created_gte` | timestamp | Only refunds created at or after this time. |

## Example

```bash
curl "https://api.example.com/v1/refunds?payment=pay_example&limit=3" \
  -H "Authorization: Bearer sk_test_EXAMPLE"
```

## Response

```json
{
  "object": "list",
  "has_more": false,
  "data": [
    { "id": "re_example", "payment": "pay_example", "amount": 500, "status": "succeeded" }
  ]
}
```

- Refund status can be `pending`, `succeeded` or `failed`.
- Use `has_more` and `starting_after` to page through results.
