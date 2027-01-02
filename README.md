# Stock ledger

The [demo](bin/stock.kin) imports prices, replays receipts and sales, then prints the [stock report](expected.txt). Native regex builds need `g++`, `binutils` and `libre2-dev` on Debian. With `kin` and `blood` on your path, run from the project root:

```sh
kin build bin/stock.kin
./build/stock
```

## Preview one movement

[Preview a movement](bin/preview-movement.kin) against a fresh copy of the demo ledger. Each command starts with five units of Coffee and prints the resulting balance without saving anything.

```sh
kin build bin/preview-movement.kin
printf '%s' 'action=receipt&sku=Coffee&units=3' | ./build/preview-movement --allow-stdin  # Coffee: 8
printf '%s' 'action=receipt&sku=Coffee&units=12&pack[cases]=2&pack[unitsPerCase]=6' | ./build/preview-movement --allow-stdin  # Coffee: 17
printf '%s' 'action=sale&sku=Coffee&units=3' | ./build/preview-movement --allow-stdin     # Coffee: 2
printf '%s' 'action=sellout&sku=Coffee' | ./build/preview-movement --allow-stdin          # Coffee: 0
```

Pipe one URL-encoded form of at most 1,024 bytes, without a trailing newline. `$fields->validate<Receive | Sell | SellOut>(by: 'action')` selects one strict record. Receipts and sales require 1 to 9999 units. Sellout rejects even `units=`. Missing, repeated or unknown actions fail without trying another record. The ledger rejects unknown SKUs and sales beyond the available balance.

Only receipts accept an optional `Pack`. Omit both packing fields for loose units. If either field appears, Kin requires both as positive integers. Stock checks that cases × units per case equals the declared units before posting. Two cases of six add 12 units, not 12 plus the packing total.

## Check a supplier receipt offline

[receipt-snapshot](bin/receipt-snapshot.kin) totals the units in a delivery without posting it to the ledger. It keeps repeated SKU lines in order. The supplier owns the packing details, so Stock carries that object or array through as a `JsonSubtree` without interpreting its fields.

```sh
kin build bin/receipt-snapshot.kin
printf '%s' '{"lines":[{"sku":"Coffee","units":12},{"sku":"Coffee","units":3}],"supplier":{ "weight":1.20e+03, "lot":"\u0041" }}' | ./build/receipt-snapshot --allow-stdin
```

The output wraps the receipt with `totalUnits: 15`. Only the `supplier` value is verbatim, including spaces, key order, number spelling and escapes. Duplicate JSON keys fail even inside that value.

An optional `reference` (`Option<String>`) can contain up to 64 Unicode code points. Omit it if unknown. Explicit `null` fails. Each line’s `bin` (`Option<?String>`) distinguishes an unreported bin (omitted), an explicitly unassigned bin (`null`) and a label of up to 32 code points. The snapshot preserves those distinctions:

```sh
printf '%s' '{"reference":"PO-17","lines":[{"sku":"Coffee","units":2},{"sku":"Mint","units":3,"bin":null},{"sku":"Tea","units":1,"bin":"B-4"}],"supplier":{}}' | ./build/receipt-snapshot --allow-stdin
```

`ReceiptLine::create('Coffee', 2)` checks the SKU and returns a result. The successful line omits `bin` from its JSON because the default is `Option::none()`. Passing `bin: Option::some(null)` writes an explicit `null`.

`#[Count]` accepts 1–85 lines. Each needs a nonblank SKU of at most 64 Unicode code points and an integer `units` from 1 to 9,999. `#[MaxBytes(1048576)]` allows 1 MiB for `supplier`, including its delimiters. The entire input has a separate limit of 1 MiB plus 128 KiB.

`Json::validateRows<Receipt>()` checks each line independently. `#[NotBlankAscii]` catches a blank SKU even when the same line has a mistyped quantity. It preserves surrounding whitespace on nonblank SKUs. The record validator keeps the same blank check for `ReceiptLine::create()` and `with()`. This command exits with status 1 and writes no snapshot:

```sh
printf '%s' '{"lines":[{"sku":" ","units":"x"},{"bin":false,"units":3},{"sku":"Coffee","units":0}],"supplier":{}}' | ./build/receipt-snapshot --allow-stdin
```

```text
/lines/0/sku: expected a nonblank SKU
Invalid receipt JSON: wrong type at /lines/0/units
Invalid receipt JSON: wrong type at /lines/1/bin
Missing field at /lines/1/sku
/lines/2/units: Json::Range
```

More than 16 issues across the receipt produce a single limit error. Malformed JSON, a duplicate key or an unexpected field also replaces earlier diagnostics.

For machine-readable validation errors, append `-- --json-errors`. The command writes one JSON array to stderr in error order. `JsonIssue::fromJsonRows()` exposes only `sku`, `units` and `bin` paths under `/lines`. Other paths, including duplicate keys inside `supplier`, are `null`. Successful snapshots stay unchanged and still contain the supplier data.

```sh
printf '%s' '{"lines":[{"sku":"Coffee","units":0}],"supplier":{"lot":1,"lot":2}}' | ./build/receipt-snapshot --allow-stdin -- --json-errors
# [{"code":"duplicate_key","path":null}]
printf '%s' '{"lines":[{"sku":"Coffee","units":0}],"supplier":{}}' | ./build/receipt-snapshot --allow-stdin -- --json-errors
# [{"code":"validation","path":"/lines/0/units"}]
```

## Print the shift handover

The [shift report](bin/shift.kin) lists empty shelves first, then products with a positive balance at or below reserve. Each SKU appears at most once.

```sh
kin bindings bin/shift.kin
kin permissions bin/shift.kin
kin build bin/shift.kin
./build/shift
```

```text
Out of stock: Cocoa
Running low: Coffee, Mint
```

`kin bindings` shows how Kin fills `ShiftReport.$checks`: the `stock.replenishment` tag supplies `OutOfStock` and `RunningLow` in declaration order. Reverse the two classes in `#[Provide]` and rebuild to reverse the sections. An explicit `[]` prints `No replenishment checks configured`. Omitting the tagged provider instead gives a compile-time error. `kin permissions` lists only `Stdout`.

## Serve the reorder list locally (optional)

[stock-server](bin/stock-server.kin) serves synthetic data on loopback only. The default demo never opens a socket. Before building the HTTPS examples, run these commands from the **Kin compiler checkout** to cache the pinned crypto packages, native archive and listener dependencies for Blood 0.0.30:

```sh
blood pkg fetch
blood pkg add http --dry-run
blood pkg add tls.awslc --dry-run
```

Both dry runs report `authority approval required` (exit 3) after caching the sources. This is expected. Leave the compiler manifest unchanged. Kin supplies the grants for the frozen build. Return to the **Stock project root** before continuing.

**Development only.** `Server::serveHttps` uses Blood’s `tls.awslc` provider for TLS 1.3. Blood 0.0.30’s AWS-LC TLS integration remains unaudited. Use OpenSSL to create a disposable one-day identity outside the repository. The server needs a certificate for IP `127.0.0.1` and a matching, owner-only PKCS#8 key. Use absolute paths without symlinks. Invalid identities exit with status 2 before binding.

```sh
kin permissions bin/stock-server.kin
kin build bin/stock-server.kin
tls=$(mktemp -d /dev/shm/stock.XXXXXXXX) || exit 1
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -x509 -days 1 -subj /CN=stock -addext subjectAltName=IP:127.0.0.1 \
  -addext basicConstraints=critical,CA:FALSE -addext extendedKeyUsage=serverAuth \
  -keyout "$tls/stock.key" -out "$tls/stock.pem"
chmod 600 "$tls/stock.key"
echo "cert=$tls/stock.pem"
./build/stock-server --allow-https-listen=stock@127.0.0.1:8443 \
  --allow-tls-chain=stock="$tls/stock.pem" --allow-tls-key=stock="$tls/stock.key" \
  --allow-session=stock-review@127.0.0.1:8443 \
  --allow-cookie-read=stock_show_reorder_at@127.0.0.1:8443 \
  --allow-cookie-write=stock_show_reorder_at@127.0.0.1:8443
```

In a second terminal, paste the printed `cert=...` line first. The `stock` helper trusts that certificate for these requests only and verifies the loopback IP.

```sh
base=https://127.0.0.1:8443
stock() { curl --noproxy '*' --cacert "$cert" --http1.1 "$@"; }
stock "$base/"
# Health: /health
# Reorder: https://127.0.0.1:8443/reorder
stock "$base/reorder"
# Reorder: Cocoa, Coffee, Mint
stock -i "$base/health"
# HTTP/1.1 204 No Content
```

Use `stock "$base/stock"` or open `https://127.0.0.1:8443/stock` in a browser that trusts your development identity. Enter part of a SKU (case-sensitive), optionally check **Low stock only**, then select **Apply filters**. For example, `i` matches Mint and Ginger, but only Mint is low. Clear both controls and submit again to see all products.

The GET form keeps the filters in the URL. `Request::formQuery()` reads `+` as a space and `%2B` as a literal plus. `StockFilters` uses `#[TrimAscii]` before `#[EmptyAsMissing]`, so `?q=+Mint+` searches for `Mint`. An omitted `q`, a bare `q`, `q=` and `q=+++` all show every SKU that matches the checkbox. The optional `low=1` checkbox uses `#[Equals(1)]`. Duplicate or unknown keys and other checkbox values return 400.

The typed `productSection` function builds a [product list](resources/views/components/products.kin.html) for each matching group in reorder priority, then above reserve. `Html::document` wraps the [overview](resources/views/stock/overview.kin.html) and [layout](resources/views/layouts/app.kin.html) in a complete page. Rebuild after editing the templates. The binary embeds them and needs no file grant.

Choose **Review low stock** to review the full reorder list. From there, **Search stock** returns to the unfiltered overview and focuses the SKU field. Switching pages uses `LocalUrl` links and keeps your review progress.

The shared navigation marks the current page in bold and with `aria-current="page"`. Choose the current link to jump to the SKU field or review progress without reloading the page or clearing your filters.

The index uses `path('stock.health')` and `url('stock.reorder', ...)` to generate links from the same routes that handle requests. The absolute link uses the fixed loopback origin. `/reorder` uses the report’s low-stock ordering.

Before listening, the server replays the ledger once, sorts the low-stock rows and validates its routes. A duplicate price SKU or invalid route table stops startup with status 1.

Each HTTPS connection can serve up to 50 requests, including the first. The server closes an idle connection after 1.5 seconds. To try two lookups on one connection, run `stock -v "$base/balance?sku=Tea" "$base/balance?sku=Coffee"` and look for curl’s reuse message.

With `maxConnections: 4` and `maxHandlers: 2`, two browsers can review stock in parallel. Kin handles requests for the same active session one at a time, in the order it finishes reading them. If two tabs submit Coffee after reviewing Cocoa, the first submission advances to Mint. The second gets 409 without advancing again.

One more request for a busy session can wait up to one second without occupying the other handler. A third simultaneous request for that session or a wait that times out gets 503.

`Server::serveHttps` takes the read-only `Inventory` as `state:`. `dispatchSessionWith<ReorderReview, Inventory>` shares the same balances and ordered rows across requests while each browser keeps its own review progress. All GET routes also accept HEAD. The session listener adds `Cache-Control: no-store`.

On Ctrl+C or SIGTERM, Stock stops accepting connections, closes idle connections and incomplete uploads, and returns 503 to queued reviews. Running handlers, replies and TLS shutdown share a five-second budget (`drainTimeoutMs: 5000`). If that expires, Stock closes the remaining connections and waits for handlers to finish before exiting with status 1. A write can still commit after the client disconnects, so don’t retry it automatically.

Other local processes can reach this development server, so use synthetic data only. When finished, stop it with Ctrl+C in the first terminal and run `rm -f "$tls/stock.key" "$tls/stock.pem" && rmdir "$tls"` there.

### Prepare the client for writes

Every POST, PUT, PATCH and DELETE needs exactly one `Origin: https://127.0.0.1:8443` and a CSRF token, even for a balance lookup. In the second terminal, use curl 7.84 or newer and keep the same private cookie jar for the examples below.

```sh
jar=$(mktemp /dev/shm/stock-jar.XXXXXXXX) || exit 1
client() { stock -fsS -b "$jar" -c "$jar" -H "Origin: $base" "$@"; }
fetch_token() {
  client -H 'X-CSRF-Token: Fetch' -o /dev/null -w '%header{x-csrf-token}' "$base/"
}
stock_write() (
  token=$(fetch_token) && test -n "$token" || exit 1
  printf 'X-CSRF-Token: %s\n' "$token" | client -H @- "$@"
)
```

