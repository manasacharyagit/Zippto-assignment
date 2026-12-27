-- 1. How many **delivered orders** are there after cleaning (all 16 weeks)?

  select count(*) 
  FROM orders 
  where status = 'DELIVERED'

-- Answer 317851

 -- 2. What is the **net GMV** (GMV minus refunds) by city since launch? Rank the cities.

select city, 
sum(gmv) as net_gmv ,
dense_rank() over(order by sum(gmv) desc) as rankings
from orders
where DATE(created_at_IST)>= '2026-09-28' and status = 'DELIVERED'
GROUP BY city

city	net_gmv	rankings
Mumbai	25204061.61	1
Bengaluru	22896265.2	2
Gurugram	14782409.14	3
Hyderabad	11983292.94	4
Bombay	4546266.39	5
Bangalore	3297601.89	6
Blr	3289922.4	7
Bengaluru 	3285301.21	8
Hyderabad 	2622216.04	9
Gurgaon	2569348.78	10
Hyd	2527571.84	11


-- 3. What **share of orders** since launch are night orders (%)?

SELECT
    ROUND(
        100.0 * COUNT( CASE
            WHEN CAST(strftime('%H', created_at_IST) AS INTEGER) < 4
            THEN order_id
        END) / COUNT( order_id),
        2
    ) AS night_order_share_percentage
FROM orders
WHERE status = 'DELIVERED'
  AND gmv >= 0
  AND created_at_IST >= '2026-09-28 00:00:00';

-- Answer 16.89


 --  4. What is the **average order value** (GMV) of night orders and of day orders since launch?

SELECT
ROUND(AVG(
    case when CAST(STRFTIME("%H" , created_at_IST) as INTEGER)<4
    then gmv end
  ), 2) as 'avg_gmv_night',
  
ROUND(AVG(
    case when CAST(STRFTIME("%H" , created_at_IST) as INTEGER)>=4
    then gmv end
  ), 2) as 'avg_gmv_day'

from orders
where status = 'DELIVERED' and created_at_IST >= '2026-09-28 00:00:00' 
and gmv>0


avg_gmv_night	avg_gmv_day
473.8	573.82


-- 5. What is the **on-time %** (delivered within the promised minutes) for night and for day orders since launch?

SELECT
  ROUND(  (100.0 * COUNT(CASE
        WHEN delivered_minutes <= promised_minutes
        AND CAST(STRFTIME('%H', created_at_IST) AS INTEGER) < 4
        THEN order_id END)
    /
    COUNT(CASE
        WHEN CAST(STRFTIME('%H', created_at_IST) AS INTEGER) < 4
        THEN order_id END)),2) AS on_time_night,

 ROUND( (100.0 * COUNT(CASE
        WHEN delivered_minutes <= promised_minutes
        AND CAST(STRFTIME('%H', created_at_IST) AS INTEGER) >= 4
        THEN order_id END)
    /
    COUNT(CASE
        WHEN CAST(STRFTIME('%H', created_at_IST) AS INTEGER) >= 4
        THEN order_id END)), 2)AS on_time_day

FROM orders
WHERE status = 'DELIVERED' and created_at_IST >= '2026-09-28 00:00:00'


on_time_night	on_time_day
80.31	66.58


-- 6. What is the **contribution margin per order** for night and for day orders since launch (net revenue after discounts, minus rider cost, packaging and night store cost, including store-nights with no orders)?

WITH refunds AS (
    SELECT
        SUBSTR(order_id, 1, LENGTH(order_id) - 2) AS original_id,
        SUM(gmv) AS refund_gmv
    FROM orders
    WHERE gmv < 0
    GROUP BY original_id
)

SELECT
    CASE
        WHEN CAST(STRFTIME('%H', o.created_at_IST) AS INTEGER) < 4
        THEN 'Night'
        ELSE 'Day'
    END AS period,

    COUNT(*) AS total_orders,

    ROUND((
        SUM(
            0.22 * (o.gmv + COALESCE(r.refund_gmv, 0) - o.discount)
            + o.delivery_fee
        )
        -
        SUM((
            SELECT rider_cost_per_order
            FROM cost_rider_by_hour
            WHERE hour = CAST(STRFTIME('%H', o.created_at_IST) AS INTEGER)
        ))
        -
        COUNT(*) * 7
        -
        CASE
            WHEN CAST(STRFTIME('%H', o.created_at_IST) AS INTEGER) < 4
            THEN
                (SELECT COUNT(*) FROM stores WHERE night_enabled = 1)
                * 2300
                * (
                    SELECT CAST(
                        julianday(MAX(DATE(created_at_IST)))
                        - julianday('2026-09-28') AS INTEGER
                    ) + 1
                    FROM orders
                )
            ELSE 0
        END
    ) / COUNT(*), 2) AS contribution_margin_per_order

FROM orders o

LEFT JOIN refunds r
ON o.order_id = r.original_id

WHERE o.status = 'DELIVERED'
AND o.created_at_IST >= '2026-09-28 00:00:00'
AND o.is_test = 0

GROUP BY period;

period	total_orders	contribution_margin_per_order
Day	144383	94.88
Night	29341	-25.62



-- 7. Which **city** has the most negative contribution margin per night order?

