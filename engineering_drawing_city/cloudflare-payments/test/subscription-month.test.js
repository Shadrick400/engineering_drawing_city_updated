import test from "node:test";
import assert from "node:assert/strict";
import { addOneCalendarMonth } from "../src/index.js";

test("subscription expiry keeps the same day in the following month", () => {
  const start = new Date("2026-12-15T09:30:00.000Z");
  assert.equal(addOneCalendarMonth(start).toISOString(), "2027-01-15T09:30:00.000Z");
});

test("subscription expiry clamps month-end dates safely", () => {
  assert.equal(
    addOneCalendarMonth(new Date("2027-01-31T12:00:00.000Z")).toISOString(),
    "2027-02-28T12:00:00.000Z",
  );
  assert.equal(
    addOneCalendarMonth(new Date("2028-01-31T12:00:00.000Z")).toISOString(),
    "2028-02-29T12:00:00.000Z",
  );
});
