# EventHive — Event Booking Database

**B8A3 · PostgreSQL**

## Project Overview
EventHive is a PostgreSQL database for an event booking platform. Organizers publish events, and users book tickets for them. The database answers practical questions for an organizer: the full booking history, which events have never been booked, which upcoming tech events still have seats, and how much each popular event has earned.

There are three tables: `users`, `events` and `bookings`. They show relational design (primary keys, foreign keys, CHECK constraints, defaults and triggers) and the four core query types: joins, existence checks, filtering and grouping.

---

## Design Considerations
- One booking can cover several tickets (`tickets_booked >= 1`). A user can book the same event more than once.
- A booking keeps its `total_price` as it was at booking time (tickets × the price at that moment). A later price change does not alter old bookings. For example, event 104 went from BDT 300 to BDT 350, and bookings 4 and 7 kept their old totals.
- Cancelling a booking does not delete it. Its status changes to `cancelled`, its seats are released, and the row stays in the history. Cancelled bookings are left out of ticket sales and revenue.
- `available_seats` always stays between `0` and `total_seats`, and a new event starts with every seat available.
- Roles and statuses use CHECK constraints instead of ENUM types, so the allowed values are easy to change.
- Prices use `NUMERIC(12, 2)`, which stores money exactly with two decimal places.
- Passwords are stored only as hashes.
- Every table has `created_at` and `updated_at`, which fill in automatically. A trigger refreshes `updated_at` on every update.
- Foreign keys use `ON DELETE RESTRICT`. A user or event that still has bookings or events attached cannot be deleted, so no history is lost.
- Event titles are not unique, because two events can share a title (101 and 104 are both "SQL Bootcamp").

---

## Database Tables

### Users Table
Stores everyone who uses EventHive.

- `id` — BIGINT identity, Primary Key
- `name` — VARCHAR(100), required
- `email` — VARCHAR(255), required, Unique
- `password` — TEXT, required (hashed)
- `role` — VARCHAR(20), `attendee` or `organizer`, default `attendee`
- `created_at`, `updated_at` — TIMESTAMPTZ, default `now()`

Both roles can book tickets. An organizer cannot book their own event.

### Events Table
Stores the events that organizers run.

- `id` — BIGINT identity, Primary Key
- `title` — VARCHAR(255), required, not unique
- `description` — TEXT, required
- `category` — VARCHAR(100), required
- `date` — TIMESTAMPTZ, required (date and time, with time zone)
- `location` — VARCHAR(255), required
- `total_seats` — INTEGER, required, `> 0`
- `available_seats` — INTEGER, required, `BETWEEN 0 AND total_seats`
- `price` — NUMERIC(12, 2), required, `>= 0`
- `organizer_id` — BIGINT, required, Foreign Key → `users(id)`
- `created_at`, `updated_at` — TIMESTAMPTZ, default `now()`

### Bookings Table
Stores every booking. It is the junction table between users and events.

- `id` — BIGINT identity, Primary Key
- `event_id` — BIGINT, required, Foreign Key → `events(id)`
- `attendee_id` — BIGINT, required, Foreign Key → `users(id)`
- `tickets_booked` — INTEGER, required, `>= 1`
- `total_price` — NUMERIC(12, 2), required, tickets × price at booking time
- `status` — VARCHAR(20), `confirmed` or `cancelled`, default `confirmed`
- `created_at`, `updated_at` — TIMESTAMPTZ, default `now()`

---

## Table Relationships

| Relationship | Forward | Reverse | Meaning |
|---|:---:|:---:|---|
| User organizes Events | 1:N | N:1 | An organizer can run zero or more events. Each event has exactly one organizer (`events.organizer_id`). |
| User makes Bookings | 1:N | N:1 | A user can make zero or more bookings. Each booking belongs to one user (`bookings.attendee_id`). |
| Event receives Bookings | 1:N | N:1 | An event can have zero or more bookings. Each booking is for one event (`bookings.event_id`). |
| Users ↔ Events (attendance) | M:N | M:N | A user can attend many events, and an event can have many attendees. The `bookings` table sits in the middle and holds the extra data: tickets, price snapshot and status. |

The organizer relationship (`events.organizer_id`) is separate from attendance, which goes through `bookings`.

---

## ERD

ERD link: https://dbdiagram.io/d/erd-for-eventhive-6b27adb3a0e1079a3aa07e89