`fetch_token` sends a GET and saves the nonce cookie. `stock_write` fetches before each write, so the next request uses a fresh token after the first save, rotation, deletion, expiry or restart. A missing or invalid proof or origin returns 403 before dispatch. Don’t retry writes automatically or put tokens in URLs. These checks do not authenticate clients.

### Show reorder thresholds

`PUT /preferences/reorder-at` tells the client to remember `stock_show_reorder_at=1` for one day. The overview then shows each product’s reorder threshold beside its balance. `DELETE` clears the preference. Filtering with GET never changes it. This cookie holds no secrets or session data: browsers share cookies across ports on the same host.

Kin adds `Secure` when setting and deleting the cookie. This changes only curl’s view, leaving your browser alone.

```sh
stock_write -X PUT "$base/preferences/reorder-at"
client "$base/stock?q=i&low=1"  # Mint includes (reorder at 3)
stock_write -X DELETE "$base/preferences/reorder-at"
client "$base/stock?q=i&low=1"  # Mint shows only its balance
```

### Look up a balance

`/balance` reads one nonempty, case-sensitive `sku` without changing the ledger. GET and HEAD use `query()` only. POST reads only the body with `form()` or `json<BalanceLookup>()`. URL-encoded POST needs one `_token` field instead of the token header. Kin removes that field before dispatch. JSON uses the header as usual.

Query and form lookups share `$input->validate<BalanceFields>()`. `#[Input(strict: true)]` rejects extra keys. The 65,536-code-point ceiling matches the request head’s byte limit so even a long, unknown SKU still reaches the ledger and returns 404.

```sh
stock "$base/balance?sku=Tea"
# Tea: 7
(
  token=$(fetch_token) && test -n "$token" || exit 1
  printf '%s' "$token" | client --data-urlencode _token@- -d 'sku=Coffee' "$base/balance?sku=Tea"
)
# Coffee: 5
stock_write -H 'Content-Type: application/json' -d '{"sku":"Cocoa"}' "$base/balance"
# Cocoa: 0
```

After CSRF validation, missing, duplicate, extra or malformed SKU fields return 400. An unknown SKU returns 404. POST accepts `application/x-www-form-urlencoded` or `application/json`, optionally with a UTF-8 charset. Other media types, including `application/problem+json`, return 415. The listener rejects bodies over 1,024 bytes (including `_token`) with 413.

### Review low stock one SKU at a time

Open `https://127.0.0.1:8443/review` in a browser that trusts the development certificate. Each product’s table shows units received, sold and on hand alongside its reorder threshold. For Coffee, 9 units received minus 4 sold leaves 5 on hand, exactly at its reorder threshold.

Leave **Shelf count** blank to skip the comparison, or enter a whole number from 0 to 9999. Try `007` for Cocoa. Stock keeps Cocoa open and shows the error and your entry once. Correct it to `7` to see the difference from the ledger (7 units). The comparison never changes inventory.

`ReviewFields` requires a SKU and validates `count` as `Option<Int>` with `#[EmptyAsMissing]`. Omitting the field or submitting `count=` skips the comparison. `count=0` compares against zero, while a bare or repeated `count` produces an error.

`FormFeedback::fromFields` uses `remember: ['count']` on the decoded form body. Stock gets the current SKU from review progress and escapes the old count in the form. Only the next `GET /review` displays the error or confirmation and calls `SessionReply::ConsumeFlash`. Refreshing keeps your progress. The JSON endpoint shares progress without showing or consuming the notice.

After you review all three products, you can copy the reorder list one SKU per line. Choose **Reset review** to start again. A separate curl jar has its own progress.

The [review form](resources/views/stock/review.kin.html) and inline reset form each use `{{ csrf }}` with `csrf: $session->csrf()`. Kin inserts a hidden `_token` on GET and verifies and removes it before the handler reads the POST. Stock accepts the current SKU with an optional count, or `reset=yes` alone. The strict `ResetReview` record uses `#[Equals('yes')]`. A different value or a reset mixed with review fields returns 400 and keeps progress. An outdated SKU returns 409 without advancing. A successful POST redirects with 303 to a fresh page, so reloading won’t repeat the write.

`/reorder/review` tracks progress through Cocoa, Coffee and Mint without changing balances or placing orders. GET shows the next SKU without starting a session. PATCH marks it reviewed and saves the next one. Once `nextSku` is `null`, further PATCH requests leave the count at three. PUT restarts the review with a new session ID. DELETE revokes it.

```sh
review=$base/reorder/review
client "$review"                 # {"reviewed":0,"nextSku":"Cocoa"}
stock_write -X PATCH "$review"   # {"reviewed":1,"nextSku":"Coffee"}
client "$review"                 # Still Coffee
stock_write -X PATCH "$review"   # Mint
stock_write -X PATCH "$review"   # {"reviewed":3,"nextSku":null}
stock_write -X PUT "$review"     # Back to Cocoa
stock_write -X DELETE "$review"  # 204, no body
rm -f "$jar"
```

Kin keeps `ReorderReview` in memory. The `__Host-kin-stock-review` cookie holds only an opaque ID. Keep the jar private. Sessions expire after 30 minutes idle, 12 hours total or a server restart. Use a separate browser profile from untrusted loopback apps because cookies cross ports.

### Keep review progress across app restarts (opt-in)

[review-valkey](bin/review-valkey.kin) serves just the JSON review endpoint on port 8446. It uses a separate `stock-persistent` session cookie. The default `stock-server` still needs no external store.

Use a **dedicated standalone Valkey primary** with `maxmemory-policy noeviction`, verified TLS and its own password. Never share the public cache store, even through a DNS alias. Kin checks `CONFIG GET maxmemory-policy` and `ROLE` on each connection and needs `EVAL` for atomic session edits. An unavailable or evicting store returns 503 without cookie changes or an in-memory fallback. Check progress before retrying a write: a lost reply can hide a committed change.

After the HTTPS setup above, run `blood pkg add redis --dry-run` in the Kin checkout (expected exit 3). Back in Stock, inspect and build offline:

```sh
kin permissions bin/review-valkey.kin
kin build bin/review-valkey.kin
```

Replace `sessions.stock.example` in the source and grant with the test primary’s DNS name and rebuild. Use the disposable `$tls` identity above. Supply `STOCK_SESSION_PASSWORD` and a separate `STOCK_SESSION_CSRF_KEY` (32 random bytes in standard Base64) through the host’s secret manager. The grant names the variables, never their values.

```sh
./build/review-valkey --allow-https-listen=stock@127.0.0.1:8446 \
    --allow-tls-chain=stock="$tls/stock.pem" --allow-tls-key=stock="$tls/stock.key" \
    --allow-session=stock-persistent@127.0.0.1:8446 \
    --allow-session-valkey=stock-persistent:stock_demo_reviews:v1:STOCK_SESSION_PASSWORD:STOCK_SESSION_CSRF_KEY@https://127.0.0.1:8446=rediss://sessions.stock.example:6379
```

In the client terminal, reuse the `stock`, `client` and `stock_write` functions above with a fresh jar. Fetch proofs from the review endpoint itself:

```sh
base=https://127.0.0.1:8446
review=$base/reorder/review
jar=$(mktemp /dev/shm/stock-jar.XXXXXXXX) || exit 1
fetch_token() { client -H 'X-CSRF-Token: Fetch' -o /dev/null -w '%header{x-csrf-token}' "$review"; }
stock_write -X PATCH "$review"  # Coffee is next
# Stop and restart only review-valkey, then use the same jar:
client "$review"                # {"reviewed":1,"nextSku":"Coffee"}
stock_write -X DELETE "$review"
rm -f "$jar"
```

Keep the origin, session name, namespace, version and CSRF key stable across compatible restarts. Sessions still expire after 30 minutes idle or 12 hours total. For incompatible records or a changed review order, drain old instances and use a fresh version in both source and grant. Never reuse a retired namespace/version after a restore: old data could revive revoked sessions. This experimental setup covers app restarts, not loss of the primary.

## Cache a public stock summary

[stock-summary](bin/stock-summary.kin) serves `GET /summary` on a separate loopback listener. It caches a `StockSummary` for two seconds across connections. The summary comes from the synthetic ledger and is the same for everyone. This listener has no session, cookie or database access.

`#[MaxBytes(64)]` applies the catalog’s UTF-8 byte limit to each SKU in `reorder` and `aboveReserve`. The limit applies to the decoded value, so `é` and `\u00e9` each count as two bytes. The list as a whole can exceed 64 bytes.

Use the `http` package setup above. From the Stock project root, run:

```sh
kin permissions bin/stock-summary.kin
kin build bin/stock-summary.kin
./build/stock-summary --allow-http-listen=127.0.0.1:8086 \
    --allow-http-cache-read=stock@http://127.0.0.1:8086 \
    --allow-http-cache-write=stock@http://127.0.0.1:8086
```

In another terminal, make two requests, then let the entry expire. Use a cookie-free client: this listener rejects cookies and nonempty query strings with HTTP 400.

```sh
summary() { curl --noproxy '*' -si http://127.0.0.1:8086/summary; echo; }
summary
summary
sleep 3
summary
```

On a fresh server, `X-Stock-Cache` reads `miss`, `hit`, then `miss`. Reads do not extend the lifetime. A restart clears the cache. If the cache cannot store the result, the server still returns the computed summary with `uncached`.

```json
{"units":19,"reorder":["Cocoa","Coffee","Mint"],"aboveReserve":["Tea","Ginger"]}
```

### Share the summary through Valkey (opt-in)

[stock-summary-valkey](bin/stock-summary-valkey.kin) serves the same public JSON on port 8087. Use the local command above unless you need multiple listeners to share entries. Only this variant needs Valkey, a password and outbound TLS.

For an offline build, first cache `http` and `tls.awslc` as above and run `blood pkg add redis --dry-run` in the Kin compiler checkout. Blood 0.0.30 caches the package before reporting `authority approval required` (exit 3). Return to Stock to inspect and build without contacting a store:

```sh
kin permissions bin/stock-summary-valkey.kin
kin build bin/stock-summary-valkey.kin
```

`cache.stock.example` is a placeholder. To run with a test store, replace the DNS name in the source and grant below, rebuild and supply `STOCK_VALKEY_PASSWORD` through the host’s secret manager. The grant contains the variable name only. Blood’s experimental Redis client verifies the TLS hostname against system trust roots.

```sh
./build/stock-summary-valkey --allow-http-listen=127.0.0.1:8087 \
    --allow-http-cache-read=stock_demo_public@http://127.0.0.1:8087 \
    --allow-http-cache-write=stock_demo_public@http://127.0.0.1:8087 \
    --allow-http-valkey=stock_demo_public:v1:STOCK_VALKEY_PASSWORD@rediss://cache.stock.example:6379
```

`GET /summary` uses `kin:stock_demo_public:v1:summary` with a two-second lifetime. Give each environment its own cache name and bump `cacheVersion` and the grant version together when the JSON format changes. A read failure skips the write. On either read or write failure the handler returns the computed summary with `X-Stock-Cache: uncached`, without switching to a local cache.

## Build a reorder link

[reorder-link](bin/reorder-link.kin) prints a URL for the report's low-stock products. It uses a reserved example host and makes no network request or purchase.

```sh
kin build bin/reorder-link.kin
./build/reorder-link -- 'Zürich / West'
```

```text
https://supply.example/reorder/Z%C3%BCrich%20%2F%20West?sku=Cocoa&sku=Coffee&sku=Mint
```

Pass the warehouse name as plain text. `Url::appendSegment` keeps the slash inside one path segment. `Query::fromFields` preserves one `sku` field per product in the report's reorder priority, including the tie between Coffee and Mint.

Add `--preview` after the warehouse name to see the request and a simulated supplier response:

```sh
./build/reorder-link -- Basel --preview
```

```text
GET https://supply.example/reorder/Basel?sku=Cocoa&sku=Coffee&sku=Mint
Accept: text/plain

Simulated response: 200
Content-Type: text/plain; charset=utf-8

Reorder: Cocoa, Coffee, Mint
```

`Request::create` validates the GET request. `Response::text` builds the simulated UTF-8 response. Both messages stay in memory. The preview needs no additional grants.

## Check a supplier catalog (optional HTTPS)

