CREATE TABLE bins (warehouse TEXT NOT NULL, sku TEXT NOT NULL, label TEXT);
INSERT INTO bins (warehouse, sku, label) VALUES
    ('Zürich', 'Coffee', 'Zürich / B-12'),
    ('Zürich', 'Cocoa', NULL),
    ('Zürich', 'Mint', '0'),
    ('Basel', 'Coffee', 'Basel / A-3');
