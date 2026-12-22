import { describe, expect, it } from "vitest";
import { shouldSendDeadlinePush } from "./deadlinePushPrefs";

describe("bowl push pref gates", () => {
  it("honors pickems deadline opt-out for playoff pickable type", () => {
    expect(shouldSendDeadlinePush({ notifyPickemsDeadlines: false }, "pickems_open")).toBe(false);
    expect(shouldSendDeadlinePush({}, "pickems_open")).toBe(true);
  });

  it("honors pickems deadline opt-out for day-before reminder type", () => {
    expect(shouldSendDeadlinePush({ notifyPickemsDeadlines: false }, "deadline_reminder")).toBe(
      false
    );
    expect(shouldSendDeadlinePush({}, "deadline_reminder")).toBe(true);
  });
});