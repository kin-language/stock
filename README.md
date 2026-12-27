# Stock ledger

Start with [bin/stock.kin](bin/stock.kin). It imports prices, replays receipts and sales, then prints the [stock report](expected.txt).

[`SkuRow<T>`](src/Stock/SkuRow.kin) pairs a product code with an immutable value. The [price importer](src/Stock/PriceImporter.kin) accepts Decimal values directly. Supplier text can be a plain amount, `CHF 6.90` or `1.25 CHF`. Only one exact currency label is removed before parsing. Rejections show the original text.

The journal holds `SkuRow<Movement<Int>>`, so the compiler rejects a price row passed to `$book->post()`.

[`Movement<T>`](src/Stock/Movement.kin) distinguishes receipts and sales with explicit quantities from `Movement::SellOut`. The journal supplies the type for that fieldless case. When it reaches Cocoa, the ledger sells exactly the units left at that point.

[SkuRouter](src/Stock/SkuRouter.kin) sends Coffee to an importer with a five-unit reserve. The standard importer uses one case. Both implement [`RowHandler<String | Decimal>`](src/Stock/RowHandler.kin), so Kin infers `SkuRouter<String | Decimal>` from the constructor arguments.

[Ledger](src/Stock/Ledger.kin) records rejected movements without changing balances. The [report helpers](src/Stock/helpers.kin) use `splitCases` for both balances and rejected sales. It returns an immutable `(Int, Int)` pair that each caller unpacks as `($cases, $loose)`. With three units per case, seven units give `(2, 1)` and a rejected movement of −4 gives `(-1, -1)`.

Bin assignments use `Map<String, ?Bin>`. A missing key selects the main bin. An explicit `null` clears the assignment, so `$bin?->label ?? 'Unassigned'` displays `Unassigned`. Mint's label `'0'` stays intact. Stock and status always exist, so `$item->status()->value` uses ordinary access throughout.

The report shows the local part of a warehouse bin label. `codePointIndexOf` finds the first `/` in `Zürich/B-12` at position 6, and `sliceCodePoints` reads `B-12` starting at position 7. With no slash, the slice starts at zero and keeps the whole label.

With `kin` and `blood` on your path, run from the project root:

```sh
kin build bin/stock.kin
./build/stock
```

Kin reads the local PSR-4 mapping in [composer.json](composer.json) directly. No Composer install is needed.
