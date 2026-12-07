CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE rooms (
    number     text    PRIMARY KEY,
    type       text    NOT NULL,
    in_service boolean NOT NULL DEFAULT true
);

CREATE TABLE reservations (
    id              text  PRIMARY KEY,
    guest_name      text  NOT NULL,
    guest_email     text  NOT NULL,
    room            text  NOT NULL,
    check_in        date  NOT NULL,
    check_out       date  NOT NULL,
    status          text  NOT NULL CHECK (status IN ('Pending', 'Confirmed', 'Cancelled')),
    special_request text  CHECK (char_length(special_request) BETWEEN 1 AND 200),
    version         jsonb NOT NULL DEFAULT '{}',
    CHECK (check_out > check_in),

    CONSTRAINT reservations_no_overlap EXCLUDE USING gist (
        room WITH =,
        daterange(check_in, check_out, '[)') WITH &&
    ) WHERE (status IN ('Pending', 'Confirmed'))
);

CREATE TABLE idempotency_keys (
    key            text PRIMARY KEY,
    request_hash   text NOT NULL,
    reservation_id text,
    created_at     timestamptz NOT NULL DEFAULT now()
);

CREATE SEQUENCE reservation_ids START 101;

INSERT INTO rooms (number, type) VALUES ('R7', 'Standard'), ('R8', 'Deluxe');

SELECT pg_create_physical_replication_slot('replica');

CREATE TABLE outbox (
    id             bigint      GENERATED ALWAYS AS IDENTITY (START WITH 9001) PRIMARY KEY,
    event          text        NOT NULL,
    reservation_id text        NOT NULL,
    payload        jsonb       NOT NULL,
    sent           boolean     NOT NULL DEFAULT false,
    created_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (reservation_id, event)
);

CREATE TABLE emails (
    note_id        bigint      PRIMARY KEY,
    reservation_id text        NOT NULL,
    sent_at        timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE saga_runs (
    reservation_id text          PRIMARY KEY,
    state          text          NOT NULL CHECK (state IN ('room_reserved', 'charged', 'done',
                                                           'compensating', 'compensated', 'stuck')),
    guest_email    text          NOT NULL,
    amount         numeric(10,2) NOT NULL,
    charge_request text          NOT NULL,
    refund_request text,
    outcome        text          CHECK (outcome IN ('Booked', 'DepositDeclined', 'RoomWithdrawn', 'DepositUnconfirmed')),
    note           text,
    updated_at     timestamptz   NOT NULL DEFAULT now()
);

CREATE TABLE clashes (
    id             bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reservation_id text        NOT NULL,
    kept_request   text,
    kept_version   jsonb       NOT NULL,
    other_request  text,
    other_version  jsonb       NOT NULL,
    noticed_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE NULLS NOT DISTINCT (reservation_id, other_version, other_request)
);
