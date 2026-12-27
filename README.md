# Stock ledger

Start with [bin/stock.kin](bin/stock.kin). It imports prices, replays receipts and sales, then prints the [stock report](expected.txt).

[PriceImporter](src/Stock/PriceImporter.kin) applies a reorder policy to each product. [Ledger](src/Stock/Ledger.kin) records rejected movements without changing balances. The [report helpers](src/Stock/helpers.kin) show the rejections, cases, loose units and stock value at selling prices.

With `kin` and `blood` on your path, run from the project root:

```sh
kin build bin/stock.kin
./build/stock
```

Kin reads the local PSR-4 mapping in [composer.json](composer.json) directly. No Composer install is needed.
