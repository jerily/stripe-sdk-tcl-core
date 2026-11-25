# stripe-sdk-tcl-core

A private Tcl client for Stripe payments, claimable sandboxes and signed snapshot webhooks. It uses Tcl 9.1, trequests 1.3.0, tjson 1.0.30, and thashlib 0.1.1. Payments default to `2026-09-30.endive` and claimable sandboxes to `2026-11-18.endive`. An explicit, nonempty `-api_version` sets both.

## Install and test

Run both commands from the checkout.

```sh
ttrek install -y
make test
```

TclOO subclasses can extend the protected `Routes` method in 0.1.1 to share the authenticated request dispatcher.

## Payments

Set `STRIPE_API_KEY` to your secret key. A client accepts `-api_key`, `-api_version`, `-base_url`, `-timeout`, `-timeout_connect`, and `-cafile`. Timeouts are in milliseconds.

```tcl
package require stripe-sdk-tcl-core 0.1
set stripe [::stripe::Client new]
try {
    set intent [$stripe payment_intents create -params {
        amount 2500 currency usd {automatic_payment_methods[enabled]} true
        {metadata[order_id]} order_42
    } -idempotency_key order_42_payment_1]
    set clientSecret [dict get $intent client_secret]
    # Pass clientSecret to this customer's payment form for confirmation.
} finally {
    $stripe destroy
}
```

Calls take a resource, an action, any path IDs in URL order, and optional `-params` key/value pairs. Use Stripe’s bracketed form names for nested fields and repeat keys for arrays. Each call returns the Stripe object as a Tcl dict. On a POST, reuse the same `-idempotency_key` when retrying the same operation and parameters. Use `-stripe_account acct_…` for connected-account calls.

| Resource | Actions |
| --- | --- |
| `account` | retrieve |
| `accounts` | retrieve, list |
| `customers` | create, retrieve, update, delete, list, search, list_payment_methods, retrieve_payment_method |
| `events` | list, retrieve |
| `payment_intents` | create, retrieve, update, list, search, confirm, capture, cancel, increment_authorization, apply_customer_balance, verify_microdeposits, list_amount_details_line_items |
| `setup_intents` | create, retrieve, update, list, confirm, cancel, verify_microdeposits |
| `setup_attempts` | list (requires `setup_intent` in `-params`) |
| `payment_methods` | create, retrieve, update, list, attach, detach |
| `charges` | create, retrieve, update, list, search, capture, refund, list_refunds, create_refund, retrieve_refund, update_refund |
| `refunds` | create, retrieve, update, list, cancel |
| `webhook_endpoints` | create, retrieve, update, list, delete |

To verify which account owns the configured secret key, use `set accountId [dict get [$stripe account retrieve] id]`. A Connect platform can retrieve a connected account with `$stripe accounts retrieve $accountId` or list its connected accounts with `$stripe accounts list -params {limit 10}`.

To save a payment method for future use, create a Setup Intent with `$stripe setup_intents create -params [list customer $customerId usage off_session]` and pass its `client_secret` to the customer’s payment form for confirmation.

`$stripe refunds create -params [list payment_intent $intentId amount 500]` issues a partial refund. Page through lists using `has_more` and the last object's ID as `starting_after`. For searches, pass `next_page` back as `page`.

HTTP failures set Tcl’s `-errorcode` to `STRIPE HTTP status request_id type code`. The catch options include Stripe’s error object under `-stripe_error`, including `decline_code` when supplied. Transport failures use `STRIPE TRANSPORT`.

## Claimable sandboxes

Use the secret key from your Stripe App’s managed sandbox to provision a sandbox for a user. The example uses the app’s external testing channel and a stable creation ID supplied by your application. [Stripe setup guide](https://docs.stripe.com/sandboxes/claimable-sandboxes)

```tcl
package require stripe-sdk-tcl-core 0.1.2
set platform [::stripe::Client new -api_key $::env(STRIPE_APP_SANDBOX_KEY)]
try {
    set sandbox [$platform claimable_sandboxes create -idempotency_key $operationId -params {
        channel testing enable_mcp_access false
        prefill {email developer@example.com country US}
        onboarding_link_details {refresh_url https://example.com/stripe/refresh}
    }]
    set id [dict get $sandbox id]
    set claimUrl [dict get $sandbox onboarding_link_details url]
    set status [dict get [$platform claimable_sandboxes retrieve $id] status]
} finally {
    $platform destroy
}
```

Keep any needed key tokens from the create response in secret storage. Retrieve key metadata with `-params {{include[0]} sandbox_details.api_keys}`. In your refresh handler, call `$platform claimable_sandboxes renew_onboarding_link $id` and redirect the user to the replacement `onboarding_link_details.url`. Renewal invalidates the previous link. Omit URL fields to keep them, or pass `-params {onboarding_link_details {return_url {}}}` to clear the return URL.

For sandboxes owned by your team, Stripe provides creation, listing and deletion through its management tools. [Manage team sandboxes](https://docs.stripe.com/sandboxes/dashboard/manage)

## Receive webhooks

Register a v1 snapshot endpoint in Stripe or with `$stripe webhook_endpoints create -params [list url $httpsUrl {enabled_events[]} payment_intent.succeeded]`. Store that endpoint’s signing secret as `STRIPE_WEBHOOK_SECRET`.

```tcl
set event [::stripe::construct_event $rawBody $signatureHeader $::env(STRIPE_WEBHOOK_SECRET)]
set eventId [dict get $event id]
set eventType [dict get $event type]
```

Pass the original body as bytes and the `Stripe-Signature` header. Verification accepts matching v1 signatures within 300 seconds by default. The [CGI receiver](examples/webhook.cgi) logs verified events and returns HTTP 400 for invalid deliveries. In production, durably enqueue the event before returning 2xx and deduplicate by event ID when applying payment changes. [Stripe webhook guide](https://docs.stripe.com/webhooks)
