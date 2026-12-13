# Week 2 SQL & Data Warehousing Assignment

## Files

- [`seed.sql`](seed.sql) — Creates and populates the five mini-schemas (`q1_` to `q5_`).
- [`solutions.sql`](solutions.sql) — Complete, runnable SQL solutions for all five questions.

## How to Run

```bash
psql -d your_database -f seed.sql
psql -d your_database -f solutions.sql
```

---

## Q1: Denormalizing Retail Sales for Faster Reporting

**Scenario:** Reporting sales by product category, region, and time period is slow because it requires a 3-way join (`q1_sales`, `q1_products`, `q1_stores`) and a `GROUP BY` on every query.

### Design Decision & Reasoning

- **Approach:** Build a pre-aggregated daily summary table (`q1_sales_summary`) storing `sale_date`, `sale_month`, `category`, `region`, `total_quantity`, `total_sales`, and `transaction_count`.
- **Why this works:**
  - Removes the 3-way join from reporting queries — dashboards read from a single flat table.
  - Dramatically reduces row count because many individual sales are rolled up into one row per `(sale_date, category, region)`.
  - Pre-computing `sale_month` makes monthly rollups simple and avoids repeating `DATE_TRUNC` on every query.
  - Adding a composite index on `(sale_month, category, region)` speeds up common filters and groupings.
- **Data Integrity & Trade-off:** Keep the original normalized tables (`q1_sales`, `q1_products`, `q1_stores`) as the source of truth. The summary table uses slightly more storage and must be refreshed (e.g., nightly or on a schedule), which is a standard trade-off for fast read-heavy analytics.
- **Implementation:** See Q1 in [`solutions.sql`](solutions.sql).

---

## Q2: View for Total Order Value per Customer

**Scenario:** Provide a reusable way to see total order value per customer from `q2_customers` and `q2_orders`.

### Design Decision & Reasoning

- **Approach:** Create a standard SQL `VIEW` (`q2_customer_order_totals`) that joins `q2_customers` to `q2_orders` and aggregates per customer.
- **Why this works:**
  - **Always up to date:** A regular view queries the live base tables, so new orders appear immediately with zero refresh logic.
  - **No extra storage:** Only the query definition is stored.
  - **Prevents common bugs:**
    - Uses `LEFT JOIN` (not `INNER JOIN`) so customers with zero orders still appear.
    - Uses `COALESCE(SUM(o.amount), 0.00)` so zero-order customers show `0.00` instead of `NULL`.
    - Uses `COUNT(o.order_id)` instead of `COUNT(*)` so a customer with zero orders shows `0` orders, not `1`.
- **When to change it:** If `q2_orders` grows to millions of rows and queries become slow, switch to a `MATERIALIZED VIEW` refreshed on a schedule.
- **Implementation:** See Q2 in [`solutions.sql`](solutions.sql).

---

## Q3: Stored Procedure for Employee Salary History

**Scenario:** Calculate each employee's salary history (effective period, previous salary, change amount, and reason) from `q3_employees` and `q3_salary_changes`.

### Design Decision & Reasoning

- **Approach:** Create a PostgreSQL stored procedure `q3_calculate_salary_history(p_employee_id INTEGER DEFAULT NULL)` that builds/refreshes a dedicated table `q3_employee_salary_history`.
- **Why a target table + `PROCEDURE`:**
  - In PostgreSQL, `CREATE PROCEDURE` performs database actions (like populating/refreshing a table) rather than returning a result set directly. Writing to `q3_employee_salary_history` makes the history easy to query repeatedly without recalculating.
  - Accepting an optional `p_employee_id` parameter lets you rebuild either **all employees** (`CALL q3_calculate_salary_history();`) or **one employee** (`CALL q3_calculate_salary_history(1);`).
- **Why `LAG` and `LEAD` window functions:**
  - `LAG(salary)` retrieves the previous salary cleanly in one pass without self-joins.
  - `LEAD(effective_date) - 1` sets each salary period's `effective_to` date, leaving the current active salary as `NULL`.
  - Ordering by `(effective_date, change_id)` ensures deterministic results if two changes ever share the same date.
- **Idempotency:** Deleting the target employee's old rows before inserting makes the procedure safe to re-run without creating duplicates.
- **Implementation:** See Q3 in [`solutions.sql`](solutions.sql).

---

## Q4: Slowly Changing Dimension (SCD) Type 2 for Customers

**Scenario:** Track customer attribute changes (`email`, `city`) over time from the raw change log `q4_customer_updates` without losing previous values.

### Design Decision & Reasoning

- **Why SCD Type 2:** Instead of overwriting old values (Type 1), each change inserts a **new versioned row**. This preserves complete history so past reports still reflect where a customer lived or what email they used at that time.
- **Key columns:**
  - `customer_sk` (**surrogate key**): Uniquely identifies each version of a customer row, since `customer_id` repeats across versions.
  - `customer_id` (**natural/business key**): Groups all versions of the same customer together.
  - `effective_from` / `effective_to`: Defines the exact time window each version was valid (`effective_to IS NULL` means still active).
  - `is_current`: Boolean flag for fast filtering of current records (`WHERE is_current = TRUE`).
- **Integrity safeguards:**
  - `CHECK (effective_to IS NULL OR effective_to > effective_from)` prevents invalid date ranges.
  - **Partial unique index** on `(customer_id) WHERE is_current = TRUE` guarantees no customer can ever accidentally have two active rows.
- **Ongoing updates (after initial load):** When a new change arrives for a customer and `email` or `city` differs from their current row:
  1. `UPDATE` the current row to set `effective_to = new_timestamp` and `is_current = FALSE`.
  2. `INSERT` the new row with `effective_from = new_timestamp`, `effective_to = NULL`, and `is_current = TRUE`.
- **Implementation:** See Q4 in [`solutions.sql`](solutions.sql).

---

## Q5: Denormalizing Daily Active Users (DAU) While Keeping Data Integrity

**Scenario:** Counting Daily Active Users from `q5_logins` is slow because it scans all raw login events and computes `COUNT(DISTINCT user_id)` on every report.

### Design Decision & Reasoning

- **Approach:** Keep the normalized tables (`q5_users`, `q5_logins`) as the source of truth, and maintain a pre-aggregated daily summary table (`q5_daily_active_users`) with one row per day.
- **Why this improves performance:** A 30-day DAU report reads just **30 rows** instead of scanning thousands or millions of raw login events.
- **How data integrity is maintained:**
  1. **Normalized source untouched:** `q5_users` and `q5_logins` keep their primary keys, foreign keys, and full raw audit trail.
  2. **Table constraints:**
     - `PRIMARY KEY (activity_date)` prevents duplicate entries for the same day.
     - `CHECK (dau_count >= 0)` and `CHECK (total_logins >= dau_count)` catch impossible values.
  3. **Accurate deduplication:** Uses `COUNT(DISTINCT user_id)` during refresh so a user logging in multiple times on the same day is counted only once.
  4. **Idempotent upsert:** Uses `INSERT ... ON CONFLICT (activity_date) DO UPDATE` so re-running the refresh always reconciles cleanly with `q5_logins` without creating duplicates.
- **Future extension:** If weekly/monthly active users (WAU/MAU) or retention metrics are needed later, add a `(activity_date, user_id)` daily-distinct table rather than trying to sum daily `dau_count` (since summing DAU double-counts returning users).
- **Implementation:** See Q5 in [`solutions.sql`](solutions.sql).

