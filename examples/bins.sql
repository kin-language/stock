INSERT INTO bins (warehouse, sku, label) VALUES
    ('Zürich', 'Coffee', 'Zürich / B-12'),
    ('Zürich', 'Cocoa', NULL),
    ('Zürich', 'Mint', '0'),
    ('Basel', 'Coffee', 'Basel / A-3');

INSERT INTO products (sku, name) VALUES
    ('Cocoa', 'Cocoa powder'),
    ('Coffee', 'House blend'),
    ('Coffee-Decaf', 'House blend'),
    ('Mint', 'Peppermint tea'),
    ('Tea', 'Breakfast tea');

INSERT INTO barcodes (code, sku) VALUES
    ('00042', 'Coffee'),
    ('00043', 'Coffee'),
    ('42', 'Mint');
