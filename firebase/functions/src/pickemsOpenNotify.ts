import { sendToUsers } from "./notifications";

export const PICKEMS_OPEN_TITLE = "Pickems are open";

/** Same copy as `selectionDeadlineJobs` when a week opens for picking. */
export function pickemsOpenPushBody(weekLabel: string): string {
  return `${weekLabel}: make your Pickems. They lock at kickoff.`;
}

export async function notifyPickemsOpen(
  memberIds: readonly string[],
  weekLabel: string,
  payload: { groupId: string; weekId: string }
): Promise<void> {
  const ids = memberIds.filter((id): id is string => typeof id === "string" && id.length > 0);
  if (ids.length === 0) return;
  await sendToUsers(
    ids,
    PICKEMS_OPEN_TITLE,
    pickemsOpenPushBody(weekLabel),
    "pickems_open",
    payload
  );
}