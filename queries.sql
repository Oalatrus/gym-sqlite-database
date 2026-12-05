-- Fixed reference date keeps report results reproducible.
PRAGMA foreign_keys = ON;
PRAGMA recursive_triggers = ON;

SELECT m.member_id, m.first_name || ' ' || m.last_name AS member,
       ms.membership_id, ms.end_date
FROM MEMBER m
JOIN MEMBERSHIP ms ON ms.member_id = m.member_id
WHERE '2026-12-03' BETWEEN ms.start_date AND ms.end_date
    AND ROUND(COALESCE((
        SELECT SUM(p.amount)
        FROM PAYMENT p
        WHERE p.membership_id = ms.membership_id
            AND p.payment_date <= '2026-12-03'
    ), 0), 2) = ms.agreed_price
ORDER BY m.member_id;

SELECT m.member_id, m.first_name || ' ' || m.last_name AS member,
       ms.membership_id, ms.end_date
FROM MEMBERSHIP ms
JOIN MEMBER m ON m.member_id = ms.member_id
WHERE ms.end_date BETWEEN '2026-12-03' AND date('2026-12-03', '+14 days')
ORDER BY ms.end_date, ms.membership_id;

SELECT m.member_id, m.first_name || ' ' || m.last_name AS member,
       ms.membership_id, ms.agreed_price,
       ROUND(COALESCE(SUM(p.amount), 0), 2) AS paid,
       ROUND(ms.agreed_price - COALESCE(SUM(p.amount), 0), 2) AS balance
FROM MEMBERSHIP ms
JOIN MEMBER m ON m.member_id = ms.member_id
LEFT JOIN PAYMENT p ON p.membership_id = ms.membership_id
GROUP BY ms.membership_id, m.member_id, m.first_name, m.last_name, ms.agreed_price
HAVING balance > 0
ORDER BY ms.membership_id;

SELECT strftime('%Y-%m', payment_date) AS month,
       COUNT(*) AS payments, ROUND(SUM(amount), 2) AS collected
FROM PAYMENT
GROUP BY month
ORDER BY month;

SELECT pl.plan_name, COUNT(ms.membership_id) AS purchases,
       ROUND(COALESCE(SUM(ms.agreed_price), 0), 2) AS sales_value
FROM MEMBERSHIP_PLAN pl
LEFT JOIN MEMBERSHIP ms ON ms.plan_id = pl.plan_id
GROUP BY pl.plan_id, pl.plan_name
ORDER BY pl.plan_id;

SELECT b.booking_id, m.member_id,
       m.first_name || ' ' || m.last_name AS member, b.booking_status
FROM CLASS_BOOKING b
JOIN MEMBER m ON m.member_id = b.member_id
WHERE b.class_id = 4 AND b.booking_status <> 'Cancelled'
ORDER BY b.booking_id;

SELECT f.class_id, f.class_title, date(f.start_at) AS class_date,
       f.capacity, COUNT(b.booking_id) AS reserved,
       f.capacity - COUNT(b.booking_id) AS seats_left
FROM FITNESS_CLASS f
LEFT JOIN CLASS_BOOKING b ON b.class_id = f.class_id
    AND b.booking_status <> 'Cancelled'
WHERE f.class_status = 'Scheduled'
GROUP BY f.class_id, f.class_title, f.start_at, f.capacity
ORDER BY f.start_at, f.class_id;

SELECT f.class_id, f.class_title,
       SUM(CASE WHEN b.booking_status = 'Attended' THEN 1 ELSE 0 END) AS attended,
       SUM(CASE WHEN b.booking_status = 'No-show' THEN 1 ELSE 0 END) AS no_shows
FROM FITNESS_CLASS f
LEFT JOIN CLASS_BOOKING b ON b.class_id = f.class_id
WHERE f.class_status = 'Completed'
GROUP BY f.class_id, f.class_title
ORDER BY f.class_id;

SELECT f.class_title, COUNT(DISTINCT f.class_id) AS occurrences,
       COUNT(b.booking_id) AS reservations
FROM FITNESS_CLASS f
LEFT JOIN CLASS_BOOKING b ON b.class_id = f.class_id
    AND b.booking_status <> 'Cancelled'
WHERE f.class_status <> 'Cancelled'
GROUP BY f.class_title
ORDER BY reservations DESC, f.class_title;

SELECT m.member_id, m.first_name || ' ' || m.last_name AS member, m.email
FROM MEMBER m
WHERE NOT EXISTS (
    SELECT 1
    FROM CLASS_BOOKING b
    WHERE b.member_id = m.member_id
)
ORDER BY m.member_id;

-- Each update demonstration restores the seed data.
SAVEPOINT payment_demo;

SELECT ms.membership_id, ms.agreed_price,
       ROUND(COALESCE(SUM(p.amount), 0), 2) AS paid,
       ROUND(ms.agreed_price - COALESCE(SUM(p.amount), 0), 2) AS balance
FROM MEMBERSHIP ms
LEFT JOIN PAYMENT p ON p.membership_id = ms.membership_id
WHERE ms.membership_id = 7
GROUP BY ms.membership_id, ms.agreed_price;

INSERT INTO PAYMENT (payment_id, membership_id, payment_date, amount, payment_method)
VALUES (13, 7, '2026-12-03', 35.00, 'Card');

SELECT ms.membership_id, ms.agreed_price,
       ROUND(COALESCE(SUM(p.amount), 0), 2) AS paid,
       ROUND(ms.agreed_price - COALESCE(SUM(p.amount), 0), 2) AS balance
FROM MEMBERSHIP ms
LEFT JOIN PAYMENT p ON p.membership_id = ms.membership_id
WHERE ms.membership_id = 7
GROUP BY ms.membership_id, ms.agreed_price;

ROLLBACK TO payment_demo;
RELEASE payment_demo;

SAVEPOINT booking_demo;

SELECT b.booking_id, b.booking_status, f.capacity,
       (SELECT COUNT(*) FROM CLASS_BOOKING x
        WHERE x.class_id = f.class_id AND x.booking_status <> 'Cancelled') AS reserved,
       f.capacity - (SELECT COUNT(*) FROM CLASS_BOOKING x
                     WHERE x.class_id = f.class_id
                         AND x.booking_status <> 'Cancelled') AS seats_left
FROM CLASS_BOOKING b
JOIN FITNESS_CLASS f ON f.class_id = b.class_id
WHERE b.booking_id = 12;

UPDATE CLASS_BOOKING
SET booking_status = 'Cancelled'
WHERE booking_id = 12;

SELECT b.booking_id, b.booking_status, f.capacity,
       (SELECT COUNT(*) FROM CLASS_BOOKING x
        WHERE x.class_id = f.class_id AND x.booking_status <> 'Cancelled') AS reserved,
       f.capacity - (SELECT COUNT(*) FROM CLASS_BOOKING x
                     WHERE x.class_id = f.class_id
                         AND x.booking_status <> 'Cancelled') AS seats_left
FROM CLASS_BOOKING b
JOIN FITNESS_CLASS f ON f.class_id = b.class_id
WHERE b.booking_id = 12;

ROLLBACK TO booking_demo;
RELEASE booking_demo;
