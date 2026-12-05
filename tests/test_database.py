import sqlite3
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class DatabaseTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.executescript((ROOT / 'schema.sql').read_text())
        self.db.executescript((ROOT / 'seed.sql').read_text())

    def reject(self, statement, message, parameters=()):
        with self.assertRaisesRegex(sqlite3.IntegrityError, message):
            self.db.execute(statement, parameters)

    def scalar(self, statement):
        return self.db.execute(statement).fetchone()[0]

    def test_seed_integrity(self):
        expected = {
            'MEMBER': 10, 'MEMBERSHIP_PLAN': 3, 'MEMBERSHIP': 11,
            'PAYMENT': 12, 'TRAINER': 4, 'FITNESS_CLASS': 8,
            'CLASS_BOOKING': 17,
        }
        for table, count in expected.items():
            with self.subTest(table=table):
                self.assertEqual(self.scalar(f'SELECT COUNT(*) FROM {table}'), count)
        self.assertEqual(self.db.execute('PRAGMA foreign_key_check').fetchall(), [])
        self.assertEqual(self.scalar('PRAGMA integrity_check'), 'ok')

    def test_case_insensitive_unique_email(self):
        self.reject(
            "INSERT INTO MEMBER VALUES (11, 'John', 'Doe', 'MEMBER1@example.com', NULL, '2026-12-01')",
            'UNIQUE constraint failed',
        )

    def test_invalid_calendar_date(self):
        self.reject(
            "INSERT INTO MEMBER VALUES (11, 'Jane', 'Doe', 'member11@example.com', NULL, '2026-02-30')",
            'CHECK constraint failed',
        )

    def test_foreign_key_enforcement(self):
        self.reject(
            "INSERT INTO PAYMENT VALUES (13, 999, '2026-12-03', 10, 'Card')",
            'FOREIGN KEY constraint failed',
        )
        self.reject('DELETE FROM MEMBER WHERE member_id = 1', 'FOREIGN KEY constraint failed')

    def test_membership_duration(self):
        self.reject(
            "INSERT INTO MEMBERSHIP VALUES (12, 10, 1, '2027-01-01', '2027-01-29', 50)",
            'duration must match',
        )

    def test_membership_overlap_includes_endpoints(self):
        self.reject(
            "INSERT INTO MEMBERSHIP VALUES (12, 10, 1, '2026-12-30', '2027-01-28', 50)",
            'periods overlap',
        )

    def test_non_overlapping_renewal(self):
        self.db.execute(
            "INSERT INTO MEMBERSHIP VALUES (12, 10, 1, '2026-12-31', '2027-01-29', 50)"
        )
        self.assertEqual(self.scalar('SELECT COUNT(*) FROM MEMBERSHIP WHERE member_id = 10'), 2)

    def test_unavailable_plan(self):
        self.db.execute("UPDATE MEMBERSHIP_PLAN SET available_for_sale = 'N' WHERE plan_id = 1")
        self.reject(
            "INSERT INTO MEMBERSHIP VALUES (12, 10, 1, '2026-12-31', '2027-01-29', 50)",
            'available for sale',
        )

    def test_purchase_terms_are_fixed(self):
        self.reject('UPDATE MEMBERSHIP SET agreed_price = 40 WHERE membership_id = 1', 'terms are fixed')

    def test_partial_payment_can_be_settled(self):
        self.db.execute("INSERT INTO PAYMENT VALUES (13, 7, '2026-12-03', 35, 'Card')")
        self.assertEqual(self.scalar('SELECT SUM(amount) FROM PAYMENT WHERE membership_id = 7'), 135)
        self.reject("INSERT INTO PAYMENT VALUES (14, 7, '2026-12-03', 0.01, 'Card')", 'exceed agreed price')

    def test_invalid_payment_amounts(self):
        for amount in (0, -1, 0.001):
            with self.subTest(amount=amount):
                self.reject(
                    "INSERT INTO PAYMENT VALUES (13, 7, '2026-12-03', ?, 'Card')",
                    'CHECK constraint failed', (amount,),
                )

    def test_payment_history_is_retained(self):
        self.reject('UPDATE PAYMENT SET amount = 1 WHERE payment_id = 1', 'immutable')
        self.reject('DELETE FROM PAYMENT WHERE payment_id = 1', 'Retain completed payment history')

    def test_trainer_schedule_conflict(self):
        self.reject(
            "INSERT INTO FITNESS_CLASS VALUES (9, 1, 'Strength Basics', '2026-12-10 18:30:00', '2026-12-10 19:30:00', 3, 'Scheduled')",
            'schedule conflict',
        )

    def test_back_to_back_classes_are_allowed(self):
        self.db.execute(
            "INSERT INTO FITNESS_CLASS VALUES (9, 1, 'Strength Basics', '2026-12-10 19:00:00', '2026-12-10 20:00:00', 3, 'Scheduled')"
        )
        self.assertEqual(self.scalar('SELECT COUNT(*) FROM FITNESS_CLASS WHERE class_id = 9'), 1)

    def test_inactive_trainer_cannot_receive_classes(self):
        self.reject(
            "INSERT INTO FITNESS_CLASS VALUES (9, 4, 'Strength Basics', '2026-12-10 18:00:00', '2026-12-10 19:00:00', 3, 'Scheduled')",
            'Trainer must be active',
        )

    def test_trainer_with_scheduled_classes_cannot_deactivate(self):
        self.reject("UPDATE TRAINER SET active_flag = 'N' WHERE trainer_id = 1", 'Reassign or cancel')

    def test_booking_requires_paid_coverage_at_booking_time(self):
        for member, booked_at in ((6, '2026-12-01 09:00:00'), (3, '2026-12-01 09:00:00'), (9, '2026-11-24 09:00:00')):
            with self.subTest(member=member):
                self.reject(
                    "INSERT INTO CLASS_BOOKING VALUES (18, ?, 6, ?, 'Booked')",
                    'fully paid membership', (member, booked_at),
                )

    def test_booking_requires_earlier_time(self):
        self.reject(
            "INSERT INTO CLASS_BOOKING VALUES (18, 2, 6, '2026-12-12 10:00:00', 'Booked')",
            'earlier booking time',
        )

    def test_full_class_and_capacity_reduction(self):
        self.reject(
            "INSERT INTO CLASS_BOOKING VALUES (18, 9, 4, '2026-12-01 09:00:00', 'Booked')",
            'Class is full',
        )
        self.reject('UPDATE FITNESS_CLASS SET capacity = 2 WHERE class_id = 4', 'lower than reservations')

    def test_cancelled_booking_frees_a_seat_and_can_rebook(self):
        self.db.execute("UPDATE CLASS_BOOKING SET booking_status = 'Cancelled' WHERE booking_id = 9")
        self.db.execute("INSERT INTO CLASS_BOOKING VALUES (18, 9, 4, '2026-12-01 12:00:00', 'Booked')")
        self.reject(
            "UPDATE CLASS_BOOKING SET booking_status = 'Booked' WHERE booking_id = 9", 'Class is full'
        )
        self.db.execute("UPDATE CLASS_BOOKING SET booking_status = 'Cancelled' WHERE booking_id = 18")
        self.db.execute("UPDATE CLASS_BOOKING SET booking_status = 'Booked', booked_at = '2026-12-02 12:00:00' WHERE booking_id = 9")
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM CLASS_BOOKING WHERE class_id = 4 AND booking_status <> 'Cancelled'"), 3)

    def test_duplicate_booking_and_deletion(self):
        self.reject("INSERT INTO CLASS_BOOKING VALUES (18, 7, 5, '2026-12-01 09:00:00', 'Booked')", 'UNIQUE constraint failed')
        self.reject('DELETE FROM CLASS_BOOKING WHERE booking_id = 12', 'Cancel reservations')

    def test_reserved_class_cannot_reschedule(self):
        self.reject(
            "UPDATE FITNESS_CLASS SET start_at = '2026-12-10 17:00:00' WHERE class_id = 4",
            'Cancel reservations before changing',
        )

    def test_class_cancellation_cascades(self):
        self.db.execute("UPDATE FITNESS_CLASS SET class_status = 'Cancelled' WHERE class_id = 4")
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM CLASS_BOOKING WHERE class_id = 4 AND booking_status = 'Cancelled'"), 3)
        self.reject("UPDATE CLASS_BOOKING SET booking_status = 'Booked' WHERE booking_id = 9", 'Scheduled class')

    def test_class_completion_marks_no_shows(self):
        self.db.execute("INSERT INTO FITNESS_CLASS VALUES (9, 1, 'Strength Basics', '2026-11-28 18:00:00', '2026-11-28 19:00:00', 3, 'Scheduled')")
        self.db.execute("INSERT INTO CLASS_BOOKING VALUES (18, 1, 9, '2026-11-20 12:00:00', 'Booked')")
        self.db.execute("UPDATE FITNESS_CLASS SET class_status = 'Completed' WHERE class_id = 9")
        self.assertEqual(self.scalar('SELECT booking_status FROM CLASS_BOOKING WHERE booking_id = 18'), 'No-show')

    def test_future_attendance_and_completion_are_rejected(self):
        # Freeze the clock only for these time-dependent transitions.
        clock = sqlite3.connect(':memory:')
        self.addCleanup(clock.close)

        def datetime_at_reference(*args):
            if args and args[0] == 'now':
                return '2026-12-03 12:00:00'
            return clock.execute('SELECT datetime(' + ','.join('?' for _ in args) + ')', args).fetchone()[0]

        self.db.create_function('datetime', -1, datetime_at_reference)
        self.reject("UPDATE FITNESS_CLASS SET class_status = 'Completed' WHERE class_id = 4", 'before its end time')
        self.reject("UPDATE CLASS_BOOKING SET booking_status = 'Attended' WHERE booking_id = 9", 'started class')

    def test_historical_class_and_attendance_are_fixed(self):
        self.reject('UPDATE FITNESS_CLASS SET capacity = 6 WHERE class_id = 1', 'historical')
        self.reject("UPDATE CLASS_BOOKING SET booking_status = 'Booked' WHERE booking_id = 1", 'cannot be rebooked')
        self.reject("UPDATE CLASS_BOOKING SET booking_status = 'Cancelled' WHERE booking_id = 1", 'entire class')

    def test_reports_and_update_demos_restore_all_data(self):
        before = list(self.db.iterdump())
        self.db.executescript((ROOT / 'queries.sql').read_text())
        self.assertEqual(list(self.db.iterdump()), before)


if __name__ == '__main__':
    unittest.main()
