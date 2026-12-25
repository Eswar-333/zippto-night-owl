-- Zippto Night Owl: Q1-Q12 Reference Queries (DuckDB)
-- Run from the repo root (zippto-night-owl).

-- Q1: Delivered orders across all 16 weeks
SELECT COUNT(*) AS delivered_16w
FROM read_parquet('data/clean/orders_clean_16w.parquet')
WHERE status = 'DELIVERED';

-- Q2: Net GMV by city since launch (verify REFUNDED sign convention before subtracting)
SELECT
    city_clean AS city,
    SUM(gmv) AS gross_gmv,
    SUM(CASE WHEN status = 'REFUNDED' OR gmv < 0 THEN ABS(gmv) ELSE 0 END) AS refunds_abs,
    SUM(gmv) - SUM(CASE WHEN status = 'REFUNDED' OR gmv < 0 THEN ABS(gmv) ELSE 0 END) AS net_gmv_check
FROM read_parquet('data/clean/orders_since_launch.parquet')
GROUP BY 1
ORDER BY net_gmv_check DESC;

-- Q3: Night share of delivered orders since launch (%)
SELECT
    COUNT(*) FILTER (WHERE status = 'DELIVERED' AND is_night) * 100.0
    / NULLIF(COUNT(*) FILTER (WHERE status = 'DELIVERED'), 0) AS night_share_pct
FROM read_parquet('data/clean/orders_since_launch.parquet');

-- Q4, Q5, Q9: AOV, On-Time %, and Refund Rate (Night vs Day)
SELECT
    CASE WHEN is_night THEN 'night' ELSE 'day' END AS period,
    AVG(gmv) FILTER (WHERE status = 'DELIVERED') AS aov_delivered,
    AVG(CASE WHEN on_time THEN 1.0 ELSE 0.0 END) FILTER (WHERE status = 'DELIVERED') * 100.0 AS on_time_pct,
    SUM(ABS(gmv)) FILTER (WHERE status = 'REFUNDED' OR gmv < 0) * 100.0 / NULLIF(SUM(ABS(gmv)), 0) AS refund_rate_pct
FROM read_parquet('data/clean/orders_since_launch.parquet')
GROUP BY 1;

-- Q6 & Q7: Contribution Margin per order (including zero-order night store costs)
WITH date_bounds AS (
    SELECT
        DATE '2026-09-28' AS start_date,
        CAST(MAX(order_date_ist) AS DATE) AS end_date
    FROM read_parquet('data/clean/orders_since_launch.parquet')
),
night_calendar AS (
    SELECT
        s.store_id,
        CASE LOWER(TRIM(s.city))
            WHEN 'bengaluru' THEN 'Bengaluru' WHEN 'bangalore' THEN 'Bengaluru' WHEN 'blr' THEN 'Bengaluru'
            WHEN 'mumbai' THEN 'Mumbai' WHEN 'bombay' THEN 'Mumbai'
            WHEN 'gurugram' THEN 'Gurugram' WHEN 'gurgaon' THEN 'Gurugram'
            WHEN 'hyderabad' THEN 'Hyderabad' WHEN 'hyd' THEN 'Hyderabad'
            ELSE s.city
        END AS city,
        CAST(d.generate_series AS DATE) AS night_date
    FROM read_csv_auto('data/raw/stores.csv') s
    CROSS JOIN date_bounds b
    CROSS JOIN generate_series(b.start_date, b.end_date, INTERVAL 1 DAY) d
    WHERE s.night_enabled = TRUE
),
night_store_cost AS (
    SELECT city, COUNT(*) * 2300.0 AS total_night_store_cost
    FROM night_calendar
    GROUP BY 1
),
order_econ AS (
    SELECT
        o.city_clean AS city,
        o.is_night,
        COUNT(*) AS delivered_orders,
        SUM(0.22 * (o.gmv - o.discount) + o.delivery_fee) AS net_revenue,
        SUM(r.rider_cost_per_order) AS rider_cost,
        COUNT(*) * 7.0 AS packaging_cost
    FROM read_parquet('data/clean/orders_since_launch.parquet') o
    JOIN read_csv_auto('data/raw/cost_rider_by_hour.csv') r ON o.order_hour_ist = r.hour
    WHERE o.status = 'DELIVERED'
    GROUP BY 1, 2
)
SELECT
    e.city,
    CASE WHEN e.is_night THEN 'night' ELSE 'day' END AS period,
    e.delivered_orders,
    e.net_revenue - e.rider_cost - e.packaging_cost
        - (CASE WHEN e.is_night THEN COALESCE(n.total_night_store_cost, 0) ELSE 0 END) AS total_margin,
    (
        e.net_revenue - e.rider_cost - e.packaging_cost
        - (CASE WHEN e.is_night THEN COALESCE(n.total_night_store_cost, 0) ELSE 0 END)
    ) / e.delivered_orders AS margin_per_order
FROM order_econ e
LEFT JOIN night_store_cost n ON e.city = n.city
ORDER BY period DESC, margin_per_order ASC;

-- Q8: Night repeat rate (% of night customers with 2+ delivered night orders)
WITH cust_nights AS (
    SELECT customer_id, COUNT(*) AS n_orders
    FROM read_parquet('data/clean/orders_since_launch.parquet')
    WHERE status = 'DELIVERED' AND is_night
    GROUP BY 1
)
SELECT COUNT(*) FILTER (WHERE n_orders >= 2) * 100.0 / COUNT(*) AS night_repeat_rate_pct
FROM cust_nights;

-- Q10 & Q11: Audit counts recorded in 01_data_cleaning.ipynb
-- exact_dupes_removed: 1133 | test_rows_removed: 911 | utc_raw_rows: 102224

-- Q12: Experiment lift (night delivered orders per assigned user)
SELECT
    e.experiment_group,
    COUNT(DISTINCT e.customer_id) AS assigned_users,
    COUNT(o.order_id) AS night_delivered_orders,
    COUNT(o.order_id) * 1.0 / COUNT(DISTINCT e.customer_id) AS orders_per_user
FROM read_csv_auto('data/raw/experiment_assignment.csv') e
LEFT JOIN read_parquet('data/clean/orders_since_launch.parquet') o
    ON e.customer_id = o.customer_id
    AND o.status = 'DELIVERED'
    AND o.is_night
GROUP BY 1;