[supplier-status](bin/supplier-status.kin) uses `Client::send` to request `GET https://supply.example/catalog`. It sends no credentials or ledger data. The host is reserved for examples, so don't expect a live response. Inspect and build it offline with libcurl development headers installed (`libcurl4-openssl-dev` on Debian):

```sh
kin permissions bin/supplier-status.kin
kin build bin/supplier-status.kin
```

Running `./build/supplier-status --allow-http=GET@https://supply.example` permits a real network attempt. The grant covers GET on every path and query at that exact origin. Without it, Kin exits with status 2 before the script runs. The stock report and reorder preview remain offline.

The command allows three seconds and up to 65,536 response body bytes. It prints only the HTTP status and exits 0 for 2xx or 1 for other responses. A request failure writes a diagnostic to stderr and exits 1.

### Try bearer authorization offline

[supplier-bearer](bin/supplier-bearer.kin) checks the same catalog with `Client::sendBearer`. It uses a dedicated demo name, `STOCK_DEMO_TOKEN`. Never supply a real credential. Both runs below deliberately exit 1 before DNS: the first reports a missing token and the second rejects a space in the synthetic value.

```sh
kin permissions bin/supplier-bearer.kin
kin build bin/supplier-bearer.kin
grant=--allow-http-bearer=STOCK_DEMO_TOKEN:GET@https://supply.example
env -i ./build/supplier-bearer "$grant"
env -i STOCK_DEMO_TOKEN='invalid example' ./build/supplier-bearer "$grant"
```

Kin requires the exact credential name, method and origin together. Separate HTTP and secret grants won't work. Within a script, a credential name can target only one origin, including its port. A valid token permits a real network attempt and can reach any path on that origin. The command prints only the status, including HTTP 401 or 403, and never retries anonymously.

## Pick a product for a blind count

[spot-check](bin/spot-check.kin) prints one ticket with a UUID, a six-digit hexadecimal tag and a SKU. It leaves the expected balance off the ticket so the person counting can record what they find first.

```sh
kin build bin/spot-check.kin
./build/spot-check --allow-random
```

`Random::int` selects an index from the ledger after replay. Sold-out Cocoa is eligible, but rejected Chai is absent. `Uuid::v4` identifies the ticket. `Random::bytes` supplies three immutable bytes for the short tag, which can repeat. Only this command needs `--allow-random`. It doesn't change the ledger.

## Convert a spot-check tag

[tag](bin/tag.kin) converts the six hex digits on a ticket to a scan code and back. It needs no random grant.

```sh
kin build bin/tag.kin
./build/tag -- encode 00AbFF   # AQCr_w
./build/tag -- decode AQCr_w   # 00abff
```

The scan code is unpadded Base64URL of version byte `01` followed by the three tag bytes. Encoding accepts either hex case. Decoding checks the version and length, then prints lowercase hex with leading zeros intact. Invalid input returns status 2 with empty stdout. Use the ticket UUID for identification: the scan code carries only the short tag.

If a scanner sends raw bytes, pipe one four-byte code to [tag-read](bin/tag-read.kin). This example sends `01 00 ab ff`, the bytes behind `AQCr_w`:

```sh
kin build bin/tag-read.kin
printf '\001\000\253\377' | ./build/tag-read --allow-stdin-bytes   # 00abff
```

Close the pipe after the fourth byte. A trailing newline counts as a fifth byte. Short, oversized or wrong-version codes return status 1 with empty stdout. Only `tag-read` needs `--allow-stdin-bytes`. The text grant `--allow-stdin` cannot replace it.

## Read bin assignments from a file

[bins-file](bin/bins-file.kin) requests one input named `bins`. Choose its path at launch. The [sample file](examples/bins.json) reproduces the demo report:

```sh
kin build bin/bins-file.kin
./build/bins-file --allow-read=bins=examples/bins.json
```

Use a trusted, regular UTF-8 JSON file of at most 65,536 bytes. Relative paths start in the launch directory. Kin rejects missing or extra grants, directories and final symlinks with status 2. Invalid content returns status 1 with a diagnostic on stderr. No stdin grant is needed.

## Read bin assignments from SQLite

[bins-sqlite](bin/bins-sqlite.kin) reads a standalone snapshot with `Sqlite::all<BinAssignment>`. The SQLite commands need Blood’s `bsqlite` package. Run `blood pkg add bsqlite --caps Clock,Fs,Random,Stdio --dry-run` from the Kin compiler directory to populate the SDK cache, then return here.

`bins-sqlite`, `live-bin`, `bin-pair`, `swap-bins` and both bin servers use `Query::table('bins')` for reads. Kin checks their filters, ordering and row fields against `database/migrations/warehouse` at compile time. The snapshot command now uses `--allow-sqlite-read=warehouse=PATH` instead of `--allow-sqlite-read=bins=PATH`. It still needs only snapshot access.

### Prepare a disposable warehouse

Run from the Stock project root on Linux. `kin migrate plan warehouse` shows the [warehouse migrations](database/migrations/warehouse) without opening a database. The first creates `bins` and an index on warehouse and SKU. The second creates the `bin_moves` audit table.

The [third migration](database/migrations/warehouse/0003_unique_bin_assignment.kin) adds a unique index on `(sku, warehouse)` without changing the earlier files. Coffee can have an assignment in both Zürich and Basel, but a second Zürich assignment fails even if the label differs or is `NULL`. If duplicates already exist, Kin reports `Constraint` and leaves the rows and migration history unchanged.

The [fourth migration](database/migrations/warehouse/0004_add_move_reason.kin) adds `reason` to `bin_moves`. Existing audit entries and new moves that omit the reason read as `unspecified`. An explicit reason is preserved, and `NULL` is rejected.

The [fifth migration](database/migrations/warehouse/0005_create_move_reviews.kin) links `move_reviews.move_id` to `bin_moves.id`. A unique index allows one review per move. Existing moves start out pending.

The [sixth migration](database/migrations/warehouse/0006_index_move_history.kin) indexes `bin_moves` by warehouse, SKU and descending move ID. This matches the warehouse filter and `sku ASC, id DESC` order in `history-by-sku`, so SQLite can read a warehouse’s moves in report order without a separate sort.

The [seventh migration](database/migrations/warehouse/0007_create_product_barcodes.kin) adds a shared product catalog. `products.sku` is a `stringId` of 1–64 UTF-8 bytes. `barcodes.sku` inherits that limit through `foreignStringId`. Each barcode has its own `stringId` of 1–32 bytes, so several codes can refer to one product. Existing bins and moves need no catalog entry.

The warehouse demos use [warehouse.py](examples/warehouse.py) to create a **new, empty WAL database** in a private temporary directory. It runs `kin migrate apply warehouse --allow-sqlite-migrate=warehouse=PATH` before loading the [sample rows](examples/bins.sql). Only the migration command gets that grant. The helper refuses a nonempty directory, so use a fresh fixture rather than an existing database.

The example below checks migration status with a live-read grant, then reads the closed database as a snapshot. It prints the same [report](expected.txt) as the default demo and removes the database on exit:

```sh
kin permissions bin/bins-sqlite.kin
kin build bin/bins-sqlite.kin
kin migrate plan warehouse
(
    set -e
    dir=$(mktemp -d)
    trap 'rm -f "$dir/bins.db" "$dir/bins.db-wal" "$dir/bins.db-shm"; rmdir "$dir"' EXIT
    python3 examples/warehouse.py "$dir/bins.db"
    kin migrate status warehouse --allow-sqlite-live-read=warehouse="$dir/bins.db"
    # applied 1 create_bins
    # applied 2 create_bin_moves
    # applied 3 unique_bin_assignment
    # applied 4 add_move_reason
    # applied 5 create_move_reviews
    # applied 6 index_move_history
    # applied 7 create_product_barcodes
    chmod 400 "$dir/bins.db"
    ./build/bins-sqlite --allow-sqlite-read=warehouse="$dir/bins.db"
)
```

The query binds `Zürich` as the warehouse, so Basel’s Coffee row stays out. A missing SKU defaults to `Main`, SQL `NULL` means `Unassigned`, and the text `0` stays `0`. Duplicate SKUs in the selected warehouse, invalid rows or more than 1,000 matches fail the whole report with status 1.

Use a trusted, closed snapshot of at most 64 MiB, never a live database. Neither the snapshot nor its parent directory may be group- or world-writable. Kin rejects invalid grants, symlinks and snapshots with `-wal`, `-shm` or `-journal` siblings with status 2. The HTTPS server still uses the demo ledger and needs no SQLite grant.

### Scan a barcode and page through products

[scan-barcode](bin/scan-barcode.kin) uses `join(BarcodeRelation::Product)`. The `#[BelongsTo]` relationship follows the string foreign key from `barcodes.sku` to `products.sku`. The scanner compares the code exactly, including leading zeroes and case. Try these lookups from the project root:

```sh
kin build bin/scan-barcode.kin
kin permissions bin/catalog.kin
kin build bin/catalog.kin
kin permissions bin/barcode-sheet.kin
kin build bin/barcode-sheet.kin
(
    set -e
    dir=$(mktemp -d)
    trap 'rm -f "$dir/bins.db" "$dir/bins.db-wal" "$dir/bins.db-shm"; rmdir "$dir"' EXIT
    python3 examples/warehouse.py "$dir/bins.db"
    live="--allow-sqlite-live-read=warehouse=$dir/bins.db"
    ./build/scan-barcode "$live" -- 00042  # Coffee: House blend
    ./build/scan-barcode "$live" -- 00043  # Coffee: House blend
    ./build/scan-barcode "$live" -- 42     # Mint: Peppermint tea
    ./build/scan-barcode "$live" -- --batch '["00042","42","00042"]'
    # ["Coffee","Mint","Coffee"]
    ./build/catalog "$live" -- sku
    ./build/catalog "$live" -- sku --backward
    ./build/catalog "$live" -- name
    ./build/catalog "$live" -- name --backward
    ./build/catalog "$live" -- barcoded
    # Coffee: House blend
    # Mint: Peppermint tea
    ./build/catalog "$live" -- barcoded --backward
    ./build/catalog "$live" -- --barcode 00042
    # Tea: Breakfast tea
    # Cocoa: Cocoa powder
    # Coffee: House blend [match]
    # Coffee-Decaf: House blend
    # Mint: Peppermint tea
    ./build/catalog "$live" -- --barcode 00042 --backward
    ./build/catalog "$live" -- --warehouse Zürich
    # Cocoa: Cocoa powder
    # Coffee: House blend
    # Mint: Peppermint tea
    ./build/catalog "$live" -- --warehouse Zürich Cocoa          # Cocoa: Cocoa powder
    ./build/catalog "$live" -- --warehouse Zürich 'House blend'  # Coffee: House blend
    ./build/catalog "$live" -- --warehouse Basel 'Cocoa powder'  # No match
    ./build/catalog "$live" -- --warehouses '["Zürich","Basel"]' 'House blend'
    # Coffee: House blend
    ./build/catalog "$live" -- --warehouses '[]'  # No products selected
    ./build/barcode-sheet "$live" --allow-sqlite-read-scope=warehouse
    ./build/barcode-sheet "$live" --allow-sqlite-read-scope=warehouse -- --from 42
    ./build/barcode-sheet "$live" --allow-sqlite-read-scope=warehouse -- --matching-from 42
)
```

Only the fixture creates products. The scanner and catalog need live-read access alone. An unknown barcode exits with status 1. An empty code or one longer than 32 bytes exits with status 2.

`--batch` accepts a JSON array of 1 to 32 scans. `Json::decode<List<String>>` checks the array length (`minCount: 1, maxCount: 32`) before checking each decoded barcode (`maxBytes: 32`). The scanner also rejects empty strings before any lookup. `Json::encode` checks each returned SKU against the catalog’s 64-byte limit. The output preserves scan order and repeats. Each lookup reads the latest committed data independently. If any scan fails, the command prints no partial array.

[catalog](bin/catalog.kin) reads two products per page in `sku`, `name` and `barcoded` modes. In `sku` order, `Sqlite::livePage` returns a `StringPage<Product>` for forward reads. Its `next` is the last SKU to pass as `after`, or `null` when finished. In `name` order, a `StringIdCursor<String>` carries both name and SKU so two products called `House blend` can straddle a page boundary without skipping either one.

