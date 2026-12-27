# Stock ledger

Start with [bin/stock.kin](bin/stock.kin). It imports prices, replays receipts and sales, then prints the [stock report](expected.txt).

[`SkuRow<T>`](src/Stock/SkuRow.kin) pairs a product code with an immutable value. The [price importer](src/Stock/PriceImporter.kin) matches `String | Decimal` values by type. It parses supplier text like `'6.90'` and accepts decimal prices like `2.35d` directly. The journal holds `SkuRow<Movement<Int>>`, so the compiler rejects a price row passed to `$book->post()`.

[`Movement<T>`](src/Stock/Movement.kin) distinguishes receipts and sales with explicit quantities from `Movement::SellOut`. The journal supplies the type for that fieldless case. When it reaches Cocoa, the ledger sells exactly the units left at that point.

[SkuRouter](src/Stock/SkuRouter.kin) sends Coffee to an importer with a five-unit reserve. The standard importer uses one case. Both implement [`RowHandler<String | Decimal>`](src/Stock/RowHandler.kin), so Kin infers `SkuRouter<String | Decimal>` from the constructor arguments.

[Ledger](src/Stock/Ledger.kin) records rejected movements without changing balances. The [report helpers](src/Stock/helpers.kin) show the rejections, cases, loose units and stock value at selling prices.

Bin assignments use `Map<String, ?String>`. The first `??` supplies `Main` for a missing key. The second displays `Unassigned` for an explicit `null`. Mint's bin `'0'` survives both checks.

With `kin` and `blood` on your path, run from the project root:

```sh
kin build bin/stock.kin
./build/stock
```

Kin reads the local PSR-4 mapping in [composer.json](composer.json) directly. No Composer install is needed.
