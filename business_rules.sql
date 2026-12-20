-- EventHive · business_rules.sql
-- Database: PostgreSQL
-- Booking rules enforced by the database itself.
-- Run AFTER seed.sql: the sample rows already describe past bookings
-- (their seat counts and old prices are final), so these triggers only
-- govern bookings made or changed from now on.
--
--   * A booking starts as 'confirmed'.
--   * total_price = tickets_booked x the event price at booking time
--     (a snapshot; later price changes leave it unchanged).
--   * A confirmed booking reduces available_seats; it is rejected if
--     there are too few seats.
--   * An organizer cannot book their own event.
--   * Status may only change from 'confirmed' to 'cancelled';
--     cancelling restores the seats. Bookings are never deleted.

-- ---------------------------------------------------------------
-- New booking
-- ---------------------------------------------------------------
CREATE OR REPLACE FUNCTION bookings_before_insert()
RETURNS TRIGGER AS $$
DECLARE
    ev events%ROWTYPE;
BEGIN
    -- Lock the event row so two bookings cannot oversell the same seats.
    SELECT * INTO ev FROM events WHERE id = NEW.event_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Event % does not exist', NEW.event_id;
    END IF;

    IF ev.organizer_id = NEW.attendee_id THEN
        RAISE EXCEPTION 'An organizer cannot book their own event (event %)', ev.id;
    END IF;

    IF NEW.status IS DISTINCT FROM 'confirmed' THEN
        RAISE EXCEPTION 'A new booking must start as confirmed';
    END IF;

    IF NEW.tickets_booked > ev.available_seats THEN
        RAISE EXCEPTION 'Not enough seats for event %: requested %, available %',
            ev.id, NEW.tickets_booked, ev.available_seats;
    END IF;

    -- Price snapshot at the time of booking.
    NEW.total_price := NEW.tickets_booked * ev.price;

    UPDATE events
    SET available_seats = available_seats - NEW.tickets_booked
    WHERE id = ev.id;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_bookings_before_insert ON bookings;
CREATE TRIGGER trg_bookings_before_insert
BEFORE INSERT ON bookings
FOR EACH ROW EXECUTE FUNCTION bookings_before_insert();

-- ---------------------------------------------------------------
-- Changing a booking (only cancellation is allowed)
-- ---------------------------------------------------------------
CREATE OR REPLACE FUNCTION bookings_before_update()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.event_id       IS DISTINCT FROM OLD.event_id
    OR NEW.attendee_id    IS DISTINCT FROM OLD.attendee_id
    OR NEW.tickets_booked IS DISTINCT FROM OLD.tickets_booked
    OR NEW.total_price    IS DISTINCT FROM OLD.total_price THEN
        RAISE EXCEPTION 'Only the status of a booking can change';
    END IF;

    IF OLD.status = 'cancelled' AND NEW.status = 'confirmed' THEN
        RAISE EXCEPTION 'A cancelled booking cannot be confirmed again';
    END IF;

    IF OLD.status = 'confirmed' AND NEW.status = 'cancelled' THEN
        UPDATE events
        SET available_seats = available_seats + OLD.tickets_booked
        WHERE id = OLD.event_id;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_bookings_before_update ON bookings;
CREATE TRIGGER trg_bookings_before_update
BEFORE UPDATE ON bookings
FOR EACH ROW EXECUTE FUNCTION bookings_before_update();

-- ---------------------------------------------------------------
-- Keep booking history: no deletes
-- ---------------------------------------------------------------
CREATE OR REPLACE FUNCTION bookings_block_delete()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'Bookings are kept as history; cancel instead of deleting';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_bookings_block_delete ON bookings;
CREATE TRIGGER trg_bookings_block_delete
BEFORE DELETE ON bookings
FOR EACH ROW EXECUTE FUNCTION bookings_block_delete();
