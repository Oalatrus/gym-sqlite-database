PRAGMA foreign_keys = ON;
PRAGMA recursive_triggers = ON;

CREATE TABLE MEMBER (
    member_id INTEGER PRIMARY KEY
        CHECK(member_id > 0),
    first_name VARCHAR(50) NOT NULL
        CHECK(length(trim(first_name)) BETWEEN 1 AND 50),
    last_name VARCHAR(50) NOT NULL
        CHECK(length(trim(last_name)) BETWEEN 1 AND 50),
    email VARCHAR(254) NOT NULL COLLATE NOCASE UNIQUE
        CHECK(length(email) BETWEEN 3 AND 254),
    phone VARCHAR(25)
        CHECK(phone IS NULL OR length(phone) BETWEEN 1 AND 25),
    registration_date DATE NOT NULL
        CHECK(length(registration_date) = 10
            AND date(registration_date, '+0 days') IS NOT NULL
            AND date(registration_date, '+0 days') = registration_date)
);

CREATE TABLE MEMBERSHIP_PLAN (
    plan_id INTEGER PRIMARY KEY
        CHECK(plan_id > 0),
    plan_name VARCHAR(80) NOT NULL COLLATE NOCASE UNIQUE
        CHECK(length(trim(plan_name)) BETWEEN 1 AND 80),
    duration_days INTEGER NOT NULL
        CHECK(typeof(duration_days) = 'integer' AND duration_days > 0),
    current_price DECIMAL(10, 2) NOT NULL
        CHECK(typeof(current_price) IN ('integer', 'real')
            AND current_price > 0
            AND current_price <= 99999999.99
            AND current_price = round(current_price, 2)),
    available_for_sale CHAR(1) NOT NULL
        CHECK(available_for_sale IN ('Y', 'N'))
);