`--backward` starts with `before: null` and follows `previous`. Each page stays in ascending order. For example, `name --backward` prints `Coffee-Decaf` and `Mint`, then `Cocoa` and `Coffee`, then `Tea`. Each page is a fresh live read, so concurrent edits can change later results.

`barcoded` lists only products with at least one barcode. It joins `barcodes` to `products` through the SKU foreign key and selects distinct product SKUs and names. Coffee’s two codes (`00042` and `00043`) take one slot, leaving room for Mint on the first page. The cursor uses `products.sku`, so adding more codes for Coffee never pushes Coffee onto another page. Use the barcode sheet below to see the codes themselves.

`--barcode CODE` keeps the full catalog and marks the product that owns the exact code. `00042` marks Coffee, `42` marks Mint and an unknown code leaves every row unmarked. Use 1–32 UTF-8 bytes. The `leftJoin` uses `onValue` on the barcode primary key, so each product has at most one match. The two-row pages use `products.name` and `products.sku` together. With `--backward`, Coffee-Decaf starts the first page and Coffee ends the next one, even though both have the same name.

`--warehouse Zürich` lists catalog products with a bin record in Zürich, even when the label is null. Bins can exist before their products, so `bins.sku` has no foreign key. `lookup('products', 'bins.sku', 'products.sku')` uses the leading column of the `bins_sku_warehouse` index and the product primary key. Bins without an exact catalog match drop out. An imported `coffee` won't match `Coffee`.

Add an exact SKU or product name after the warehouse to narrow the list. `whereAnyOf` groups `bins.sku` and `products.name` under the same warehouse filter. Searching Zürich for `House blend` returns Coffee once: the Basel bin is outside the warehouse and Coffee-Decaf has no bin in Zürich. `kin permissions` shows both alternatives under `predicateGroups`.

Use `--warehouses` with a JSON array of up to 32 nonempty names to search several warehouses together. `whereIn` selects their bins; `[]` matches nothing. `distinct()` compares the projected SKU and name, so Coffee appears once even though both warehouses stock it. If Basel adds Coffee-Decaf, the same `House blend` search returns both SKUs.

Both warehouse modes read 100 distinct products per page and resume after the last `products.sku` until the catalog ends. Each page is a fresh live read. If a later page fails, the command exits with status 1 and leaves earlier pages in the output.

### Print one line per product

The [barcode sheet](bin/barcode-sheet.kin) uses its extra read-scope grant to read every page from the same snapshot. Inside `Sqlite::readTransaction`, `$tx->page()` reads 100 products at a time in SKU order. `with()` loads matching codes for each page in one additional query. Without a filter the sheet prints:

```text
Cocoa: No barcode
Coffee: 00042, 00043
Coffee-Decaf: No barcode
Mint: 42
Tea: No barcode
```

Both filters start at the supplied code, inclusive, and compare codes as text. Coffee’s `00042` and `00043` sort before `42`.

- `--from 42` keeps every product. Mint prints `42` and the other four products print `No matching barcode`.
- `--matching-from 42` prints only `Mint: 42`. `withWhereHas()` filters products before paging and loads only qualifying codes. For example, `--matching-from 00043` prints `Coffee: 00043` and `Mint: 42`. A lower bound of `43` produces an empty sheet.

The sheet accepts **1,000 products and matching barcodes combined**, with at most **400 matching barcodes** across all pages. For example, 600 products with 400 matching codes fit exactly. The lookahead row that tells Kin another page exists does not count toward the limit. Exceeding either limit exits with status 1 before the command prints any rows.

### Pick by destination or by SKU

[pick-lists](bin/pick-lists.kin) reads a batch from a [separate picking database](database/migrations/picking/0001_create_pick_lists.kin). The outer `with()` loads each list’s lines in ID order. The inner `with()` follows `BelongsTo` to the product for each line. Zürich and Basel both need Coffee, so the report reads that product once and prints the right quantity on each list.

For a trip through the shelves, [pick-queue](bin/pick-queue.kin) puts all lines for the same SKU together. It starts at `pick_lines` and chains two `with()` calls. One follows `sku` to the product and the other follows `list_id` to the destination. Bern has no lines, so it stays out of the queue.

To estimate the work without loading individual lines, [pick-counts](bin/pick-counts.kin) names two counts in one `withCount()` call. `total` counts every line on a list. `large` counts only lines with more than 10 units. Zürich has two lines, but only the 11-unit Coffee line qualifies. Bern stays in the report with two zeroes.

For the quantity to pack, run `pick-counts` with `-- --units`. One `withAggregate()` call returns the line count and the sum of `units`. Zürich’s two lines add up to 21 units. Bern has zero lines, so SQLite returns a null sum and the report prints `No items`.

For a quick check, `-- --flags` uses `withExists()` to ask whether a list has any lines and whether any one line exceeds 10 units. Empty lists show `No items`. Two lines of 6 units each still give `Standard pick`; a single line of 11 gives `Large pick`.

To decide what to pick first, use `-- --priority`. `withAggregate()` computes the large-pick flag and total units. `havingNotNull('units')` drops empty lists. Large picks come first, then standard picks. Within each group, higher totals come first and the lower list ID breaks ties. For example, one line of 11 units takes priority over two lines of 10.

Run all three reports from the project root. The example creates a temporary database and uses [add-pick-line](bin/add-pick-line.kin) to append each item through `PickRelation::Lines->create()`. The list ID supplies the foreign key. `$tx->insertGetId()` returns the new line ID, which the command prints after commit. Adding the same SKU again creates a distinct line. The writer needs only the `picking` write grant.

```sh
kin permissions bin/add-pick-line.kin
kin build bin/add-pick-line.kin
kin permissions bin/pick-lists.kin
kin build bin/pick-lists.kin
kin permissions bin/pick-queue.kin
kin build bin/pick-queue.kin
kin permissions bin/pick-counts.kin
kin build bin/pick-counts.kin
python3 - <<'PY'
import sqlite3, subprocess, tempfile
from pathlib import Path

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'picks.db'
    path.touch(mode=0o600)
    db = sqlite3.connect(path)
    db.execute('PRAGMA journal_mode=WAL')
    db.close()
    subprocess.run(['kin', 'migrate', 'apply', 'picking', f'--allow-sqlite-migrate=picking={path}'], check=True)
    db = sqlite3.connect(path)
    db.executescript("""
        PRAGMA foreign_keys=ON;
        INSERT INTO products VALUES ('Coffee', 'House blend'), ('Mint', 'Peppermint tea');
        INSERT INTO pick_lists VALUES (1, 'Zürich'), (2, 'Bern'), (3, 'Basel');
    """)
    db.close()
    add = ['./build/add-pick-line', f'--allow-sqlite-write=picking={path}', '--']
    for line in [('1', 'Coffee', '11'), ('1', 'Mint', '10'), ('3', 'Coffee', '2')]:
        subprocess.run([*add, *line], check=True)
    live = f'--allow-sqlite-live-read=picking={path}'
    for command in ['pick-lists', 'pick-queue']:
        subprocess.run([f'./build/{command}', live, '--allow-sqlite-read-scope=picking'], check=True)
    subprocess.run(['./build/pick-counts', live], check=True)
    subprocess.run(['./build/pick-counts', live, '--', '--units'], check=True)
    subprocess.run(['./build/pick-counts', live, '--', '--flags'], check=True)
    subprocess.run(['./build/pick-counts', live, '--', '--priority'], check=True)
PY
```

```text
Added pick line 1 to list 1
Added pick line 2 to list 1
Added pick line 3 to list 3
List 1: Zürich
  11 × Coffee: House blend
  10 × Mint: Peppermint tea
List 2: Bern
  No items
List 3: Basel
  2 × Coffee: House blend
11 × Coffee: House blend → List 1: Zürich
2 × Coffee: House blend → List 3: Basel
10 × Mint: Peppermint tea → List 1: Zürich
List 1: Zürich | Lines: 2 | Over 10 units: 1
List 2: Bern | Lines: 0 | Over 10 units: 0
List 3: Basel | Lines: 1 | Over 10 units: 0
List 1: Zürich | Lines: 2 | Units: 21
List 2: Bern | Lines: 0 | Units: No items
List 3: Basel | Lines: 1 | Units: 2
List 1: Zürich | Large pick
List 2: Bern | No items
List 3: Basel | Standard pick
List 1: Zürich | Large pick | Units: 21
List 3: Basel | Standard pick | Units: 2
```

`kin permissions` shows `lines` and `lines.product` for the nested report, and `product` and `list` for the queue. Both commands run at most three queries in one snapshot and accept up to 256 lines. The destination report counts all lists toward its 100-list limit. The queue counts only distinct lists referenced by a line. If either limit is exceeded, that command exits with status 1 before printing any rows.

All `pick-counts` modes need only live-read access. `kin permissions` shows the default counts under `relationshipCounts` and the other modes under `relationshipAggregates`. For `--priority`, it also shows `having` and `orderBy`. Each mode accepts up to 100 matching lists with no 256-line limit. A 101st nonempty list fails the priority report before it prints anything.

### Find suppliers for each SKU

[suppliers](bin/suppliers.kin) reads a separate [sourcing database](database/migrations/sourcing/0001_create_supplier_catalog.kin). `#[BelongsToMany('offers.sku', 'offers.supplier_id')]` links each product to its suppliers through `offers`. A supplier can serve multiple products, but each SKU and supplier pair has just one offer. Pick lines can repeat a SKU on the same list, so this uniqueness rule belongs only in sourcing.

```sh
kin permissions bin/suppliers.kin
kin build bin/suppliers.kin
kin permissions bin/offer.kin
kin build bin/offer.kin
kin permissions bin/sync-shortlist.kin
kin build bin/sync-shortlist.kin
kin permissions bin/sync-offers.kin
kin build bin/sync-offers.kin
python3 - <<'PY'
import sqlite3, subprocess, tempfile
from pathlib import Path

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'catalog.db'
    path.touch(mode=0o600)
    db = sqlite3.connect(path)
    db.execute('PRAGMA journal_mode=WAL')
    db.close()
    subprocess.run(['kin', 'migrate', 'apply', 'sourcing', f'--allow-sqlite-migrate=sourcing={path}'], check=True)
    db = sqlite3.connect(path)
    db.executescript("""
        PRAGMA foreign_keys=ON;
        INSERT INTO products VALUES ('Tea'), ('Coffee'), ('Mint');
        INSERT INTO suppliers VALUES (20, 'Alpine', 'CH'), (3, 'Riva', 'IT'), (7, 'Berg', 'CH');
        INSERT INTO offers (sku, supplier_id, min_units) VALUES
            ('Coffee', 20, 12), ('Tea', 20, 4), ('Coffee', 3, 6);
    """)
    db.close()
    command = ['./build/suppliers', f'--allow-sqlite-live-read=sourcing={path}',
               '--allow-sqlite-read-scope=sourcing']
    subprocess.run(command, check=True)
    subprocess.run([*command, '--', '--swiss', '6'], check=True)
    subprocess.run([*command, '--', '--swiss-coverage', '6'], check=True)
    subprocess.run([*command, '--', '--swiss-matches', '6'], check=True)
    subprocess.run([*command, '--', '--swiss-summary', '6'], check=True)

    offer = ['./build/offer', f'--allow-sqlite-write=sourcing={path}', '--']
    subprocess.run([*offer, 'attach', 'Mint', '20', '5'], check=True)
    subprocess.run([*offer, 'update', 'Mint', '20', '6'], check=True)
    subprocess.run([*offer, 'update', 'Mint', '20', '6'], check=True)
    subprocess.run([*command, '--', '--swiss-matches', '6'], check=True)
    subprocess.run([*offer, 'detach', 'Mint', '20'], check=True)
    subprocess.run([*offer, 'detach', 'Mint', '20'], check=True)
    subprocess.run([*offer, 'update', 'Mint', '20', '7'], check=True)

    shortlist = ['./build/sync-shortlist', f'--allow-sqlite-write=sourcing={path}',
                 '--allow-sqlite-transaction-read=sourcing', '--', 'Coffee']
    for ids in ['[20,3]', '[3,20]', '[20]']:
        subprocess.run([*shortlist, ids], check=True)
    subprocess.run([*shortlist, '[3]', '--add'], check=True)
    subprocess.run([*shortlist, '[3]', '--add'], check=True)
    subprocess.run([*shortlist, '[3,7]', '--toggle', '[3]'], check=True)

    offers = ['./build/sync-offers', f'--allow-sqlite-write=sourcing={path}',
              '--allow-sqlite-transaction-read=sourcing', '--', 'Coffee', '[20,7]', '8']
    subprocess.run(offers, check=True)
    subprocess.run(offers, check=True)
    subprocess.run([*offers, '--replace'], check=True)

    pairs = '[{"supplier_id":20,"min_units":12},{"supplier_id":3,"min_units":6}]'
    individual = ['./build/sync-offers', f'--allow-sqlite-write=sourcing={path}',
                  '--allow-sqlite-transaction-read=sourcing', '--', 'Coffee', pairs, '--individual']
    subprocess.run(individual, check=True)
    subprocess.run([*individual, '--replace'], check=True)
    subprocess.run(command, check=True)
PY
```

