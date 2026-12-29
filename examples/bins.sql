CREATE TABLE bins (warehouse TEXT NOT NULL, sku TEXT NOT NULL, label TEXT);
CREATE TABLE bin_moves (
    id INTEGER PRIMARY KEY,
    warehouse TEXT NOT NULL,
    sku TEXT NOT NULL,
    old_label TEXT NOT NULL,
    new_label TEXT NOT NULL
);
INSERT INTO bins (warehouse, sku, label) VALUES
    ('Zürich', 'Coffee', 'Zürich / B-12'),
    ('Zürich', 'Cocoa', NULL),
    ('Zürich', 'Mint', '0'),
    ('Basel', 'Coffee', 'Basel / A-3');
