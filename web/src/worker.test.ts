import assert from "node:assert/strict";
import test from "node:test";
import worker, { type WorkerEnv } from "./worker.ts";

function createMockEnv(
  handler: (request: Request) => Response | Promise<Response>
): WorkerEnv {
  return {
    ASSETS: {
      fetch: (input: RequestInfo | URL) => {
        const request = input instanceof Request ? input : new Request(input);
        return Promise.resolve(handler(request));
      },
    } as Fetcher,
  };
}

test("redirects /details/ to /details preserving query string", async () => {
  const env = createMockEnv(() => new Response("unused"));
  const res = await worker.fetch(
    new Request("https://www.cronica.watch/details/?id=969681@0&title=Test"),
    env
  );
  assert.equal(res.status, 301);
  assert.equal(
    res.headers.get("location"),
    "https://www.cronica.watch/details?id=969681@0&title=Test"
  );
});

test("renders /details with strict security headers, noindex, and supports HEAD / rejects POST", async () => {
  const env = createMockEnv(() => new Response("unused"));

  const getRes = await worker.fetch(
    new Request("https://www.cronica.watch/details?id=969681@0&title=Test"),
    env
  );
  assert.equal(getRes.status, 200);
  assert.equal(getRes.headers.get("x-content-type-options"), "nosniff");
  assert.equal(getRes.headers.get("x-frame-options"), "DENY");
  assert.equal(getRes.headers.get("x-robots-tag"), "noindex, nofollow");
  assert.equal(getRes.headers.get("cache-control"), "no-store");
  assert.match(getRes.headers.get("content-security-policy") ?? "", /image\.tmdb\.org/);
  assert.match(await getRes.text(), /Test — Cronica/);

  const headRes = await worker.fetch(
    new Request("https://www.cronica.watch/details?id=969681@0&title=Test", {
      method: "HEAD",
    }),
    env
  );
  assert.equal(headRes.status, 200);
  assert.equal(await headRes.text(), "");

  const postRes = await worker.fetch(
    new Request("https://www.cronica.watch/details", { method: "POST" }),
    env
  );
  assert.equal(postRes.status, 405);
  assert.equal(postRes.headers.get("allow"), "GET, HEAD");
});

test("serves apple-app-site-association as application/json with nosniff", async () => {
  const aasa = JSON.stringify({ applinks: { apps: [], details: [] } });
  const env = createMockEnv((req) => {
    assert.equal(new URL(req.url).pathname, "/.well-known/apple-app-site-association");
    return new Response(aasa, { status: 200 });
  });

  for (const path of ["/.well-known/apple-app-site-association", "/apple-app-site-association"]) {
    const res = await worker.fetch(new Request(`https://www.cronica.watch${path}`), env);
    assert.equal(res.status, 200);
    assert.equal(res.headers.get("content-type"), "application/json");
    assert.equal(res.headers.get("x-content-type-options"), "nosniff");
    assert.equal(await res.text(), aasa);
  }
});

test("falls through to ASSETS for static routes", async () => {
  const env = createMockEnv(
    () =>
      new Response("<!DOCTYPE html><html></html>", {
        status: 200,
        headers: { "content-type": "text/html; charset=utf-8" },
      })
  );

  const res = await worker.fetch(new Request("https://www.cronica.watch/"), env);
  assert.equal(res.status, 200);
  assert.match(await res.text(), /<!DOCTYPE html>/);
});

test("catches unexpected asset errors and returns 500 with security headers", async () => {
  const env = createMockEnv(() => {
    throw new Error("simulated asset outage");
  });

  const originalError = console.error;
  const logged: string[] = [];
  console.error = (msg?: unknown) => {
    logged.push(String(msg));
  };

  try {
    const res = await worker.fetch(new Request("https://www.cronica.watch/"), env);
    assert.equal(res.status, 500);
    assert.equal(res.headers.get("x-content-type-options"), "nosniff");
    assert.equal(res.headers.get("cache-control"), "no-store");
    assert.equal(logged.length, 1);
    const parsed = JSON.parse(logged[0]) as { message: string; path: string };
    assert.equal(parsed.message, "unhandled_worker_error");
    assert.equal(parsed.path, "/");
  } finally {
    console.error = originalError;
  }
});