The first command lists all suppliers in ID order, so Riva (3) comes before Alpine (20). `#[Pivot] public Offer $offer;` attaches the minimum order to each SKU and supplier pair. The same supplier, Alpine, requires 12 units for Coffee and only 4 for Tea:

```text
Coffee: Riva (IT, min 6), Alpine (CH, min 12)
Mint: No supplier
Tea: Alpine (CH, min 4)
```

The second command looks for Swiss suppliers for an order of six units per SKU. `where('country', 'CH')` checks the supplier. `wherePivot('min_units', '<=', $units)` checks each offer. Riva meets the quantity but is in Italy:

```text
Coffee: No matching supplier
Mint: No matching supplier
Tea: Alpine (CH, min 4)
```

Pass a positive integer after `--swiss`. At `12`, Alpine also qualifies for Coffee. Matching suppliers appear in order of minimum quantity, then name, then ID. Both modes use `with()` to keep every product, even those with no matching offers.

The third command, `--swiss-coverage 6`, lists SKUs without loading supplier details. `whereHas()` and `whereDoesntHave()` split the products in one snapshot. Each test puts both conditions on the same offer. Coffee stays uncovered because Alpine’s country and Riva’s minimum cannot be combined.

```text
Covered: Tea
Uncovered: Coffee, Mint
```

Each group accepts up to 100 SKUs and prints `None` when empty. Multiple qualifying offers still list a SKU only once. An offer pointing to a missing supplier does not count toward coverage. In contrast, loading supplier details fails if a selected offer points to a missing supplier.

The fourth command, `--swiss-matches 6`, uses `withWhereHas()` to select only SKUs with a qualifying offer and load just their qualifying suppliers:

```text
Tea: Alpine (CH, min 4)
```

`--swiss-matches` filters products before paging. If no products qualify, the command prints nothing. A SKU with only missing suppliers drops out. If a SKU qualifies through another offer, a missing supplier on any offer within the quantity limit fails the entire report.

The default, `--swiss` and `--swiss-matches` reports use `$tx->page()` to read 100 SKUs at a time in SKU order from one snapshot. Each page loads complete supplier lists. The whole report accepts up to **1,000 products and matching offers combined**, including at most **400 matching offers**. A supplier that qualifies for two SKUs counts twice. If any page fails or either limit is exceeded, the command exits with status 1 without printing any rows.

Use `--swiss-summary 6` to see whether increasing the order would help:

```text
Coffee: Eligible: 0 | Minimum: 12
Mint: Eligible: 0 | No Swiss supplier
Tea: Eligible: 1 | Minimum: 4
```

`withAggregate()` counts Swiss suppliers that accept six units and uses `minPivot('min_units')` across **all** Swiss offers for each SKU. Coffee needs 12 units even though Riva accepts six in Italy. Mint has no Swiss offer at any quantity. Both metrics ignore offers with missing suppliers. The summary accepts up to 100 products without loading supplier lists or applying the 400-offer limit.

### Add, update or remove one offer

The example uses [offer](bin/offer.kin) to add Alpine to Mint, raise the minimum from five to six units and repeat the update. After removing the offer, it tries to update the missing pair:

```text
Offers changed: 1
Offers matched: 1
Offers matched: 1
Mint: Alpine (CH, min 6)
Tea: Alpine (CH, min 4)
Offers changed: 1
Offers changed: 0
Offers matched: 0
```

`update SKU SUPPLIER_ID MIN_UNITS` uses `updateExistingPivot()` to set a minimum of 1 to 9999 units. It reports **one match even when the minimum is unchanged**. A missing pair returns zero and stays absent.

`attach SKU SUPPLIER_ID MIN_UNITS` requires an existing product and supplier and a minimum of 1 to 9999 units. A duplicate pair fails without replacing the original minimum. `detach SKU SUPPLIER_ID` succeeds with zero changes if the pair is absent. Each call uses the `sourcing` write grant, allows at most one change and leaves the supplier’s other offers intact.

### Choose suppliers to ask for quotes

[sync-shortlist](bin/sync-shortlist.kin) takes a JSON array of 1 to 128 distinct supplier IDs. By default it replaces one SKU’s **complete shortlist**, removing omitted suppliers. Use `--add` to keep omitted suppliers. The example shortlists Alpine and Riva for Coffee, repeats the same set in reverse order, then keeps only Alpine. It adds Riva back twice, then swaps Riva for Berg while keeping Alpine:

```text
Shortlist: 2 added, 0 removed
Shortlist: 0 added, 0 removed
Shortlist: 0 added, 1 removed
Shortlist: 1 added, 0 removed
Shortlist: 0 added, 0 removed
Shortlist: 1 added, 1 removed
```

`Coffee '[3,7]' --toggle '[3]'` tells Kin that only Riva (3) was selected among those two suppliers. `toggle()` removes Riva and adds Berg (7) only if that still holds. Replaying the same command now fails without changing the shortlist. Pass the distinct subset you saw attached, or `[]` if none were attached. After an uncertain outcome, check the stored shortlist before deciding what to do next.

`syncWithoutDetaching()` checks only the requested IDs, so `--add` works even when the shortlist already exceeds 128 entries. Full replacement with `sync()` requires at most 128 existing entries and can remove 128 and add 128 in one transaction.

All three modes need the `sourcing` write and transaction-read grants. They write only to [quote_shortlists](database/migrations/sourcing/0002_create_quote_shortlists.kin), send no requests and leave offers and their minimums intact. An empty target list, duplicate ID, missing supplier or oversized input leaves the previous shortlist unchanged.

### Set one minimum for several suppliers

[sync-offers](bin/sync-offers.kin) takes a SKU, a JSON array of 1 to 128 distinct supplier IDs and a shared minimum of 1 to 9999 units. `Coffee '[20,7]' 8` uses `upsertPivotValues()` to lower Alpine’s minimum to eight and add Berg at eight. Riva keeps its six-unit offer. Repeating the command counts both existing offers as matches even though neither value changes.

**`--replace` removes omitted offers for that SKU.** The last call uses `syncWithPivotValues()` to keep Alpine and Berg and remove Riva:

```text
Offers: 1 added, 1 matched, 0 removed
Offers: 0 added, 2 matched, 0 removed
Offers: 0 added, 2 matched, 1 removed
```

Both modes use one `Offer` record and require the `sourcing` write and transaction-read grants. Only replacement limits the existing set to 128 offers. A missing supplier rolls back the entire batch. Neither mode changes other SKUs or quote shortlists.

### Set a different minimum per supplier

With `--individual`, pass 1 to 128 objects with `supplier_id` and `min_units` instead of an ID list and a shared minimum. Each ID must appear once. `upsertPivots()` restores Alpine’s minimum of 12 and adds Riva at six, keeping Berg. Adding `--replace` calls `syncPivots()` with the same two pairs, so both count as matches and Berg drops out. Tea’s offer from Alpine stays at four.

```text
Offers: 1 added, 1 matched, 0 removed
Offers: 0 added, 2 matched, 1 removed
Coffee: Riva (IT, min 6), Alpine (CH, min 12)
Mint: No supplier
Tea: Alpine (CH, min 4)
```

## Import bin assignments

[import-bins](bin/import-bins.kin) reads a JSON array from stdin for one warehouse. Each row needs a string `sku` and a string or `null` `label`. `#[TrimAscii]` strips surrounding ASCII whitespace from both strings before validation. The command trims the warehouse argument separately. Blank strings fail validation. Use `null` for an unassigned bin.

`#[MaxCodePoints(65536)]` checks the trimmed strings without narrowing the existing 65,536-byte limit on the whole document. Padding still counts toward that byte limit. Trimming is specific to bin imports: receipt snapshots preserve padded SKUs exactly.

`Json::validateEach<BinInput>()` checks each row’s fields before running its blank-value checks. A single batch can report both kinds of error in input order. `JsonIssue::fromJson()` maps blank values to `/sku` or `/label` and keeps the zero-based row index. For example, `/2/label` identifies the third row’s label without exposing the validator name. If any row fails, neither mode writes any rows.

The command accepts up to 65,536 bytes and 85 rows. Each row binds three columns, so 85 rows use 255 of Kin’s 256 bindings. Both modes use one statement with `maxChanges: 85`. An empty array imports zero rows.

By default, `insertMany` rolls back the batch if a SKU already exists in that warehouse. Pass `--upsert` after the warehouse name to insert new assignments and update only `label` on an existing `(sku, warehouse)` pair. A `null` label clears the assignment. Upsert rejects repeated SKUs in the input after trimming, so row order cannot decide which label wins.

Run from the project root with the SQLite setup above. After checking the validation errors and importing Tea and Oats, the example tries to add Ginger before a conflicting Coffee row. It checks that the default import rolled back, then retries with `--upsert` and verifies that Basel’s Coffee stayed untouched.

```sh
kin permissions bin/import-bins.kin
kin build bin/import-bins.kin
python3 - <<'PY'
import sqlite3, subprocess, tempfile

with tempfile.TemporaryDirectory() as directory:
    path = directory + '/bins.db'
    subprocess.run(['python3', 'examples/warehouse.py', path], check=True)
    cmd = ['./build/import-bins', '--allow-stdin', f'--allow-sqlite-write=warehouse={path}', '--', 'Zürich']
    invalid = '[{"sku":" ","label":null},{"sku":7},{"sku":"Tea","label":" "},{"sku":"Oats","label":null}]'
    rejected = subprocess.run(cmd, input=invalid, text=True, capture_output=True)
    assert rejected.returncode == 1 and not rejected.stdout
    assert rejected.stderr.splitlines() == [
        '/0/sku: must not be blank', 'Wrong type at /1/sku',
        'Missing field at /1/label', '/2/label: must not be blank']
    subprocess.run(cmd, input='[{"sku":" Tea ","label":" A-4 "},{"sku":"Oats","label":null}]',
                   text=True, check=True)
    batch = '[{"sku":"Ginger","label":"C-2"},{"sku":" Coffee ","label":"X"}]'
    conflict = subprocess.run(cmd, input=batch, text=True, capture_output=True)
    assert conflict.returncode == 1 and 'rolled back' in conflict.stderr
    db = sqlite3.connect(path)
    assert db.execute('SELECT sku, label FROM bins WHERE warehouse = ? ORDER BY sku', ('Zürich',)).fetchall() == [
        ('Cocoa', None), ('Coffee', 'Zürich / B-12'), ('Mint', '0'), ('Oats', None), ('Tea', 'A-4')]
    subprocess.run([*cmd, '--upsert'], input=batch, text=True, check=True)
    assert db.execute("SELECT warehouse, sku, label FROM bins WHERE sku IN ('Coffee','Ginger') ORDER BY warehouse, sku").fetchall() == [
        ('Basel', 'Coffee', 'Basel / A-3'), ('Zürich', 'Coffee', 'X'), ('Zürich', 'Ginger', 'C-2')]
    db.close()
PY
```

### Correct a small bin form

[assign-bins](bin/assign-bins.kin) reads a URL-encoded form from stdin for one warehouse. Use consecutive indices starting at zero. `#[Count(min: 1, max: 8)]` allows up to eight pairs of required fields. The form trims ASCII whitespace from each SKU and label, then checks `#[Distinct(by: 'sku')]` without changing case. Blank values fail. Use the JSON importer above for null labels or batches of up to 85 rows.

Inspect the rules without running the command or opening a database. `kin inputs` lists every loaded `#[Input]` record. `validationRoot` marks direct targets of checked `Fields->validate<T>()` calls, not whether those calls run. This command has one root, `BinForm`. Follow its row reference to include `BinLine` and skip the unrelated `MovePagination` declaration:

```sh
kin inputs --no-dev bin/assign-bins.kin | python3 -c '
import json, sys
records = {r["record"]: r for r in json.load(sys.stdin)}
form, = (r for r in records.values() if r["validationRoot"])
rows = [records[f["record"]] for f in form["fields"] if "record" in f]
print(json.dumps([form, *rows], indent=2))'
```

