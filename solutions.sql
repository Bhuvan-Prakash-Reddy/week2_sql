-- Week 2 SQL / Data Warehousing Solutions (PostgreSQL)
-- Run seed.sql first, then execute this script.
-- Safe to re-run: drops and recreates only the new reporting objects.


-- Q1: Denormalized retail sales summary (category / region / date)

DROP TABLE IF EXISTS q1_sales_summary;

CREATE TABLE q1_sales_summary (
  sale_date         DATE           NOT NULL,
  sale_month        DATE           NOT NULL,
  category          TEXT           NOT NULL,
  region            TEXT           NOT NULL,
  total_quantity    INTEGER        NOT NULL,
  total_sales       NUMERIC(12, 2) NOT NULL,
  transaction_count INTEGER        NOT NULL,
  PRIMARY KEY (sale_date, category, region)
);

-- Supports fast filtering by time period, category, and region
CREATE INDEX idx_q1_sales_summary_month_cat_reg
  ON q1_sales_summary (sale_month, category, region);

INSERT INTO q1_sales_summary (
  sale_date,
  sale_month,
  category,
  region,
  total_quantity,
  total_sales,
  transaction_count
)
SELECT
  s.sale_date,
  DATE_TRUNC('month', s.sale_date)::DATE AS sale_month,
  p.category,
  st.region,
  SUM(s.quantity)                        AS total_quantity,
  SUM(s.amount)                          AS total_sales,
  COUNT(*)                               AS transaction_count
FROM q1_sales s
JOIN q1_products p ON p.product_id = s.product_id
JOIN q1_stores st  ON st.store_id  = s.store_id
GROUP BY s.sale_date, DATE_TRUNC('month', s.sale_date)::DATE, p.category, st.region;

-- fast reporting query (no joins needed)
SELECT
  sale_month,
  category,
  region,
  SUM(total_quantity) AS total_quantity,
  SUM(total_sales)    AS total_sales
FROM q1_sales_summary
GROUP BY sale_month, category, region
ORDER BY sale_month, category, region;



-- Q2: View showing total order value per customer

DROP VIEW IF EXISTS q2_customer_order_totals;

CREATE VIEW q2_customer_order_totals AS
SELECT
  c.customer_id,
  c.name,
  c.email,
  COUNT(o.order_id)              AS order_count,
  COALESCE(SUM(o.amount), 0.00)  AS total_order_value
FROM q2_customers c
LEFT JOIN q2_orders o ON o.customer_id = c.customer_id
GROUP BY c.customer_id, c.name, c.email;


SELECT *
FROM q2_customer_order_totals
ORDER BY total_order_value DESC;



-- Q3: Stored procedure calculating each employee's salary history

DROP PROCEDURE IF EXISTS q3_calculate_salary_history(INTEGER);
DROP TABLE IF EXISTS q3_employee_salary_history;

CREATE TABLE q3_employee_salary_history (
  employee_id      INTEGER        NOT NULL REFERENCES q3_employees(employee_id),
  employee_name    TEXT           NOT NULL,
  department       TEXT           NOT NULL,
  effective_from   DATE           NOT NULL,
  effective_to     DATE,
  salary           NUMERIC(10, 2) NOT NULL,
  previous_salary  NUMERIC(10, 2),
  salary_change    NUMERIC(10, 2),
  reason           TEXT           NOT NULL,
  PRIMARY KEY (employee_id, effective_from)
);

