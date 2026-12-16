import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { untilNext } from "../src/schedule.ts";

const times = ["09:00", "13:00", "18:00"];
const minutes = (ms: number) => ms / 60_000;

describe("untilNext", () => {
  it("waits for the next time later today", () => {
    const now = new Date("2026-11-06T10:30:00+09:00");
    assert.equal(minutes(untilNext(times, "Asia/Seoul", now)), 150);
  });

  it("wraps to tomorrow morning after the last time", () => {
    const now = new Date("2026-11-06T20:00:00+09:00");
    assert.equal(minutes(untilNext(times, "Asia/Seoul", now)), 13 * 60);
  });

  it("does not fire twice at the exact time", () => {
    const now = new Date("2026-11-06T13:00:00+09:00");
    assert.equal(minutes(untilNext(times, "Asia/Seoul", now)), 5 * 60);
  });
});
