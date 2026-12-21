import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { LIVE_ACTIVITY_IOS_BUNDLE_ID, liveActivityApnsTopic } from "./liveActivityContent";

const PICKEMS_APP_BUNDLE = "FannypackInc.Pickems";

describe("Live Activity apns bundle id", () => {
  it("matches the Pickems app PRODUCT_BUNDLE_IDENTIFIER in Xcode", () => {
    const pbxPath = resolve(__dirname, "../../../Pickems.xcodeproj/project.pbxproj");
    const pbx = readFileSync(pbxPath, "utf8");
    expect(pbx).toContain(`PRODUCT_BUNDLE_IDENTIFIER = ${PICKEMS_APP_BUNDLE};`);
    expect(pbx).toContain("PRODUCT_BUNDLE_IDENTIFIER = FannypackInc.Pickems.widget;");
    expect(LIVE_ACTIVITY_IOS_BUNDLE_ID).toBe(PICKEMS_APP_BUNDLE);
    expect(liveActivityApnsTopic()).toBe(`${PICKEMS_APP_BUNDLE}.push-type.liveactivity`);
  });
});