```mermaid
erDiagram
    USERS ||--o{ EVENTS : "organizes (1:N) / belongs to (N:1)"
    USERS ||--o{ BOOKINGS : "makes (1:N) / belongs to (N:1)"
    EVENTS ||--o{ BOOKINGS : "receives (1:N) / is for (N:1)"

    USERS {
        bigint id PK
        varchar name "NOT NULL"
        varchar email "UNIQUE NOT NULL"
        text password "NOT NULL hashed"
        varchar role "attendee or organizer, DEFAULT attendee"
        timestamptz created_at "DEFAULT now()"
        timestamptz updated_at "DEFAULT now()"
    }
    EVENTS {
        bigint id PK
        varchar title "NOT NULL"
        text description "NOT NULL"
        varchar category "NOT NULL"
        timestamptz date "NOT NULL"
        varchar location "NOT NULL"
        integer total_seats "CHECK > 0"
        integer available_seats "CHECK 0 to total_seats"
        numeric price "NUMERIC(12,2) CHECK >= 0"
        bigint organizer_id FK "NOT NULL users.id"
        timestamptz created_at "DEFAULT now()"
        timestamptz updated_at "DEFAULT now()"
    }
    BOOKINGS {
        bigint id PK
        bigint event_id FK "NOT NULL events.id"
        bigint attendee_id FK "NOT NULL users.id"
        integer tickets_booked "CHECK >= 1"
        numeric total_price "NUMERIC(12,2) snapshot"
        varchar status "confirmed or cancelled, DEFAULT confirmed"
        timestamptz created_at "DEFAULT now()"
        timestamptz updated_at "DEFAULT now()"
    }
```

---

## Files

| File | Purpose |
|---|---|
| `schema.sql` | Creates the tables, keys, constraints, defaults and the `updated_at` trigger |
| `seed.sql` | Loads the sample data (5 users, 7 events, 15 bookings) for testing |
| `business_rules.sql` | Booking triggers: seat check and decrease, price snapshot, cancellation restores seats, no self-booking by organizers, no deletes |
| `queries.sql` | The four assignment queries |
| `erd.dbml` | The ERD in dbdiagram.io format |

Run order:

```bash
createdb eventhive
psql -d eventhive -f schema.sql
psql -d eventhive -f seed.sql
psql -d eventhive -f business_rules.sql
psql -d eventhive -f queries.sql
```

`business_rules.sql` runs after the seed data because the sample rows describe bookings that already happened. Their seat counts and old prices are final. The triggers apply to every booking made or changed after that.

---

## queries.sql Explanation

All four queries are in `queries.sql`, in order, each labelled with a comment.

### Query 1: INNER JOIN — Booking history
**Requirement:** Show every booking with the attendee's name, the event, the ticket quantity, the original total and the status, ordered by booking ID.

**Explanation:** `bookings` is joined to `users` through `attendee_id` and to `events` through `event_id`, both with INNER JOIN. Every booking has a valid user and event because of the foreign keys, so no booking is lost. Cancelled bookings are included because there is no status filter. `total_price` comes from the booking row, so it shows the original price, not the current event price.

### Query 2: NOT EXISTS — Events with no booking history
**Requirement:** Find events that have never received a booking.

**Explanation:** For each event, the subquery looks for any booking that points to it. NOT EXISTS keeps the event only when the subquery finds nothing. The subquery does not filter by status, so an event whose only booking was cancelled (event 106) still counts as booked and is not listed. Result: 103 and 105.

### Query 3: WHERE / AND / ORDER BY — Available tech events
**Requirement:** List `tech` events with at least one free seat that start on or after `2027-02-01 09:00:00+06`.

**Explanation:** Three conditions are joined with AND: category is `tech`, `available_seats > 0`, and `date >= TIMESTAMPTZ '2027-02-01 09:00:00+06'`. The cutoff is a fixed time zone–aware literal, so the result is the same on any day and in any session time zone, and `>=` includes event 103, which starts exactly at the cutoff. Event 104 is filtered out because it has no seats, and event 106 because it starts before the cutoff. The results are sorted by start time, then by event ID.

### Query 4: WHERE / GROUP BY / HAVING / COUNT / SUM — Ticket sales and revenue
**Requirement:** For events with more than two confirmed bookings, show the confirmed booking count, the tickets sold and the revenue.

**Explanation:** WHERE removes cancelled bookings before grouping, because WHERE filters individual rows. GROUP BY event ID makes one group per event, which keeps events 101 and 104 separate even though both are called "SQL Bootcamp". COUNT gives the number of confirmed bookings, and SUM adds up tickets and the stored `total_price` snapshots. HAVING then removes groups with two or fewer confirmed bookings (event 102 has only two), because HAVING filters groups after the aggregates are calculated. The results are sorted by revenue (highest first), then by event ID, so 101 comes before 107 when both earn 3000.00.

---

## Key Features
- Three-table design with primary keys, foreign keys, UNIQUE, NOT NULL, DEFAULT and CHECK constraints
- Price snapshot stored at booking time
- Seat availability kept in range by a CHECK constraint and updated by triggers
- Cancellations keep the booking history and release seats
- Uses INNER JOIN, NOT EXISTS, WHERE, GROUP BY, HAVING, COUNT and SUM
- Tested in PostgreSQL against the sample dataset. All four results match the expected output.

---

## Viva Video
Viva video link: https://drive.google.com/drive/folders/13Z-b2-hxLrTJvnORPkQeUqIwzytdC56H?usp=sharing

---

## Conclusion
EventHive models an event booking platform with three related tables. `bookings` resolves the many-to-many relationship between users and events and carries the data each booking needs. The constraints and triggers keep seats, prices and statuses valid, so the four reports stay correct when the data changes.
