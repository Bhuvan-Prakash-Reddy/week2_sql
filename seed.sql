-- SQL Week 2 assignment seed data -- Advanced SQL / Data Warehousing

-- Run once against your own Postgres database. Safe to re-run: every table is dropped and recreated.


-- Q1 -- retail sales by category / region / time period

DROP TABLE IF EXISTS q1_sales CASCADE;
DROP TABLE IF EXISTS q1_stores CASCADE;
DROP TABLE IF EXISTS q1_products CASCADE;

CREATE TABLE q1_products (
  product_id   INTEGER PRIMARY KEY,
  product_name TEXT    NOT NULL,
  category     TEXT    NOT NULL
);

CREATE TABLE q1_stores (
  store_id   INTEGER PRIMARY KEY,
  store_name TEXT    NOT NULL,
  region     TEXT    NOT NULL
);

CREATE TABLE q1_sales (
  sale_id    SERIAL  PRIMARY KEY,
  product_id INTEGER NOT NULL REFERENCES q1_products(product_id),
  store_id   INTEGER NOT NULL REFERENCES q1_stores(store_id),
  sale_date  DATE    NOT NULL,
  quantity   INTEGER NOT NULL,
  amount     NUMERIC(10, 2) NOT NULL
);

INSERT INTO q1_products (product_id, product_name, category) VALUES
  (1, 'Noise-Cancelling Headphones', 'Electronics'),
  (2, 'Wireless Keyboard',           'Electronics'),
  (3, 'Running Shoes',               'Apparel'),
  (4, 'Denim Jacket',                'Apparel'),
  (5, 'Stand Mixer',                 'Home'),
  (6, 'Memory Foam Pillow',          'Home'),
  (7, 'Organic Pasta',               'Grocery'),
  (8, 'Cold Brew Coffee',            'Grocery');

INSERT INTO q1_stores (store_id, store_name, region) VALUES
  (1, 'Downtown Flagship',   'North'),
  (2, 'Riverside Mall',      'North'),
  (3, 'Lakeside Outlet',     'South'),
  (4, 'Harbor Point',        'South'),
  (5, 'Summit Plaza',        'West'),
  (6, 'Canyon Crossing',     'West');

-- 150 sales rows spread across all 8 products, 6 stores, and the last 90
-- days -- enough volume that a category/region/time aggregate without a
-- denormalized shape requires a genuine 3-way join and GROUP BY.
INSERT INTO q1_sales (product_id, store_id, sale_date, quantity, amount)
SELECT
  1 + (n % 8)                                  AS product_id,
  1 + (n % 6)                                  AS store_id,
  CURRENT_DATE - (n % 90)                      AS sale_date,
  1 + (n % 5)                                  AS quantity,
  ROUND((19.99 + (n % 18) * 11.37)::numeric, 2) AS amount
FROM generate_series(1, 150) AS n;


-- Q2 -- customers and orders (per-customer total order value)

DROP TABLE IF EXISTS q2_orders CASCADE;
DROP TABLE IF EXISTS q2_customers CASCADE;

CREATE TABLE q2_customers (
  customer_id INTEGER PRIMARY KEY,
  name        TEXT    NOT NULL,
  email       TEXT    NOT NULL,
  joined_on   DATE    NOT NULL
);

CREATE TABLE q2_orders (
  order_id    SERIAL  PRIMARY KEY,
  customer_id INTEGER NOT NULL REFERENCES q2_customers(customer_id),
  order_date  DATE    NOT NULL,
  amount      NUMERIC(10, 2) NOT NULL
);

INSERT INTO q2_customers (customer_id, name, email, joined_on) VALUES
  (1,  'Priya Nair',       'priya.nair@example.com',       CURRENT_DATE - 400),
  (2,  'Daniel Osei',      'daniel.osei@example.com',      CURRENT_DATE - 380),
  (3,  'Mei Lin',          'mei.lin@example.com',          CURRENT_DATE - 350),
  (4,  'Carlos Rivera',    'carlos.rivera@example.com',    CURRENT_DATE - 330),
  (5,  'Fatima Haidari',   'fatima.haidari@example.com',   CURRENT_DATE - 300),
  (6,  'Noah Bergström',   'noah.bergstrom@example.com',   CURRENT_DATE - 270),
  (7,  'Aditi Rao',        'aditi.rao@example.com',        CURRENT_DATE - 250),
  (8,  'Liam O''Connor',   'liam.oconnor@example.com',     CURRENT_DATE - 220),
  (9,  'Yuki Tanaka',      'yuki.tanaka@example.com',      CURRENT_DATE - 200),
  (10, 'Grace Mensah',     'grace.mensah@example.com',     CURRENT_DATE - 180),
  (11, 'Omar Siddiqui',    'omar.siddiqui@example.com',    CURRENT_DATE - 150),
  (12, 'Isabella Conti',   'isabella.conti@example.com',   CURRENT_DATE - 120),
  (13, 'Ben Fraser',       'ben.fraser@example.com',       CURRENT_DATE - 90),
  (14, 'Sana Malik',       'sana.malik@example.com',       CURRENT_DATE - 60),
  (15, 'Theo Papadopoulos','theo.papadopoulos@example.com',CURRENT_DATE - 30);

