-- V20: "Forgot password?": the 6-digit code sent to the account's email address.
--
-- One row per user, reused for every request, so a new code replaces the old one. Only a BCrypt hash of the code is
-- stored (a plain SHA-256 of 6 digits could be reversed by trying them all). A code works once, for a short time and
-- for a few wrong attempts; codes_in_window limits how many codes one account can be sent in a day, which also
-- limits the total number of guesses.
--
-- Default privileges (Database/sql/10_grants.sql) give diamate_app SELECT/INSERT/UPDATE/DELETE on this new table.

CREATE TABLE password_reset_codes (
    user_id           bigint       PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
    code_hash         varchar(100),
    sent_at           timestamptz  NOT NULL,
    expires_at        timestamptz  NOT NULL,
    failed_attempts   integer      NOT NULL DEFAULT 0 CHECK (failed_attempts >= 0),
    window_started_at timestamptz  NOT NULL,
    codes_in_window   integer      NOT NULL CHECK (codes_in_window > 0)
);

COMMENT ON TABLE password_reset_codes IS 'the latest password reset code sent to a user';
COMMENT ON COLUMN password_reset_codes.code_hash IS 'BCrypt hash of the code; NULL once it was used';