CREATE TABLE MEMBERSHIP (
    membership_id INTEGER PRIMARY KEY
        CHECK(membership_id > 0),
    member_id INTEGER NOT NULL REFERENCES MEMBER(member_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    plan_id INTEGER NOT NULL REFERENCES MEMBERSHIP_PLAN(plan_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    start_date DATE NOT NULL
        CHECK(length(start_date) = 10
            AND date(start_date, '+0 days') IS NOT NULL
            AND date(start_date, '+0 days') = start_date),
    end_date DATE NOT NULL
        CHECK(length(end_date) = 10
            AND date(end_date, '+0 days') IS NOT NULL
            AND date(end_date, '+0 days') = end_date),
    agreed_price DECIMAL(10, 2) NOT NULL
        CHECK(typeof(agreed_price) IN ('integer', 'real')
            AND agreed_price > 0
            AND agreed_price <= 99999999.99
            AND agreed_price = round(agreed_price, 2)),
    CHECK(end_date >= start_date)
);

CREATE TABLE PAYMENT (
    payment_id INTEGER PRIMARY KEY
        CHECK(payment_id > 0),
    membership_id INTEGER NOT NULL REFERENCES MEMBERSHIP(membership_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    payment_date DATE NOT NULL
        CHECK(length(payment_date) = 10
            AND date(payment_date, '+0 days') IS NOT NULL
            AND date(payment_date, '+0 days') = payment_date),
    amount DECIMAL(10, 2) NOT NULL
        CHECK(typeof(amount) IN ('integer', 'real')
            AND amount > 0
            AND amount <= 99999999.99
            AND amount = round(amount, 2)),
    payment_method VARCHAR(4) NOT NULL
        CHECK(payment_method IN ('Cash', 'Card'))
);

CREATE TABLE TRAINER (
    trainer_id INTEGER PRIMARY KEY
        CHECK(trainer_id > 0),
    first_name VARCHAR(50) NOT NULL
        CHECK(length(trim(first_name)) BETWEEN 1 AND 50),
    last_name VARCHAR(50) NOT NULL
        CHECK(length(trim(last_name)) BETWEEN 1 AND 50),
    email VARCHAR(254) NOT NULL COLLATE NOCASE UNIQUE
        CHECK(length(email) BETWEEN 3 AND 254),
    specialty VARCHAR(100)
        CHECK(specialty IS NULL OR length(specialty) BETWEEN 1 AND 100),
    active_flag CHAR(1) NOT NULL
        CHECK(active_flag IN ('Y', 'N'))
);

CREATE TABLE FITNESS_CLASS (
    class_id INTEGER PRIMARY KEY
        CHECK(class_id > 0),
    trainer_id INTEGER NOT NULL REFERENCES TRAINER(trainer_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    class_title VARCHAR(100) NOT NULL
        CHECK(length(trim(class_title)) BETWEEN 1 AND 100),
    start_at TIMESTAMP NOT NULL
        CHECK(length(start_at) = 19
            AND datetime(start_at, '+0 days') IS NOT NULL
            AND datetime(start_at, '+0 days') = start_at),
    end_at TIMESTAMP NOT NULL
        CHECK(length(end_at) = 19
            AND datetime(end_at, '+0 days') IS NOT NULL
            AND datetime(end_at, '+0 days') = end_at),
    capacity INTEGER NOT NULL
        CHECK(typeof(capacity) = 'integer' AND capacity > 0),
    class_status VARCHAR(9) NOT NULL
        CHECK(class_status IN ('Scheduled', 'Completed', 'Cancelled')),
    CHECK(end_at > start_at AND date(start_at) = date(end_at))
);

CREATE TABLE CLASS_BOOKING (
    booking_id INTEGER PRIMARY KEY
        CHECK(booking_id > 0),
    member_id INTEGER NOT NULL REFERENCES MEMBER(member_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    class_id INTEGER NOT NULL REFERENCES FITNESS_CLASS(class_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    booked_at TIMESTAMP NOT NULL
        CHECK(length(booked_at) = 19
            AND datetime(booked_at, '+0 days') IS NOT NULL
            AND datetime(booked_at, '+0 days') = booked_at),
    booking_status VARCHAR(9) NOT NULL
        CHECK(booking_status IN ('Booked', 'Attended', 'No-show', 'Cancelled')),
    UNIQUE(member_id, class_id)
);

CREATE INDEX ix_membership_member_dates ON MEMBERSHIP(member_id, start_date, end_date);

CREATE INDEX ix_membership_plan ON MEMBERSHIP(plan_id);

CREATE INDEX ix_payment_membership ON PAYMENT(membership_id, payment_date);

CREATE INDEX ix_class_trainer_time ON FITNESS_CLASS(trainer_id, start_at, end_at);

CREATE INDEX ix_booking_class_status ON CLASS_BOOKING(class_id, booking_status);

CREATE TRIGGER membership_insert BEFORE INSERT ON MEMBERSHIP BEGIN
    SELECT CASE
        WHEN NOT EXISTS(SELECT 1
            FROM MEMBERSHIP_PLAN
            WHERE plan_id = NEW.plan_id
            AND available_for_sale = 'Y')
        THEN RAISE(ABORT, 'Plan must be available for sale')
    END;
    SELECT CASE
        WHEN NEW.end_date IS NOT (SELECT date(NEW.start_date, '+' || (duration_days - 1) || ' days')
            FROM MEMBERSHIP_PLAN
            WHERE plan_id = NEW.plan_id)
        THEN RAISE(ABORT, 'Membership duration must match plan at purchase')
    END;
    SELECT CASE
        WHEN EXISTS(SELECT 1
            FROM MEMBERSHIP
            WHERE member_id = NEW.member_id
            AND NEW.start_date <= end_date
            AND NEW.end_date >= start_date)
        THEN RAISE(ABORT, 'Membership periods overlap')
    END;
END;

CREATE TRIGGER membership_fixed BEFORE UPDATE ON MEMBERSHIP BEGIN
    SELECT RAISE(ABORT, 'Membership purchase terms are fixed; create a renewal instead');
END;

CREATE TRIGGER payment_insert BEFORE INSERT ON PAYMENT BEGIN
    SELECT CASE
        WHEN round(NEW.amount + coalesce((SELECT sum(amount)
            FROM PAYMENT
            WHERE membership_id = NEW.membership_id), 0), 2) > (SELECT agreed_price
            FROM MEMBERSHIP
            WHERE membership_id = NEW.membership_id)
        THEN RAISE(ABORT, 'Payment would exceed agreed price')
    END;
END;

CREATE TRIGGER payment_fixed BEFORE UPDATE ON PAYMENT BEGIN
    SELECT RAISE(ABORT, 'Completed payments are immutable');
END;

CREATE TRIGGER payment_keep BEFORE DELETE ON PAYMENT BEGIN
    SELECT RAISE(ABORT, 'Retain completed payment history');
END;

CREATE TRIGGER trainer_deactivate BEFORE UPDATE OF active_flag ON TRAINER
WHEN NEW.active_flag = 'N' AND EXISTS(
    SELECT 1 FROM FITNESS_CLASS
    WHERE trainer_id = OLD.trainer_id AND class_status = 'Scheduled'
)
BEGIN
    SELECT RAISE(ABORT, 'Reassign or cancel scheduled classes before deactivating trainer');
END;

CREATE TRIGGER class_insert BEFORE INSERT ON FITNESS_CLASS BEGIN
    SELECT CASE
        WHEN NEW.class_status <> 'Scheduled'
        THEN RAISE(ABORT, 'New class must be Scheduled')
    END;
    SELECT CASE
        WHEN NOT EXISTS(SELECT 1
            FROM TRAINER
            WHERE trainer_id = NEW.trainer_id
            AND active_flag = 'Y')
        THEN RAISE(ABORT, 'Trainer must be active')
    END;
    SELECT CASE
        WHEN EXISTS(SELECT 1
            FROM FITNESS_CLASS
            WHERE trainer_id = NEW.trainer_id
            AND class_status <> 'Cancelled'
            AND NEW.start_at < end_at
            AND NEW.end_at > start_at)
        THEN RAISE(ABORT, 'Trainer schedule conflict')
    END;
END;

CREATE TRIGGER class_update BEFORE UPDATE ON FITNESS_CLASS BEGIN
    SELECT CASE
        WHEN NEW.class_id <> OLD.class_id
        THEN RAISE(ABORT, 'Class identifier is fixed')
    END;
    SELECT CASE
        WHEN OLD.class_status <> 'Scheduled'
        THEN RAISE(ABORT, 'Completed and cancelled classes are historical')
    END;
    SELECT CASE
        WHEN NEW.class_status = 'Completed'
            AND NEW.end_at > datetime('now', 'localtime')
        THEN RAISE(ABORT, 'Class cannot complete before its end time')
    END;
    SELECT CASE
        WHEN NEW.class_status = 'Scheduled'
            AND NOT EXISTS(SELECT 1
            FROM TRAINER
            WHERE trainer_id = NEW.trainer_id
            AND active_flag = 'Y')
        THEN RAISE(ABORT, 'Trainer must be active')
    END;
    SELECT CASE
        WHEN NEW.class_status <> 'Cancelled'
            AND EXISTS(SELECT 1
            FROM FITNESS_CLASS
            WHERE class_id <> OLD.class_id
            AND trainer_id = NEW.trainer_id
            AND class_status <> 'Cancelled'
            AND NEW.start_at < end_at
            AND NEW.end_at > start_at)
        THEN RAISE(ABORT, 'Trainer schedule conflict')
    END;
    SELECT CASE
        WHEN (NEW.start_at <> OLD.start_at
            OR NEW.end_at <> OLD.end_at
            OR NEW.trainer_id <> OLD.trainer_id)
            AND EXISTS(SELECT 1
            FROM CLASS_BOOKING
            WHERE class_id = OLD.class_id
            AND booking_status <> 'Cancelled')
        THEN RAISE(ABORT, 'Cancel reservations before changing class time or trainer')
    END;
    SELECT CASE
        WHEN NEW.class_status <> 'Cancelled'
            AND NEW.capacity < (SELECT count(*)
            FROM CLASS_BOOKING
            WHERE class_id = OLD.class_id
            AND booking_status <> 'Cancelled')
        THEN RAISE(ABORT, 'Capacity cannot be lower than reservations')
    END;
END;

CREATE TRIGGER class_cancel AFTER UPDATE OF class_status ON FITNESS_CLASS
WHEN NEW.class_status = 'Cancelled' BEGIN
    UPDATE CLASS_BOOKING
    SET booking_status = 'Cancelled'
    WHERE class_id = NEW.class_id AND booking_status <> 'Cancelled';
END;

CREATE TRIGGER class_complete AFTER UPDATE OF class_status ON FITNESS_CLASS
WHEN NEW.class_status = 'Completed' BEGIN
    UPDATE CLASS_BOOKING
    SET booking_status = 'No-show'
    WHERE class_id = NEW.class_id AND booking_status = 'Booked';
END;

CREATE TRIGGER booking_keep BEFORE DELETE ON CLASS_BOOKING BEGIN
    SELECT RAISE(ABORT, 'Cancel reservations instead of deleting history');
END;

CREATE TRIGGER booking_insert BEFORE INSERT ON CLASS_BOOKING BEGIN
    SELECT CASE
        WHEN NEW.booking_status <> 'Booked'
        THEN RAISE(ABORT, 'New reservation must start as Booked')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Booked'
            AND NOT EXISTS(SELECT 1
            FROM FITNESS_CLASS
            WHERE class_id = NEW.class_id
            AND class_status = 'Scheduled'
            AND NEW.booked_at < start_at)
        THEN RAISE(ABORT, 'Booking requires Scheduled class and an earlier booking time')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Booked'
            AND NOT EXISTS(SELECT 1
            FROM MEMBERSHIP m
            JOIN FITNESS_CLASS f ON f.class_id = NEW.class_id
            WHERE m.member_id = NEW.member_id
            AND m.start_date <= date(f.start_at)
            AND m.end_date >= date(f.start_at)
            AND round(coalesce((SELECT sum(p.amount)
            FROM PAYMENT p
            WHERE p.membership_id = m.membership_id
            AND p.payment_date <= date(NEW.booked_at)), 0), 2) = m.agreed_price)
        THEN RAISE(ABORT, 'Booking requires fully paid membership covering class date')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Booked'
            AND (SELECT count(*)
            FROM CLASS_BOOKING
            WHERE class_id = NEW.class_id
            AND booking_status <> 'Cancelled') >= (SELECT capacity
            FROM FITNESS_CLASS
            WHERE class_id = NEW.class_id)
        THEN RAISE(ABORT, 'Class is full')
    END;
END;

CREATE TRIGGER booking_update BEFORE UPDATE ON CLASS_BOOKING BEGIN
    SELECT CASE
        WHEN NEW.booking_id <> OLD.booking_id
            OR NEW.member_id <> OLD.member_id
            OR NEW.class_id <> OLD.class_id
        THEN RAISE(ABORT, 'Booking identifiers are fixed')
    END;
    SELECT CASE
        WHEN NEW.booked_at <> OLD.booked_at
            AND NOT(OLD.booking_status = 'Cancelled'
            AND NEW.booking_status = 'Booked')
        THEN RAISE(ABORT, 'Booking time changes only on rebooking')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Booked'
            AND OLD.booking_status NOT IN ('Booked', 'Cancelled')
        THEN RAISE(ABORT, 'Attendance history cannot be rebooked')
    END;
    SELECT CASE
        WHEN NEW.booking_status IN ('Attended', 'No-show')
            AND NOT(OLD.booking_status = 'Booked'
            AND EXISTS(SELECT 1
            FROM FITNESS_CLASS
            WHERE class_id = NEW.class_id
            AND class_status <> 'Cancelled'
            AND start_at <= datetime('now', 'localtime')))
            AND NEW.booking_status <> OLD.booking_status
        THEN RAISE(ABORT, 'Attendance requires a started class and a Booked reservation')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Cancelled'
            AND OLD.booking_status IN ('Attended', 'No-show')
            AND NOT EXISTS(SELECT 1
            FROM FITNESS_CLASS
            WHERE class_id = NEW.class_id
            AND class_status = 'Cancelled')
        THEN RAISE(ABORT, 'Attendance history can only cancel with the entire class')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Booked'
            AND NOT EXISTS(SELECT 1
            FROM FITNESS_CLASS
            WHERE class_id = NEW.class_id
            AND class_status = 'Scheduled'
            AND NEW.booked_at < start_at)
        THEN RAISE(ABORT, 'Booking requires Scheduled class and an earlier booking time')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Booked'
            AND NOT EXISTS(SELECT 1
            FROM MEMBERSHIP m
            JOIN FITNESS_CLASS f ON f.class_id = NEW.class_id
            WHERE m.member_id = NEW.member_id
            AND m.start_date <= date(f.start_at)
            AND m.end_date >= date(f.start_at)
            AND round(coalesce((SELECT sum(p.amount)
            FROM PAYMENT p
            WHERE p.membership_id = m.membership_id
            AND p.payment_date <= date(NEW.booked_at)), 0), 2) = m.agreed_price)
        THEN RAISE(ABORT, 'Booking requires fully paid membership covering class date')
    END;
    SELECT CASE
        WHEN NEW.booking_status = 'Booked'
            AND (SELECT count(*)
            FROM CLASS_BOOKING
            WHERE class_id = NEW.class_id
            AND booking_status <> 'Cancelled'
            AND booking_id <> OLD.booking_id) >= (SELECT capacity
            FROM FITNESS_CLASS
            WHERE class_id = NEW.class_id)
        THEN RAISE(ABORT, 'Class is full')
    END;
END;