-- 70 orders unevenly distributed across the 15 customers -- some customers
-- have many orders, some have very few, so a naive per-row join (one row per
-- order) is visibly different from an aggregated per-customer view.
INSERT INTO q2_orders (customer_id, order_date, amount)
SELECT
  customer_id,
  CURRENT_DATE - (((n * 7) % 120))             AS order_date,
  ROUND((12.50 + ((n * 13) % 240))::numeric, 2) AS amount
FROM (
  SELECT n, (ARRAY[1,1,1,1,1,2,2,2,3,3,4,5,5,6,7,7,7,8,9,10,10,11,12,13,14,14,15])[1 + (n % 27)] AS customer_id
  FROM generate_series(1, 70) AS n
) sub;


-- Q3 -- employee salary history (stored procedure input)

DROP TABLE IF EXISTS q3_salary_changes CASCADE;
DROP TABLE IF EXISTS q3_employees CASCADE;

CREATE TABLE q3_employees (
  employee_id INTEGER PRIMARY KEY,
  name        TEXT    NOT NULL,
  department  TEXT    NOT NULL
);

CREATE TABLE q3_salary_changes (
  change_id     SERIAL  PRIMARY KEY,
  employee_id   INTEGER NOT NULL REFERENCES q3_employees(employee_id),
  effective_date DATE   NOT NULL,
  salary        NUMERIC(10, 2) NOT NULL,
  reason        TEXT    NOT NULL
);

INSERT INTO q3_employees (employee_id, name, department) VALUES
  (1,  'Hana Suzuki',     'Engineering'),
  (2,  'Marcus Webb',     'Engineering'),
  (3,  'Lucia Fernandez', 'Engineering'),
  (4,  'Idris Bello',     'Sales'),
  (5,  'Charlotte Dupont','Sales'),
  (6,  'Arun Krishnan',   'Sales'),
  (7,  'Emma Johansson',  'Marketing'),
  (8,  'Tariq Hassan',    'Marketing'),
  (9,  'Wei Zhang',       'Finance'),
  (10, 'Naledi Dlamini',  'Finance'),
  (11, 'Jack Sullivan',   'Operations'),
  (12, 'Rania Aziz',      'Operations');

-- Each of the 12 employees gets 4 historical salary-change rows (hire, two
-- reviews, one promotion/role change) with salary increasing over time
-- real history for a stored procedure to walk, not a single current value.
INSERT INTO q3_salary_changes (employee_id, effective_date, salary, reason)
SELECT
  e.employee_id,
  CURRENT_DATE - ((3 - s.step) * 180 + (e.employee_id * 5)) AS effective_date,
  (45000 + e.employee_id * 1800 + s.step * 4200)::numeric(10, 2) AS salary,
  (ARRAY['Hire', 'Annual Review', 'Promotion', 'Role Change'])[s.step + 1] AS reason
FROM q3_employees e
CROSS JOIN generate_series(0, 3) AS s(step)
ORDER BY e.employee_id, s.step;


-- Q4 -- customer attribute changes over time (SCD Type 2 input)

DROP TABLE IF EXISTS q4_customer_updates CASCADE;
DROP TABLE IF EXISTS q4_customers CASCADE;

CREATE TABLE q4_customers (
  customer_id INTEGER PRIMARY KEY,
  name        TEXT    NOT NULL
);

