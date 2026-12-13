-- V18: how many meal photos a user sent for recognition today (POST /ai/food, at most 5 a day).
--
-- One row per user, not per day: the first photo of a new day starts the same row again, so the table does not grow
-- and nothing has to be cleaned up. The limit itself (5) and the day (Europe/Istanbul) are the backend's
-- (FoodRecognitionService). Only a number is stored: no photo, file name or recognised food.
--
-- Default privileges (Database/sql/10_grants.sql) give diamate_app SELECT/INSERT/UPDATE/DELETE on this new table.

CREATE TABLE food_photo_usage (
    user_id     bigint  PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
    usage_date  date    NOT NULL,
    photo_count integer NOT NULL,
    CONSTRAINT ck_food_photo_usage_count CHECK (photo_count >= 0)
);

COMMENT ON TABLE food_photo_usage IS 'Meal photos sent for recognition on the user''s last photo day, for the daily limit. No photo is stored.';
COMMENT ON COLUMN food_photo_usage.user_id IS 'Who sent the photos (the patient, or the caregiver who photographs a family member''s meal)';
COMMENT ON COLUMN food_photo_usage.usage_date IS 'The day photo_count belongs to (Europe/Istanbul)';
COMMENT ON COLUMN food_photo_usage.photo_count IS 'Photos counted on usage_date; photos the service could not answer are given back';
