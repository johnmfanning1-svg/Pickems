import { createHmac } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { SupportPayload } from "./supportPayload";

const supportDocGet = vi.fn();

vi.mock("firebase-admin/firestore", () => ({
  getFirestore: () => ({
    doc: (path: string) => {
      expect(path).toBe("adminConfig/support");
      return { get: supportDocGet };
    },
  }),
  FieldValue: { serverTimestamp: () => ({}) },
}));

vi.mock("firebase-functions", () => ({
  logger: {
    debug: vi.fn(),
    warn: vi.fn(),
    info: vi.fn(),
    error: vi.fn(),
  },
}));

import {
  buildSupportWebhookBody,
  notifySupportWebhook,
  parseSupportWebhookConfig,
  signSupportWebhookBody,
} from "./supportWebhook";

const payload: SupportPayload = {
  name: "Sam",
  email: "sam@example.com",
  subject: "Help",
  message: "Hello",
  honey: "",
};

describe("parseSupportWebhookConfig", () => {
  it("accepts https url with secret", () => {
    expect(
      parseSupportWebhookConfig({
        webhookUrl: " https://hooks.example.com/support ",
        webhookSecret: " sekret ",
      })
    ).toEqual({ url: "https://hooks.example.com/support", secret: "sekret" });
  });

  it("skips when url or secret missing", () => {
    expect(parseSupportWebhookConfig({ webhookUrl: "https://x.test" })).toBeNull();
    expect(parseSupportWebhookConfig({ webhookSecret: "x" })).toBeNull();
    expect(parseSupportWebhookConfig({})).toBeNull();
  });

  it("skips non-https webhook URLs", () => {
    expect(
      parseSupportWebhookConfig({
        webhookUrl: "http://hooks.example.com",
        webhookSecret: "sekret",
      })
    ).toBeNull();
  });
});

describe("signSupportWebhookBody", () => {
  it("matches HMAC-SHA256 over the exact raw body bytes", () => {
    const secret = "It's a secret to everybody";
    const rawBody = buildSupportWebhookBody(
      payload,
      "abc123",
      "2026-01-01T12:00:00.000Z"
    );
    const expected = createHmac("sha256", secret).update(rawBody, "utf8").digest("hex");
    expect(signSupportWebhookBody(rawBody, secret)).toBe(expected);
    expect(expected).toHaveLength(64);
  });
});

describe("notifySupportWebhook", () => {
  const originalFetch = globalThis.fetch;

  beforeEach(() => {
    supportDocGet.mockReset();
  });

  afterEach(() => {
    globalThis.fetch = originalFetch;
    vi.restoreAllMocks();
  });

  it("does not call fetch when config is incomplete", async () => {
    const fetchMock = vi.fn();
    globalThis.fetch = fetchMock as typeof fetch;
    supportDocGet.mockResolvedValue({ data: () => ({ webhookUrl: "https://x.test" }) });

    await notifySupportWebhook(payload, "doc-1", "2026-01-01T00:00:00.000Z");
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("does not call fetch for non-https url", async () => {
    const fetchMock = vi.fn();
    globalThis.fetch = fetchMock as typeof fetch;
    supportDocGet.mockResolvedValue({
      data: () => ({ webhookUrl: "http://x.test", webhookSecret: "s" }),
    });

    await notifySupportWebhook(payload, "doc-1", "2026-01-01T00:00:00.000Z");
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("POSTs signed JSON including docId", async () => {
    const fetchMock = vi.fn().mockResolvedValue({ ok: true });
    globalThis.fetch = fetchMock as typeof fetch;
    supportDocGet.mockResolvedValue({
      data: () => ({
        webhookUrl: "https://hooks.example.com/inbound",
        webhookSecret: "whsec_test",
      }),
    });

    const docId = "firestore-doc-99";
    const createdAt = "2026-06-15T18:30:00.000Z";
    await notifySupportWebhook(payload, docId, createdAt);

    expect(fetchMock).toHaveBeenCalledTimes(1);
    const [url, init] = fetchMock.mock.calls[0] as [string, RequestInit];
    expect(url).toBe("https://hooks.example.com/inbound");
    const rawBody = init.body as string;
    expect(JSON.parse(rawBody)).toEqual({
      name: "Sam",
      email: "sam@example.com",
      subject: "Help",
      message: "Hello",
      docId,
      createdAt,
    });
    const headers = init.headers as Record<string, string>;
    expect(headers["Content-Type"]).toBe("application/json");
    expect(headers["X-Hub-Signature-256"]).toBe(
      `sha256=${signSupportWebhookBody(rawBody, "whsec_test")}`
    );
    expect(headers.Authorization).toBe("Bearer whsec_test");
    expect(init.redirect).toBe("error");
  });

  it("does not throw when fetch rejects, returns 500, or times out", async () => {
    supportDocGet.mockResolvedValue({
      data: () => ({
        webhookUrl: "https://hooks.example.com/inbound",
        webhookSecret: "whsec_test",
      }),
    });

    const cases = [
      vi.fn().mockRejectedValue(new Error("network down")),
      vi.fn().mockResolvedValue({ ok: false, status: 500 }),
      vi.fn().mockImplementation(
        () =>
          new Promise((_resolve, reject) => {
            const err = new Error("aborted");
            err.name = "AbortError";
            reject(err);
          })
      ),
    ];

    for (const fetchMock of cases) {
      globalThis.fetch = fetchMock as typeof fetch;
      await expect(
        notifySupportWebhook(payload, "doc-err", "2026-01-01T00:00:00.000Z")
      ).resolves.toBeUndefined();
    }
  });
});