In `BinForm`, `bins[*]` shows the row count and `distinctBy: sku`. Follow its `record` to `BinLine` for `TrimAscii` and the limits of 64 code points per SKU and 128 per label. Replace `*` with a numeric index when submitting a field, for example `bins[0][sku]`.

To find where the command validates `BinForm`, list the calls Kin checked:

```sh
kin inputs --no-dev --sites bin/assign-bins.kin | python3 -m json.tool
```

The `fields` entry points to `validate<BinForm>()` in `bin/assign-bins.kin`. Its line and column start at 1. The `json` entry points to `Json::decode` in `src/Stock/helpers.kin`. Kin checks that shared helper even though this form command never calls it.

This example submits `Coffee` twice with different labels. `ValidationErrors::collect()` returns the validated form or a typed failure. The command prints both field paths and their `not_distinct` codes without echoing submitted values. Nothing changes until the second SKU is corrected to `coffee`. The command then updates one row and inserts another in a single upsert.

```sh
kin permissions bin/assign-bins.kin
kin build bin/assign-bins.kin
python3 - <<'PY'
import sqlite3, subprocess, tempfile
from urllib.parse import urlencode

with tempfile.TemporaryDirectory() as directory:
    path = directory + '/bins.db'
    subprocess.run(['python3', 'examples/warehouse.py', path], check=True)
    cmd = ['./build/assign-bins', '--allow-stdin', f'--allow-sqlite-write=warehouse={path}', '--', 'Zürich']
    fields = {'bins[0][sku]': ' Coffee ', 'bins[0][label]': ' A-1 ',
              'bins[1][sku]': 'Coffee', 'bins[1][label]': 'B-2'}
    db = sqlite3.connect(path)
    before = db.execute('SELECT * FROM bins ORDER BY warehouse, sku').fetchall()
    bad = subprocess.run(cmd, input=urlencode(fields), text=True, capture_output=True)
    assert bad.returncode == 1
    assert bad.stderr.splitlines() == ['bins[0][sku]: not_distinct', 'bins[1][sku]: not_distinct']
    assert db.execute('SELECT * FROM bins ORDER BY warehouse, sku').fetchall() == before
    fields['bins[1][sku]'] = 'coffee'
    subprocess.run(cmd, input=urlencode(fields), text=True, check=True)
    assert db.execute("SELECT warehouse, sku, label FROM bins WHERE sku IN ('Coffee','coffee') ORDER BY warehouse, sku").fetchall() == [
        ('Basel', 'Coffee', 'Basel / A-3'), ('Zürich', 'Coffee', 'A-1'), ('Zürich', 'coffee', 'B-2')]
    db.close()
PY
```

## Look up, move or swap live bin assignments

[live-bin](bin/live-bin.kin) looks up one warehouse and SKU with `Sqlite::liveOne<BinLabel>`. Each call sees the latest committed label, even while another connection has a pending move. SQL `NULL` prints `Unassigned` and the text `0` prints `0`. Missing or duplicate assignments exit with status 1.

The lookup requires `--allow-sqlite-live-read=warehouse=PATH`. Snapshot, write and transaction-read grants cannot replace it. The command can only select data, though SQLite may open the database for locking and update the shared-memory file.

[bin-pair](bin/bin-pair.kin) reports two distinct SKUs in the same warehouse. It runs one lookup per SKU inside `Sqlite::readTransaction`, so a swap that commits between queries cannot mix old and new labels. If either assignment is missing or duplicated, the command prints no partial report and exits with status 1.

Run `./build/bin-pair --allow-sqlite-live-read=warehouse=PATH --allow-sqlite-read-scope=warehouse -- Zürich Coffee Mint`. The live grant identifies the database. The scope grant names that same database without a path and allows both queries to share a snapshot. No write grant is needed.

[move-bin](bin/move-bin.kin) takes a warehouse, SKU, current label and new label. Kin checks the three `where` filters and `update(label: $to)` against the warehouse migrations at compile time. The command binds all four values in one `UPDATE`. If the stored label no longer matches, the command leaves it alone. `maxChanges: 1` includes foreign-key cascades. If a second row would change, Kin rolls back the entire move.

[swap-bins](bin/swap-bins.kin) takes a warehouse and two SKU/label pairs. Each `$tx->execute` takes a typed `Query::table('bins')` update that must match exactly one row. The two updates share a single `maxChanges: 2` limit on `Sqlite::transaction`. If Mint’s label is stale, the transaction undoes Coffee’s update too.

Before committing, `swap-bins` reads each pending label with `$tx->one<BinLabel>` using just the warehouse and SKU. Kin checks both updates and the read against the warehouse migrations. A missing row, failed read or unexpected label rolls back both updates. Only the outer `Ok` confirms the swap.

On Linux with `/proc/self/fd`, use the `bsqlite` setup above. This example creates a local database in write-ahead logging (WAL) mode, moves Zürich’s Coffee, then swaps its new label with Mint’s. Python removes the private directory and database on exit.

```sh
kin permissions bin/live-bin.kin
kin build bin/live-bin.kin
kin permissions bin/bin-pair.kin
kin build bin/bin-pair.kin
kin permissions bin/move-bin.kin
kin build bin/move-bin.kin
kin permissions bin/swap-bins.kin
kin build bin/swap-bins.kin
python3 - <<'PY'
import sqlite3, subprocess, tempfile
from pathlib import Path

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'warehouse.db'
    subprocess.run(['python3', 'examples/warehouse.py', path], check=True)
    grant = f'--allow-sqlite-write=warehouse={path}'
    live = f'--allow-sqlite-live-read=warehouse={path}'
    lookup = ['./build/live-bin', live, '--', 'Zürich', 'Coffee']
    pair = [
        './build/bin-pair', live, '--allow-sqlite-read-scope=warehouse', '--',
        'Zürich', 'Coffee', 'Mint',
    ]
    assert subprocess.check_output(lookup, text=True) == 'Zürich / B-12\n'
    subprocess.run([
        './build/move-bin', grant, '--',
        'Zürich', 'Coffee', 'Zürich / B-12', 'Zürich / C-7',
    ], check=True)
    assert subprocess.check_output(pair, text=True) == 'Coffee: Zürich / C-7\nMint: 0\n'
    subprocess.run([
        './build/swap-bins', grant, '--allow-sqlite-transaction-read=warehouse', '--',
        'Zürich', 'Coffee', 'Zürich / C-7', 'Mint', '0',
    ], check=True)
    assert subprocess.check_output(pair, text=True) == 'Coffee: 0\nMint: Zürich / C-7\n'
    db = sqlite3.connect(path)
    rows = db.execute('SELECT warehouse, sku, label FROM bins ORDER BY warehouse, sku')
    assert rows.fetchall() == [
        ('Basel', 'Coffee', 'Basel / A-3'), ('Zürich', 'Cocoa', None),
        ('Zürich', 'Coffee', '0'), ('Zürich', 'Mint', 'Zürich / C-7'),
    ]
    db.close()
PY
```

Both live reads and writes require an existing WAL database in a directory you own with mode `0700`. Only `swap-bins` also needs `--allow-sqlite-transaction-read=warehouse`. This grant names the writer and takes no path. A snapshot grant cannot replace it. Missing grants exit with status 2 before a query or update runs.

A missing match, busy database or failed read or update exits with status 1. No command retries automatically. If the commit outcome is unknown, inspect the stored assignments before trying again.

## Serve live Zürich bin labels locally

[bin-server](bin/bin-server.kin) is a separate stateless HTTP demo. Each `GET /bin?sku=Coffee` uses the request’s `SqliteReader` to read one committed Zürich assignment. The next request sees a newly committed move even on the same connection. `/health` returns 204 without querying SQLite.

Both this server and the [signed move feed](bin/signed-moves.kin) set `reuseReaders: true`. Each listener opens one SQLite reader per handler before binding its port. With two handlers, both readers must open or the listener exits without serving even `/health`. `kin permissions` reports `maxReaders: 2`. Reuse keeps the connection open, not the previous request’s snapshot. On shutdown the workers finish running queries and close their readers.

`GET /bin-pair?sku=Coffee&sku=Mint` reports both labels in request order. The strict `BinPair` record uses `#[Count(min: 2, max: 2)]` and `#[Distinct]` on a `List<String>`. Repeat `sku` without brackets. Lookups preserve case and whitespace: `Coffee` and `%43offee` decode to the same SKU, but `%20Coffee` is a different SKU. Only the JSON importer trims assignments.

The server runs one lookup per SKU inside `$db->readTransaction`, so a swap that commits between lookups cannot mix labels from different revisions. If either lookup fails, the server returns no partial report. Both routes read `BinLabel` rows and display `Unassigned` for a null label.

`GET /moves` returns JSON with up to ten Zürich audit entries in descending ID order. Each item exposes only `id` and `sku`. A fresh warehouse returns `{"items":[],"links":{}}` until the HTTPS writer below records a move. Follow the relative `links.next` and `links.previous` URLs when present. For example, if the last visible ID is 2 and more moves follow, the next link is `/moves?after=MTppOjI`.

**Cursor tokens are readable, editable positions.** They contain only the public move ID and grant no access. The server always filters by Zürich.

Both `/moves` and `/moves-by-sku` validate the query with [MovePagination](src/Stock/MovePagination.kin). `#[AtMostOne('before', 'after', group: 'pagination')]` allows the first page without a cursor and rejects conflicting directions. Neither field treats blanks as missing. Repeated, mixed, bare, empty or unknown fields return 400. Before reading SQLite, `/moves` decodes the ID and `/moves-by-sku` verifies the signed cursor. Invalid tokens return 400.

Use synthetic data only. Other local processes can read these labels without signing in. With the `http` and `bsqlite` packages cached as above, run on Linux:

```sh
kin permissions bin/bin-server.kin
kin build bin/bin-server.kin
kin build bin/move-bin.kin
(
    set -e
    dir=$(mktemp -d)
    trap 'rm -f "$dir/bins.db" "$dir/bins.db-wal" "$dir/bins.db-shm"; rmdir "$dir"' EXIT
    python3 examples/warehouse.py "$dir/bins.db"
    echo "db=$dir/bins.db"
    ./build/bin-server --allow-http-listen=127.0.0.1:8080 \
        --allow-sqlite-live-read=warehouse="$dir/bins.db" \
        --allow-http-sqlite-read=warehouse@http://127.0.0.1:8080 \
        --allow-http-sqlite-read-scope=warehouse@http://127.0.0.1:8080
)
```

Both HTTP database grants must match the exact database name, scheme, address and port at startup. The CLI scope grant cannot replace the HTTP scope grant. The server has no write grant. In a second terminal, paste the printed `db=...` line, then run:

```sh
curl --noproxy '*' -fsS 'http://127.0.0.1:8080/bin?sku=Coffee'
# Zürich / B-12
./build/move-bin --allow-sqlite-write=warehouse="$db" -- Zürich Coffee 'Zürich / B-12' 'Zürich / C-7'
curl --noproxy '*' -fsS 'http://127.0.0.1:8080/bin-pair?sku=Coffee&sku=Mint'
# Coffee: Zürich / C-7
# Mint: 0
```

Supply exactly one nonempty `sku` for `/bin` or two distinct nonempty `sku` values for `/bin-pair`. Invalid queries return 400. A missing assignment returns 404, a busy database returns 503 and other read failures return 500. Stop the server with Ctrl+C in the first terminal to remove the disposable database.

### Move and audit one Zürich bin over HTTPS

[move-bin-server](bin/move-bin-server.kin) updates one Zürich assignment and records the warehouse, SKU and both labels in `bin_moves`. Only `POST /bin/move` receives a writer. Kin checks the typed update and audit insert against the warehouse migrations. They share `maxChanges: 2`. The insert omits `reason`, so SQLite supplies the warehouse default (`unspecified`).

Before committing, `$tx->one<BinLabel>` reads the pending label by warehouse and SKU alone. The schema allows null labels, but a move must leave the requested label in place. A failed read, missing row, null label or different label rolls back both writes and returns 500. The read does not count against the two-change limit.

**Private development only.** Blood’s AWS-LC TLS integration remains unaudited. The required `Origin` header does not authenticate a caller. Any local process can send it, so use only the disposable fixture above on a trusted machine.

