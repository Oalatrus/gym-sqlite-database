# Gym SQLite Database

A relational database for gym members, membership plans and renewals, payments,
trainers, classes, and bookings. Seven tables use foreign keys, checks, and triggers
to enforce paid membership coverage, class capacity, trainer availability, and
payment and attendance history. All people are John Doe or Jane Doe placeholders;
use IDs to distinguish them. Emails use `example.com`; phone numbers are omitted.

## Database diagram

```mermaid
erDiagram
    MEMBER ||..o{ MEMBERSHIP : holds
    MEMBERSHIP_PLAN ||..o{ MEMBERSHIP : defines
    MEMBERSHIP ||..o{ PAYMENT : receives
    TRAINER ||..o{ FITNESS_CLASS : leads
    FITNESS_CLASS ||..o{ CLASS_BOOKING : has
    MEMBER ||..o{ CLASS_BOOKING : makes
```

## Run locally

Use the SQLite CLI (3.37+) from this folder with a new database file:

```sh
sqlite3 -bail gym.db < schema.sql
sqlite3 -bail gym.db < seed.sql
sqlite3 -header -column -bail gym.db < queries.sql
```

Enable `PRAGMA foreign_keys = ON;` and `PRAGMA recursive_triggers = ON;` on each
connection. Class timestamps use the machine's local time. The seed replays
historical events in November 2026, so the machine clock must be after November 28,
2026. Reports use December 3, 2026 as a fixed reference date. The two update demos
record a payment and cancel a booking, then roll back their changes automatically.

Run the tests with Python 3; no packages are required. Each test creates a fresh
in-memory database.

```sh
python3 -B -m unittest discover -s tests -v
```

## Example queries

These results come from the unchanged seed data. Run queries with
`sqlite3 -header -column gym.db`.

Payments collected by month:

```sql
SELECT strftime('%Y-%m', payment_date) AS month,
       COUNT(*) AS payments, SUM(amount) AS collected
FROM PAYMENT
GROUP BY month
ORDER BY month;
```

| month | payments | collected |
| --- | ---: | ---: |
| 2026-11 | 10 | 1100 |
| 2026-12 | 2 | 135 |

Outstanding membership balances:

```sql
SELECT m.membership_id, m.member_id,
       m.agreed_price - COALESCE(SUM(p.amount), 0) AS balance
FROM MEMBERSHIP m
LEFT JOIN PAYMENT p ON p.membership_id = m.membership_id
GROUP BY m.membership_id, m.member_id, m.agreed_price
HAVING balance > 0
ORDER BY m.membership_id;
```

| membership_id | member_id | balance |
| ---: | ---: | ---: |
| 7 | 6 | 35 |
| 11 | 10 | 50 |

Available seats in scheduled classes:

```sql
SELECT f.class_id, f.class_title,
       f.capacity - COUNT(b.booking_id) AS seats_left
FROM FITNESS_CLASS f
LEFT JOIN CLASS_BOOKING b ON b.class_id = f.class_id
    AND b.booking_status <> 'Cancelled'
WHERE f.class_status = 'Scheduled'
GROUP BY f.class_id, f.class_title, f.capacity
ORDER BY f.class_id;
```

| class_id | class_title | seats_left |
| ---: | --- | ---: |
| 4 | Strength Basics | 0 |
| 5 | Evening Yoga | 1 |
| 6 | Cardio Circuit | 4 |
| 8 | Introduction to Weights | 5 |
