import { describe, it, expect } from "vitest";
import { PICKEMS_OPEN_TITLE, pickemsOpenPushBody } from "./pickemsOpenNotify";

describe("pickemsOpenNotify", () => {
  it("matches selection opener push copy", () => {
    expect(PICKEMS_OPEN_TITLE).toBe("Pickems are open");
    expect(pickemsOpenPushBody("Conference Championships")).toBe(
      "Conference Championships: make your Pickems. They lock at kickoff."
    );
    expect(pickemsOpenPushBody("Week 5")).toBe(
      "Week 5: make your Pickems. They lock at kickoff."
    );
  });
});