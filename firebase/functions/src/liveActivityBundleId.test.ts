import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { LIVE_ACTIVITY_IOS_BUNDLE_ID, liveActivityApnsTopic } from "./liveActivityContent";

const PICKEMS_TARGET_ID = "9849E60D2FEEC2BD00CC6B9A";

export function pickemsAppBundleIdsFromPbxproj(pbx: string): Record<"Debug" | "Release", string> {
  const target = pbx.match(
    new RegExp(
      `${PICKEMS_TARGET_ID} /\\* Pickems \\*/ = \\{[\\s\\S]*?buildConfigurationList = ([A-F0-9]+) /\\* Build configuration list for PBXNativeTarget "Pickems" \\*/`
    )
  );
  if (!target) throw new Error("Pickems PBXNativeTarget not found");
  const listId = target[1];
  const list = pbx.match(
    new RegExp(`${listId} /\\* Build configuration list for PBXNativeTarget "Pickems" \\*/ = \\{[\\s\\S]*?buildConfigurations = \\(([\\s\\S]*?)\\);`)
  );
  if (!list) throw new Error("Pickems XCConfigurationList not found");
  const configs = [...list[1].matchAll(/([A-F0-9]+) \/\* (Debug|Release) \*\//g)];
  const bundles: Partial<Record<"Debug" | "Release", string>> = {};
  for (const [, configId, name] of configs) {
    const block = pbx.match(
      new RegExp(`${configId} /\\* ${name} \\*/ = \\{[\\s\\S]*?PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);`)
    );
    if (!block) throw new Error(`PRODUCT_BUNDLE_IDENTIFIER missing for Pickems ${name}`);
    bundles[name as "Debug" | "Release"] = block[1].trim();
  }
  if (!bundles.Debug || !bundles.Release) {
    throw new Error("Pickems Debug/Release bundle ids not found");
  }
  return { Debug: bundles.Debug, Release: bundles.Release };
}

describe("Live Activity apns bundle id", () => {
  it("matches the Pickems app PRODUCT_BUNDLE_IDENTIFIER in Xcode", () => {
    const pbxPath = resolve(__dirname, "../../../Pickems.xcodeproj/project.pbxproj");
    const pbx = readFileSync(pbxPath, "utf8");
    const bundles = pickemsAppBundleIdsFromPbxproj(pbx);
    expect(bundles.Debug).toBe(LIVE_ACTIVITY_IOS_BUNDLE_ID);
    expect(bundles.Release).toBe(LIVE_ACTIVITY_IOS_BUNDLE_ID);
    expect(liveActivityApnsTopic()).toBe(`${LIVE_ACTIVITY_IOS_BUNDLE_ID}.push-type.liveactivity`);
  });
});