CREATE OR REPLACE PROCEDURE q3_calculate_salary_history(
  p_employee_id INTEGER DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
BEGIN
  -- Clear existing rows for all employees (or just the requested employee)
  DELETE FROM q3_employee_salary_history
  WHERE p_employee_id IS NULL OR employee_id = p_employee_id;

  -- Recompute full ordered salary timeline using LAG / LEAD
  INSERT INTO q3_employee_salary_history (
    employee_id,
    employee_name,
    department,
    effective_from,
    effective_to,
    salary,
    previous_salary,
    salary_change,
    reason
  )
  WITH ordered_changes AS (
    SELECT
      e.employee_id,
      e.name AS employee_name,
      e.department,
      sc.effective_date,
      LEAD(sc.effective_date) OVER (
        PARTITION BY sc.employee_id
        ORDER BY sc.effective_date, sc.change_id
      ) - 1 AS effective_to,
      sc.salary,
      LAG(sc.salary) OVER (
        PARTITION BY sc.employee_id
        ORDER BY sc.effective_date, sc.change_id
      ) AS previous_salary,
      sc.reason
    FROM q3_employees e
    JOIN q3_salary_changes sc ON sc.employee_id = e.employee_id
    WHERE p_employee_id IS NULL OR e.employee_id = p_employee_id
  )
  SELECT
    employee_id,
    employee_name,
    department,
    effective_date AS effective_from,
    effective_to,
    salary,
    previous_salary,
    salary - previous_salary AS salary_change,
    reason
  FROM ordered_changes
  ORDER BY employee_id, effective_date;
END;
$$;

-- Run for all employees
CALL q3_calculate_salary_history();


SELECT *
FROM q3_employee_salary_history
ORDER BY employee_id, effective_from;


-- Q4: Slowly Changing Dimension (SCD) Type 2 for customers

DROP TABLE IF EXISTS q4_dim_customer_scd2;

CREATE TABLE q4_dim_customer_scd2 (
  customer_sk    SERIAL    PRIMARY KEY,
  customer_id    INTEGER   NOT NULL,
  name           TEXT      NOT NULL,
  email          TEXT      NOT NULL,
  city           TEXT      NOT NULL,
  effective_from TIMESTAMP NOT NULL,
  effective_to   TIMESTAMP,
  is_current     BOOLEAN   NOT NULL DEFAULT TRUE,
  CHECK (effective_to IS NULL OR effective_to > effective_from)
);

-- Ensures each customer has at most one active (current) row
CREATE UNIQUE INDEX idx_q4_dim_customer_current
  ON q4_dim_customer_scd2 (customer_id)
  WHERE is_current = TRUE;

-- Initial load from q4_customers + q4_customer_updates
INSERT INTO q4_dim_customer_scd2 (
  customer_id,
  name,
  email,
  city,
  effective_from,
  effective_to,
  is_current
)
WITH versioned_updates AS (
  SELECT
    c.customer_id,
    c.name,
    u.email,
    u.city,
    u.updated_at AS effective_from,
    LEAD(u.updated_at) OVER (
      PARTITION BY u.customer_id
      ORDER BY u.updated_at, u.update_id
    ) AS effective_to
  FROM q4_customers c
  JOIN q4_customer_updates u ON u.customer_id = c.customer_id
)
SELECT
  customer_id,
  name,
  email,
  city,
  effective_from,
  effective_to,
  (effective_to IS NULL) AS is_current
FROM versioned_updates
ORDER BY customer_id, effective_from;

-- current record for every customer
SELECT *
FROM q4_dim_customer_scd2
WHERE is_current = TRUE
ORDER BY customer_id;

-- full history for one customer
SELECT *
FROM q4_dim_customer_scd2
WHERE customer_id = 1
ORDER BY effective_from;



-- Q5: Daily Active Users (DAU) summary with data integrity

DROP TABLE IF EXISTS q5_daily_active_users;

CREATE TABLE q5_daily_active_users (
  activity_date DATE      PRIMARY KEY,
  dau_count     INTEGER   NOT NULL CHECK (dau_count >= 0),
  total_logins  INTEGER   NOT NULL CHECK (total_logins >= dau_count),
  refreshed_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Safe, repeatable refresh from the normalized source table (q5_logins)
INSERT INTO q5_daily_active_users (
  activity_date,
  dau_count,
  total_logins,
  refreshed_at
)
SELECT
  login_at::DATE          AS activity_date,
  COUNT(DISTINCT user_id) AS dau_count,
  COUNT(*)                AS total_logins,
  CURRENT_TIMESTAMP       AS refreshed_at
FROM q5_logins
GROUP BY login_at::DATE
ON CONFLICT (activity_date) DO UPDATE
SET
  dau_count    = EXCLUDED.dau_count,
  total_logins = EXCLUDED.total_logins,
  refreshed_at = EXCLUDED.refreshed_at;

-- fast DAU report (single-table scan, one row per day)
SELECT
  activity_date,
  dau_count,
  total_logins
FROM q5_daily_active_users
ORDER BY activity_date DESC;