WITH refunds AS (
    SELECT
        REPLACE(order_id, '-R', '') AS original_id,
        SUM(gmv) AS refund_gmv
    FROM orders
    WHERE gmv < 0
    GROUP BY original_id
),

city_summary AS (
    SELECT
        o.city,
        COUNT(*) AS total_night_orders,

        SUM(
            0.22 * (o.gmv + COALESCE(r.refund_gmv, 0) - o.discount)
            + o.delivery_fee
        ) AS total_revenue,

        SUM(c.rider_cost_per_order) AS total_rider_cost

    FROM orders o

    LEFT JOIN refunds r
        ON o.order_id = r.original_id

    JOIN cost_rider_by_hour c
        ON c.hour = CAST(STRFTIME('%H', o.created_at_IST) AS INTEGER)

    WHERE o.status = 'DELIVERED'
    AND o.is_test = 0
    AND o.created_at_IST >= '2026-09-28 00:00:00'
    AND CAST(STRFTIME('%H', o.created_at_IST) AS INTEGER) < 4

    GROUP BY o.city
)

SELECT
    city,
    total_night_orders,

    ROUND((
        total_revenue
        - total_rider_cost
        - total_night_orders * 7
        - (
            (SELECT COUNT(*) FROM stores s
             WHERE s.city = city_summary.city
             AND s.night_enabled = 1)
            * 2300
            * (
                SELECT CAST(
                    julianday(MAX(DATE(created_at_IST)))
                    - julianday('2026-09-28') AS INTEGER
                ) + 1
                FROM orders
            )
        )
    ) / total_night_orders, 2) AS contribution_margin_per_night_order

FROM city_summary
ORDER BY contribution_margin_per_night_order ASC;

city	total_night_orders	contribution_margin_per_night_order
Hyderabad	3584	-98.43
Gurugram	4463	-72.84
Bengaluru	7021	-27.9
Mumbai	7603	-23.81
Hyderabad 	756	43.9
Bombay	1369	44.61
Bengaluru 	1031	45.33
Bangalore	1025	45.77
Gurgaon	776	45.95
Blr	993	46.11
Hyd	720	46.64




-- 8. What is the **night repeat rate**: of customers with at least one night order since launch, what % placed 2 or more?

with helper as (SELECT c.customer_id , 
count(o.order_id) as order_count
from customers c 
INNER JOIN orders o 
on c.customer_id = o.customer_id
where CAST(STRFTIME('%H', o.created_at_IST) AS INTEGER) < 4
and o.created_at_IST >= '2026-09-28 00:00:00'

GROUP BY c.customer_id
)

SELECT 
ROUND(100.0 * COUNT(
  CASE WHEN order_count >=2 then 1 end
  )/COUNT(order_count),2)  as "% of customers placing two or more orders at night"
from helper


% of customers placing two or more orders at night
77.94


-- 9. What is the **refund rate** (refunded GMV as % of GMV) for night and for day orders since launch?

SELECT
100.0* 
ABS(SUM(
  CASE WHEN gmv < 0 then gmv end
)) / SUM(gmv) as refunded_GMV_rate_night

from orders
where CAST(STRFTIME('%H', created_at_IST) AS INTEGER) < 4
and created_at_IST >= '2026-09-28 00:00:00'


refunded_GMV_rate_night
3.6889260283623035

-- 10. How many **duplicate order rows** did you remove?
-- I have removed 3,702 duplicate order rows through EXCEL power query as data cleaning process


-- 11. How many **raw rows** have timestamps stamped in UTC?

SELECT
COUNT(
  CASE WHEN created_at like '%z' then 1 END
) as UTC_timestamp_count
FROM orders

UTC_timestamp_count
101137


--12. Experiment: how many **night orders per assigned user** did the free-delivery group and the control group place since launch, and what is the % lift?

WITH group_rates AS (
    SELECT
        e.experiment_group,
        1.0 * COUNT(o.order_id) / COUNT(DISTINCT e.customer_id)
        AS orders_per_user

    FROM experiment_assignment e

    LEFT JOIN orders o
    ON e.customer_id = o.customer_id
    AND CAST(STRFTIME('%H', o.created_at_IST) AS INTEGER) < 4
    AND o.created_at_IST >= '2026-09-28 00:00:00'
    AND o.status = 'DELIVERED'
    AND o.is_test = 0

    GROUP BY e.experiment_group
)

SELECT
    ROUND(MAX(CASE WHEN experiment_group = 'free_delivery'
        THEN orders_per_user END), 4) AS free_delivery_orders_per_user_night,

    ROUND(MAX(CASE WHEN experiment_group = 'control'
        THEN orders_per_user END), 4) AS control_orders_per_user_night,

    ROUND(100.0 * (
        MAX(CASE WHEN experiment_group = 'free_delivery'
            THEN orders_per_user END)
        -
        MAX(CASE WHEN experiment_group = 'control'
            THEN orders_per_user END)
    ) / MAX(CASE WHEN experiment_group = 'control'
        THEN orders_per_user END), 2) AS lift_percentage

FROM group_rates;


free_delivery_orders_per_user_night	control_orders_per_user_night	lift_percentage
0.7466	0.6501	14.84







