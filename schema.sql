-- EventHive · schema.sql
-- Database: PostgreSQL
-- Creates the three EventHive tables with keys, constraints, defaults
-- and the trigger that refreshes updated_at on every change.
--
-- Run order:  schema.sql  ->  seed.sql  ->  business_rules.sql  ->  queries.sql

DROP TABLE IF EXISTS bookings;
DROP TABLE IF EXISTS events;
DROP TABLE IF EXISTS users;

-- ---------------------------------------------------------------
-- Users
-- ---------------------------------------------------------------
CREATE TABLE users (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       VARCHAR(100) NOT NULL,
    email      VARCHAR(255) NOT NULL UNIQUE,
    password   TEXT         NOT NULL,                        -- hashed, never plain text
    role       VARCHAR(20)  NOT NULL DEFAULT 'attendee'
               CHECK (role IN ('attendee', 'organizer')),
    created_at TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------
CREATE TABLE events (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title           VARCHAR(255)   NOT NULL,                 -- not unique: events can share a title
    description     TEXT           NOT NULL,
    category        VARCHAR(100)   NOT NULL,
    date            TIMESTAMPTZ    NOT NULL,
    location        VARCHAR(255)   NOT NULL,
    total_seats     INTEGER        NOT NULL CHECK (total_seats > 0),
    available_seats INTEGER        NOT NULL,
    price           NUMERIC(12, 2) NOT NULL CHECK (price >= 0),
    organizer_id    BIGINT         NOT NULL
                    REFERENCES users (id) ON DELETE RESTRICT,
    created_at      TIMESTAMPTZ    NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ    NOT NULL DEFAULT now(),
    CONSTRAINT events_available_seats_range
        CHECK (available_seats BETWEEN 0 AND total_seats)
);

-- ---------------------------------------------------------------
-- Bookings (junction table: users M:N events)
-- ---------------------------------------------------------------
CREATE TABLE bookings (
    id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id       BIGINT         NOT NULL
                   REFERENCES events (id) ON DELETE RESTRICT,
    attendee_id    BIGINT         NOT NULL
                   REFERENCES users (id) ON DELETE RESTRICT,
    tickets_booked INTEGER        NOT NULL CHECK (tickets_booked >= 1),
    total_price    NUMERIC(12, 2) NOT NULL CHECK (total_price >= 0),
    status         VARCHAR(20)    NOT NULL DEFAULT 'confirmed'
                   CHECK (status IN ('confirmed', 'cancelled')),
    created_at     TIMESTAMPTZ    NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ    NOT NULL DEFAULT now()
);

CREATE INDEX idx_events_organizer_id  ON events   (organizer_id);
CREATE INDEX idx_bookings_event_id    ON bookings (event_id);
CREATE INDEX idx_bookings_attendee_id ON bookings (attendee_id);

-- ---------------------------------------------------------------
-- An event starts with all seats available
-- (available_seats is filled from total_seats when left out).
-- ---------------------------------------------------------------
CREATE OR REPLACE FUNCTION events_default_available_seats()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.available_seats IS NULL THEN
        NEW.available_seats := NEW.total_seats;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_events_default_available_seats
BEFORE INSERT ON events
FOR EACH ROW EXECUTE FUNCTION events_default_available_seats();

-- ---------------------------------------------------------------
-- Refresh updated_at whenever a row changes
-- ---------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_users_updated_at
BEFORE UPDATE ON users
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_events_updated_at
BEFORE UPDATE ON events
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_bookings_updated_at
BEFORE UPDATE ON bookings
FOR EACH ROW EXECUTE FUNCTION set_updated_at();