Start the live bin reader above with a fresh fixture that includes `bin_moves`. In a second terminal, paste its printed `db=...` line, then run the writer. All three HTTP database grants must name the same HTTPS endpoint, method and `bins.move` route. Neither the CLI transaction-read grant nor the independent HTTP reader grant permits reading pending changes.

```sh
kin permissions bin/move-bin-server.kin
kin build bin/move-bin-server.kin
(
    set -e
    tls=$(mktemp -d /dev/shm/stock-move.XXXXXXXX)
    trap 'rm -f "$tls/stock.key" "$tls/stock.pem"; rmdir "$tls"' EXIT
    openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
        -x509 -days 1 -subj /CN=stock -addext subjectAltName=IP:127.0.0.1 \
        -addext basicConstraints=critical,CA:FALSE -addext extendedKeyUsage=serverAuth \
        -keyout "$tls/stock.key" -out "$tls/stock.pem"
    chmod 600 "$tls/stock.key"
    echo "cert=$tls/stock.pem"
    ./build/move-bin-server --allow-https-listen=stock@127.0.0.1:8444 \
        --allow-tls-chain=stock="$tls/stock.pem" --allow-tls-key=stock="$tls/stock.key" \
        --allow-sqlite-write=warehouse="$db" \
        '--allow-http-sqlite-write=warehouse@https://127.0.0.1:8444#POST:bins.move' \
        '--allow-http-sqlite-write-scope=warehouse@https://127.0.0.1:8444#POST:bins.move' \
        '--allow-http-sqlite-transaction-read=warehouse@https://127.0.0.1:8444#POST:bins.move'
)
```

In a third terminal, paste the printed `cert=...` line. The first move returns 204 with the committed audit ID from `$tx->insertGetId()` in `X-Stock-Move-Id`. Use that ID to review the move below. Repeating the request returns 409 without an ID because the old label no longer matches.

```sh
move_coffee() {
    curl --noproxy '*' --cacert "$cert" --http1.1 -sS -w '%{http_code} move=%header{x-stock-move-id}\n' \
        -H 'Origin: https://127.0.0.1:8444' -H 'Content-Type: application/json' \
        --data '{"sku":"Coffee","currentLabel":"Zürich / B-12","newLabel":"Zürich / C-7"}' \
        https://127.0.0.1:8444/bin/move
}
move_coffee
move_coffee
curl --noproxy '*' -fsS 'http://127.0.0.1:8080/bin?sku=Coffee'
# Zürich / C-7
```

`$request->validateJson<BinMove>()` checks the body before the transaction. For example, `{"sku":false,"currentLabel":7}` has two wrong types and a missing `newLabel`. The response is 400 with `X-Stock-Input-Errors: 3` and no submitted values. The listener rejects malformed JSON before the handler runs, so those 400 responses have no count.

Empty fields or identical labels return 422. A busy writer returns 503. After a 500 or lost connection, check the stored label and audit log before retrying because the move may have committed.

Stop the writer with Ctrl+C to remove its TLS identity. In that same terminal, verify that the two requests produced only one audit entry. The writer omits `reason`, so SQLite supplies the default:

```sh
python3 - "$db" <<'PY'
import sqlite3, sys

db = sqlite3.connect(sys.argv[1])
rows = db.execute('SELECT warehouse, sku, old_label, new_label, reason FROM bin_moves ORDER BY id')
assert rows.fetchall() == [('Zürich', 'Coffee', 'Zürich / B-12', 'Zürich / C-7', 'unspecified')]
db.close()
PY
```

### Check pending and reviewed moves

Keep the reader running after the HTTPS example. In the terminal with `$db` set, list pending moves, add a sample review to the disposable warehouse, then list reviewed moves:

```sh
kin permissions bin/move-reviews.kin
kin build bin/move-reviews.kin
kin permissions bin/review-move.kin
kin build bin/review-move.kin
live="--allow-sqlite-live-read=warehouse=$db"
./build/move-reviews "$live" -- Zürich pending
./build/review-move --allow-sqlite-write=warehouse="$db" -- 1 Sam
./build/move-reviews "$live" -- Zürich pending
./build/move-reviews "$live" -- Zürich reviewed
```

The [review writer](bin/review-move.kin) calls `MoveRelation::Review->create()` and prints `Reviewed move 1`. A second review fails without replacing Sam’s name.

The first and last reports print `1 Coffee: Zürich / B-12 -> Zürich / C-7`. The middle report is empty. Each report needs only live-read access and lists up to 1,000 matching moves in ID order. More matches fail the report without printing partial results.

[move-reviews](bin/move-reviews.kin) shares [MoveRelation::Review](src/Stock/MoveRelation.kin) with the writer. The fifth migration makes `move_reviews.move_id` unique, so the relationship is `#[HasOne]`. `pending` and `pending-count` use `whereDoesntHave(MoveRelation::Review)`. `reviewed` uses `whereHas(MoveRelation::Review)`. SQLite checks for a matching review in the same statement without loading the reviewer. `kin permissions` lists these checks under `relationshipFilters`.

To see pending moves first, followed by reviewed moves in reviewer name order, run:

```sh
./build/move-reviews "$live" -- Zürich by-reviewer
# 1 Coffee: Reviewed by Sam
./build/move-reviews "$live" -- Zürich by-reviewer --backward
```

The left join gives pending moves a null reviewer. `Nulls::First` places them before every name, and `bin_moves.id` breaks ties. Each live page holds up to 100 moves. With 105 pending moves numbered 1–105, the first page ends at `(null, 100)` and the next starts at 101. Only a null cursor starts a new traversal. `--backward` visits pages from the end while keeping each page in the same order.

To compare recorded destinations with current bins regardless of review status, run:

```sh
./build/move-reviews "$live" -- Zürich matches-bin
# 1 Coffee: Zürich / B-12 -> Zürich / C-7
./build/move-reviews "$live" -- Zürich unmatched-bin
# No output until a destination differs or a bin goes missing.
```

`matches-bin` uses `whereExists` to require one `bins` row with the move’s warehouse, SKU and destination label. Coffee in Basel and Mint at the right label in Zürich cannot combine to match a Zürich Coffee move. `unmatched-bin` uses `whereNotExists` and includes missing bins and null labels. If Coffee returns to a previous label, several moves can match. `kin permissions` shows all three comparisons under `correlations`.

For the full audit history, run `./build/move-reviews "$live" -- Zürich history`. The sample prints `1 Coffee: Zürich / B-12 -> Zürich / C-7 (unspecified)`. This report includes reviewed and pending moves, highest ID first. It reads 100 moves at a time with `Sqlite::livePage`, starting with a null cursor and following `next` until it is null, even on a full final page.

To keep each SKU’s moves together, run `./build/move-reviews "$live" -- Zürich history-by-sku`. It sorts SKUs in ascending UTF-8 byte order and shows the highest move ID first within each SKU. The cursor carries both the SKU and ID so a SKU can span several 100-row pages.

Append `--backward` to either history command to start at the end:

```sh
./build/move-reviews "$live" -- Zürich history --backward
./build/move-reviews "$live" -- Zürich history-by-sku --backward
```

The first request uses `before: null` to fetch the last 100 matches. Each subsequent request follows `previous` until it is null. Only the page sequence changes. For example, with IDs 1 through 105, `history --backward` prints 100 down to 1, then 105 down to 101. Each page keeps its declared sort order.

Both history modes use the same warehouse filter and a fresh live read for each page. Concurrent changes can affect later pages. If a page fails, the command exits with status 1 and earlier pages may already have printed.

For the backlog size alone, run `./build/move-reviews "$live" -- Zürich pending-count`. It prints `1` before the sample review and `0` after it. `Sqlite::liveScalar` counts the unmatched moves with `count()` and returns one integer even when more than 1,000 moves are pending.

To see which SKUs move most often, run `./build/move-reviews "$live" -- Zürich by-sku`. After the sample review it prints `Coffee: 1 total, 1 reviewed, 0 pending`. The report sorts by total moves descending, then by SKU ascending for ties.

The left join keeps unreviewed moves. Within each SKU, `Query::count()` counts all moves and `Query::count('move_reviews.move_id')` counts only those with a review. The same live-read grant covers both counts. The limit is 1,000 distinct SKUs, so a single SKU can have more than 1,000 moves. A 1,001st SKU fails the whole report.

Add a reviewer name to see their share of each SKU’s moves:

```sh
./build/move-reviews "$live" -- Zürich by-sku Sam  # Coffee: 1 total, 1 reviewed by Sam
./build/move-reviews "$live" -- Zürich by-sku Lee  # Coffee: 1 total, 0 reviewed by Lee
```

`onValue('move_reviews.reviewer', $reviewer)` matches the exact name in the left join’s `ON` clause after the foreign key match. Sam’s move still counts toward Lee’s total. A `where` filter on the reviewer would drop it along with moves awaiting review. Use plain `by-sku` for the warehouse’s pending count.

Run `./build/move-reviews "$live" -- Zürich repeat-unreviewed` to find SKUs moved at least twice in Zürich without a single review. The query applies `having('moves', '>=', 2)` and `having('reviewed', 0)` after grouping. A SKU with two pending moves and one reviewed move stays out. Only matching SKUs count toward the 1,000-group limit.

Stop the reader with Ctrl+C to remove the disposable database.

## Follow signed move links over HTTPS

[signed-moves](bin/signed-moves.kin) serves `GET /moves-by-sku` on a separate loopback listener. It returns ten Zürich moves at a time, ordered by SKU ascending and ID descending. Each `links.next` or `links.previous` URL carries a signed SKU and ID. The signature binds the position to `moves.by-sku`, the direction, the `sku.asc.id.desc.v1` ordering and the route’s warehouse. Edited, unsigned or wrong-direction tokens return 400.

**Signatures do not hide values or authorize reads.** This demo has no login. Both queries restrict reads to Zürich independently of the cursor. Use synthetic data only. Links have no expiry, but restarting this example generates a new key and invalidates old links.

With the same SDK packages and experimental TLS requirements as above, run this in a separate terminal. It creates a disposable warehouse with 23 sample moves, a temporary TLS identity and a signing key that stays in the server environment.

```sh
kin permissions bin/signed-moves.kin
kin build bin/signed-moves.kin
(
    set -e
    dir=$(mktemp -d /dev/shm/stock-feed.XXXXXXXX)
    trap 'rm -rf "$dir"' EXIT
    python3 examples/warehouse.py "$dir/bins.db"
    python3 - "$dir/bins.db" <<'PY'
import sqlite3, sys

db = sqlite3.connect(sys.argv[1])
db.executemany('INSERT INTO bin_moves (warehouse, sku, old_label, new_label) VALUES (?, ?, ?, ?)',
               [('Zürich', 'Coffee' if i < 13 else 'Tea', str(i), str(i + 1)) for i in range(23)])
db.commit()
db.close()
PY
    openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
        -x509 -days 1 -subj /CN=stock -addext subjectAltName=IP:127.0.0.1 \
        -addext basicConstraints=critical,CA:FALSE -addext extendedKeyUsage=serverAuth \
        -keyout "$dir/stock.key" -out "$dir/stock.pem"
    chmod 600 "$dir/stock.key"
    echo "cert=$dir/stock.pem"
    STOCK_CURSOR_KEY="$(openssl rand -hex 32)" ./build/signed-moves \
        --allow-https-listen=stock@127.0.0.1:8445 \
        --allow-tls-chain=stock="$dir/stock.pem" --allow-tls-key=stock="$dir/stock.key" \
        --allow-sqlite-live-read=warehouse="$dir/bins.db" \
        --allow-http-sqlite-read=warehouse@https://127.0.0.1:8445 \
        --allow-http-cursor-sign=STOCK_CURSOR_KEY@https://127.0.0.1:8445/moves.by-sku \
        --allow-http-cursor-verify=STOCK_CURSOR_KEY@https://127.0.0.1:8445/moves.by-sku
)
```

Paste the printed `cert=...` line in another terminal and run `curl --noproxy '*' --cacert "$cert" --http1.1 -fsS https://127.0.0.1:8445/moves-by-sku`. Replace `/moves-by-sku` with the returned relative links to visit pages of 10, 10 and 3 moves. Stop the server with Ctrl+C to remove the fixture and TLS files.

## Time a stock report

[bins-timed](bin/bins-timed.kin) appends the UTC completion timestamp and elapsed microseconds to the same report:

```sh
kin build bin/bins-timed.kin
./build/bins-timed --allow-read=bins=examples/bins.json --allow-wall-clock --allow-monotonic-clock
```

