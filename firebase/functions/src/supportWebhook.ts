import { createHmac } from "node:crypto";
import { getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import type { SupportPayload } from "./supportPayload";

export type SupportWebhookConfig = { url: string; secret: string };

function trimConfigString(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  return trimmed ? trimmed : null;
}

/** Pure: map `adminConfig/support` fields to webhook settings when valid. */
export function parseSupportWebhookConfig(
  data: Record<string, unknown> | undefined
): SupportWebhookConfig | null {
  const url = trimConfigString(data?.webhookUrl);
  const secret = trimConfigString(data?.webhookSecret);
  if (!url || !secret) return null;
  if (!url.startsWith("https://")) return null;
  return { url, secret };
}

export function buildSupportWebhookBody(
  payload: SupportPayload,
  docId: string,
  createdAt: string
): string {
  return JSON.stringify({
    name: payload.name,
    email: payload.email,
    subject: payload.subject,
    message: payload.message,
    docId,
    createdAt,
  });
}

export function signSupportWebhookBody(rawBody: string, secret: string): string {
  return createHmac("sha256", secret).update(rawBody, "utf8").digest("hex");
}

async function readSupportWebhookConfig(): Promise<SupportWebhookConfig | null> {
  const snap = await getFirestore().doc("adminConfig/support").get();
  return parseSupportWebhookConfig(snap.data());
}

export async function notifySupportWebhook(
  payload: SupportPayload,
  docId: string,
  createdAt: string
): Promise<void> {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 5000);
  try {
    const config = await readSupportWebhookConfig();
    if (!config) {
      logger.debug("support webhook skipped");
      return;
    }

    const rawBody = buildSupportWebhookBody(payload, docId, createdAt);
    const signature = signSupportWebhookBody(rawBody, config.secret);

    const response = await fetch(config.url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Hub-Signature-256": `sha256=${signature}`,
        Authorization: `Bearer ${config.secret}`,
      },
      body: rawBody,
      redirect: "error",
      signal: controller.signal,
    });
    if (!response.ok) {
      logger.warn("support webhook rejected", { status: response.status });
    }
  } catch (error) {
    logger.warn("support webhook failed", { error: String(error) });
  } finally {
    clearTimeout(timeout);
  }
}