-- Raw, naturally-arriving update events as an upstream system would emit
-- them -- NOT already shaped as SCD Type 2 (no effective_from/effective_to
-- columns). The assignment's job is to version this into SCD Type 2; this
-- table is deliberately just a change-event log.
CREATE TABLE q4_customer_updates (
  update_id   SERIAL    PRIMARY KEY,
  customer_id INTEGER   NOT NULL REFERENCES q4_customers(customer_id),
  email       TEXT      NOT NULL,
  city        TEXT      NOT NULL,
  updated_at  TIMESTAMP NOT NULL
);

INSERT INTO q4_customers (customer_id, name) VALUES
  (1,  'Aiko Yamamoto'),
  (2,  'Brandon Clarke'),
  (3,  'Chidi Okafor'),
  (4,  'Diana Petrova'),
  (5,  'Elias Novak'),
  (6,  'Farah Jabari'),
  (7,  'Gustavo Lima'),
  (8,  'Hira Saeed'),
  (9,  'Ingrid Larsen'),
  (10, 'Jonas Kim'),
  (11, 'Keiko Watanabe'),
  (12, 'Luis Moreno'),
  (13, 'Mariam Haddad'),
  (14, 'Niamh Byrne'),
  (15, 'Oscar Lindqvist'),
  (16, 'Priyanka Desai'),
  (17, 'Quinn Alexander'),
  (18, 'Rosa Herrera');

-- Each customer gets 3 update events over time (original state, a city
-- move, and an email change) -- genuine before/after history to version,
-- not a single current-state row.
INSERT INTO q4_customer_updates (customer_id, email, city, updated_at)
SELECT
  c.customer_id,
  CASE WHEN s.step < 2
    THEN lower(replace(c.name, ' ', '.')) || '@example.com'
    ELSE lower(replace(c.name, ' ', '.')) || '.' || s.step || '@example.com'
  END AS email,
  (ARRAY['Austin', 'Denver', 'Seattle', 'Portland', 'Boston', 'Chicago'])[1 + ((c.customer_id + s.step) % 6)] AS city,
  (CURRENT_TIMESTAMP - ((2 - s.step) * 90 + c.customer_id) * INTERVAL '1 day') AS updated_at
FROM q4_customers c
CROSS JOIN generate_series(0, 2) AS s(step)
ORDER BY c.customer_id, s.step;


-- Q5 -- social app users and logins (daily active users)

DROP TABLE IF EXISTS q5_logins CASCADE;
DROP TABLE IF EXISTS q5_users CASCADE;

CREATE TABLE q5_users (
  user_id     INTEGER PRIMARY KEY,
  username    TEXT    NOT NULL,
  signup_date DATE    NOT NULL
);

CREATE TABLE q5_logins (
  login_id SERIAL    PRIMARY KEY,
  user_id  INTEGER   NOT NULL REFERENCES q5_users(user_id),
  login_at TIMESTAMP NOT NULL
);

INSERT INTO q5_users (user_id, username, signup_date)
SELECT
  n                                     AS user_id,
  'user_' || n                         AS username,
  CURRENT_DATE - (120 - n * 4)          AS signup_date
FROM generate_series(1, 25) AS n;

-- 260 login events spread unevenly across 25 users and the last 30 days --
-- some users log in daily, some rarely -- so a daily-active-users count
-- without a denormalized shape requires scanning and grouping raw events.
INSERT INTO q5_logins (user_id, login_at)
SELECT
  1 + (n % 25)                                                        AS user_id,
  (CURRENT_DATE - (n % 30)) + ((n % 24) * INTERVAL '1 hour')          AS login_at
FROM generate_series(1, 260) AS n;

-- Sanity check: expect 8/6/150, 15/70, 12/48, 18/54, 25/260.
SELECT
  (SELECT COUNT(*) FROM q1_products)        AS q1_products,
  (SELECT COUNT(*) FROM q1_stores)          AS q1_stores,
  (SELECT COUNT(*) FROM q1_sales)           AS q1_sales,
  (SELECT COUNT(*) FROM q2_customers)       AS q2_customers,
  (SELECT COUNT(*) FROM q2_orders)          AS q2_orders,
  (SELECT COUNT(*) FROM q3_employees)       AS q3_employees,
  (SELECT COUNT(*) FROM q3_salary_changes)  AS q3_salary_changes,
  (SELECT COUNT(*) FROM q4_customers)       AS q4_customers,
  (SELECT COUNT(*) FROM q4_customer_updates) AS q4_customer_updates,
  (SELECT COUNT(*) FROM q5_users)           AS q5_users,
  (SELECT COUNT(*) FROM q5_logins)          AS q5_logins;