`Clock::now()` supplies the timestamp. Two `Clock::tick()` readings measure the file read and report generation with `elapsedSince`, excluding printing. Both clock grants are required for this command only. Use `bins-file` for reproducible output without timestamps.

## Configure the default bin for file imports

Use [bins-env](bin/bins-env.kin) to set a warehouse default without editing the JSON file. The label appears in the report, so use a public bin name.

```sh
kin build bin/bins-env.kin
STOCK_DEFAULT_BIN='Basel / A-3' ./build/bins-env --allow-env=STOCK_DEFAULT_BIN --allow-read=bins=examples/bins.json
```

Tea and Ginger use `A-3`. Explicit labels and `null` assignments stay unchanged. An unset variable selects `Main`, while `0` is a valid label. An empty value, invalid UTF-8 or more than 128 bytes returns status 1. The environment grant is required even when the variable is unset. Without it, Kin exits with status 2. The other commands ignore this setting.

## Save a snapshot or refresh the latest report

Use [snapshot](bin/snapshot.kin) for a new report that must never overwrite an existing file. Use [latest](bin/latest.kin) to create a report or atomically replace the previous one. Run these examples in a trusted directory:

```sh
kin build bin/snapshot.kin
kin build bin/latest.kin
./build/snapshot --allow-read=bins=examples/bins.json --allow-create=report=./snapshot.txt
./build/latest --allow-read=bins=examples/bins.json --allow-replace=report=./latest.txt
```

Both commands write the same report as `bins-file`, up to 1 MiB, and stay silent on success. Invalid input leaves the destination untouched. Running `snapshot` again with the same path returns status 1. Swapping the create and replace grants returns status 2 before the script runs.

## Compare saved reports

Run [checksum](bin/checksum.kin) on each export to compare its SHA-256 digest:

```sh
kin build bin/checksum.kin
./build/checksum --allow-read-bytes=report=./snapshot.txt
./build/checksum --allow-read-bytes=report=./latest.txt
```

The two exports above produce the same 64 lowercase hex digits. The command hashes the exact bytes, including line endings, up to the same 1 MiB limit as the exports. A checksum helps detect changes. It cannot authenticate the sender.

## Encrypt and reopen a demo report

[seal-report](bin/seal-report.kin) encrypts up to 1 MiB of report bytes. [open-report](bin/open-report.kin) writes the original bytes only after authentication succeeds. Both commands bind the report to `stock:demo:warehouse-1:report` in code, independent of the incoming data. This prevents opening a different warehouse's report under that context. It doesn't prevent replay within the same warehouse.

This Bash example uses the synthetic report and a fresh key for one pipeline. It saves neither the key nor the encrypted report. `cmp` exits silently when the recovered bytes match.

```bash
kin build bin/seal-report.kin
kin build bin/open-report.kin
(
    set -eo pipefail
    STOCK_REPORT_KEY=$(openssl rand -base64 32)
    export STOCK_REPORT_KEY
    ./build/seal-report --allow-stdin-bytes --allow-stdout-bytes --allow-encrypt=STOCK_REPORT_KEY < expected.txt |
        ./build/open-report --allow-stdin-bytes --allow-stdout-bytes --allow-decrypt=STOCK_REPORT_KEY |
        cmp - expected.txt
)
```

The grants name the key without carrying its value. A wrong key, mismatched context or damaged envelope returns status 1 without output. Missing or incorrect grants return status 2.

## Pipe bin assignments through stdin

To supply your own bin assignments for the same journal, pipe a UTF-8 JSON object to [bin/bins.kin](bin/bins.kin):

```sh
kin build bin/bins.kin
printf '%s\n' '{"Tea":{"label":"Basel / A-3"},"Coffee":null}' | ./build/bins --allow-stdin
```

Tea moves to `A-3`, Coffee becomes `Unassigned` and the other products use `Main`. The reader accepts up to 65,536 bytes including the newline.

To change the bin for omitted products, pass `--default-bin=LABEL` after `--`. Keep the stdin grant before the separator:

```sh
printf '%s\n' '{"Tea":{"label":"Basel / A-3"},"Coffee":null}' | ./build/bins --allow-stdin -- --default-bin='Zürich / C-7'
```

Cocoa, Mint and Ginger now show `C-7` and share the index entry `Bin Zürich / C-7: Cocoa, Mint, Ginger`. Tea and Coffee keep their explicit assignments.

Pass the last stock count's local date and time to add the next monthly count to the report:

```sh
./build/bins --allow-stdin -- --counted-at=2024-01-31T17:00:00.012300 < examples/bins.json
```

The last line reads `Next stock count: 2024-02-29 at 17:00:00.0123`. `Date::plusMonthsClamped` uses the last day of the next month if the original day doesn't exist. `TimeOfDay` keeps the local time and accepts up to six fractional digits. Omit timezone offsets and `Z`. The command only prints the date. It doesn't read a clock or set a reminder.

For a reorder review deadline, pass the report timestamp with `Z` or a numeric UTC offset:

```sh
./build/bins --allow-stdin -- --reported-at=2024-12-31T23:30:00-05:00 < examples/bins.json
```

This prints `Review reorders by: 2025-01-02T04:30:00Z`. `Instant` converts the timestamp to UTC, and `Duration` adds exactly 24 elapsed hours. You can combine `--reported-at` with `--counted-at` to show both deadlines.

Run `./build/bins --allow-stdin -- --help` to see usage without reading stdin. Kin checks the grant before the script runs, even for help. `Options::parse` takes the label after the first `=`. Empty labels and repeated options are invalid. The original `default-bin LABEL` form still works.

| Exit status | What `bins` writes |
| --- | --- |
| 0 | The report (including rejected journal entries) or help text on stdout. |
| 1 | A diagnostic on stderr and nothing on stdout if reading or decoding the assignments fails. |
| 2 | A diagnostic on stderr before reading input if the grant is missing or the arguments are invalid. |

`kin permissions bin/bins.kin` lists `Args`, `Stdin`, `Stderr` and `Stdout`. The demo needs only stdout. All report commands use the same [pure report function](src/Stock/helpers.kin). Kin reads the local PSR-4 mapping in [composer.json](composer.json) directly. No Composer install is needed.

## Verify a stock counter's demo password

[counter-enroll](bin/counter-enroll.kin) creates a new Argon2id record for the person counting stock. [counter-verify](bin/counter-verify.kin) can check the password but cannot replace the record. These standalone examples don't restrict access to any Stock command.

Use only synthetic data for this example. `printf` sends the exact bytes without adding a newline:

```sh
kin build bin/counter-enroll.kin
kin build bin/counter-verify.kin
(
    demo=$(mktemp -d) || exit 1
    trap 'rm -rf "$demo"' EXIT
    printf '%s' 'demo-counter' | ./build/counter-enroll --allow-stdin-password \
        --allow-password-hash --allow-create=counter="$demo/counter" || exit 1
    printf '%s' 'demo-counter' | ./build/counter-verify --allow-stdin-password \
        --allow-password-verify --allow-read=counter="$demo/counter"
)
```

Enrollment is silent and never overwrites an existing file. A match prints `Counter verified`, with a rehash recommendation for the older supported profile. A mismatch, invalid record or password outside 1 to 1,024 bytes returns status 1 without output. Missing or incorrect grants return status 2.

## Check supplier credential readiness

[supplier-ready](bin/supplier-ready.kin) checks only whether `STOCK_SUPPLIER_TOKEN` contains 1 to 4,096 bytes. It never contacts a supplier or authenticates the credential. No report command requires it. Try it with a synthetic value in an isolated environment:

```sh
kin build bin/supplier-ready.kin
env -i STOCK_SUPPLIER_TOKEN=demo-only ./build/supplier-ready --allow-secret=STOCK_SUPPLIER_TOKEN
```

Success is silent (status 0). Missing, empty and oversized values all produce `Supplier credential unavailable` on stderr (status 1). The bytes need not be UTF-8. Kin rejects missing or incorrect grants, including `--allow-env` in place of `--allow-secret`, with status 2. The grant takes only the name, never the value.

## How the ledger works

`keyBy` checks that each SKU appears only once in the price list before the ledger imports any rows. Appending a second Coffee price stops the report with `Duplicate price SKU at indexes 2 and 6`. The indexes are zero-based and include malformed rows such as Chai. Receipts and sales can repeat a SKU and run in journal order.

[`SkuRow<T>`](src/Stock/SkuRow.kin) pairs a product code with an immutable value. The [price importer](src/Stock/PriceImporter.kin) accepts Decimal values directly. For supplier text, `replace` removes one leading `CHF ` or trailing ` CHF` before `Decimal::tryParse`. Plain amounts stay unchanged. With `limit: 1`, `CHF 6.90 CHF` still has a currency label after replacement, so the importer rejects it and reports the original text. Regex failures have a separate rejection.

The journal holds `SkuRow<Movement<Int>>`, so the compiler rejects a price row passed to `$book->post()`.

[`Movement<T>`](src/Stock/Movement.kin) distinguishes receipts and sales with explicit quantities from `Movement::SellOut`. The journal supplies the type for that fieldless case. When it reaches Cocoa, the ledger sells exactly the units left at that point.

The [demo](bin/stock.kin) sets a one-case reserve by default and a five-unit reserve for Coffee:

```php
#[Provide(ReorderPolicy::class, CaseReserve::class)]
#[Provide(ReorderPolicy::class, UnitReserve::class, when: CoffeePricing::class)]
```

Kin injects [CaseReserve](src/Stock/CaseReserve.kin) into `demoReport`’s `ReorderPolicy` parameter. Only the [CoffeePricing](src/Stock/CoffeePricing.kin) constructor gets [UnitReserve](src/Stock/UnitReserve.kin). Remove the `when:` line and rebuild: Coffee now uses the three-unit case threshold, so its five units put it above reserve. The [HTTPS server](bin/stock-server.kin) resolves both dependencies once at startup.

[SkuRouter](src/Stock/SkuRouter.kin) sends only Coffee to the override importer. Both importers implement [`RowHandler<String | Decimal>`](src/Stock/RowHandler.kin), so Kin infers `SkuRouter<String | Decimal>` from the constructor arguments.

`PriceImporter::forPolicy` converts each reserve into a unit threshold once. The private constructor keeps callers from bypassing the policy. [Stock](src/Stock/Stock.kin) matches `true` and `false` on the balance comparison: Coffee at five units is `LOW`, while Ginger at four is above its three-unit threshold and stays `OK`.

The report uses `partition` to separate low stock from items above reserve. Only the reorder list uses `sortBy`, ascending by balance minus reserve. Cocoa comes first because it is three units short. Coffee and Mint are both exactly at reserve, so the stable sort keeps Coffee first among the two. The stock table, above-reserve list and bin index retain catalog order.

`#[Validate]` checks the same rules on `Stock::create()` and `with()`: prices, thresholds and counts must be nonnegative, and sales cannot exceed receipts. Both return `Result<Stock, StockError>`. The [ledger](src/Stock/Ledger.kin) stores only successful results, so a rejected price or movement leaves the previous stock intact.

The [report helpers](src/Stock/helpers.kin) use `splitCases` for both balances and rejected sales. It returns an immutable `(Int, Int)` pair that each caller unpacks as `($cases, $loose)`. With three units per case, seven units give `(2, 1)` and a rejected movement of −4 gives `(-1, -1)`.

`Json::decode<Map<String, ?Bin>>` reads bin assignments by SKU. A missing key selects the default bin. An explicit `null` clears the assignment, so `{"Cocoa":null}` displays `Unassigned`. The [Bin](src/Stock/Bin.kin) record requires a string label: `{"Mint":{"label":"0"}}` keeps `0`, while `{"Mint":{"label":0}}` stops the report with `Wrong bin type at /Mint/label`. The decoder also rejects duplicate keys and missing or unknown fields.

The report uses `Regex->split` with `maxParts: 2` to remove the warehouse and any spaces around the first slash. `Zürich / B-12` becomes `B-12`, `Zürich/B-12/West` keeps `B-12/West`, and `Zürich/` leaves the bin empty. If the slash is missing or the regex fails, the report keeps the original label. The header and each row use `join` with a tab separator.

The bin index uses `groupBy` on the full label so different warehouses can each have a `B-12`. Bins appear in first-seen order. Tea and Ginger share the first line, `Bin Main: Tea, Ginger`, even though they are the first and last products in the catalog.
