import { renderDetailsPage } from "./details.ts";

export interface WorkerEnv {
  ASSETS: Fetcher;
}

const DETAILS_HTML_CSP =
  "default-src 'self'; img-src 'self' https://image.tmdb.org; style-src 'self'; script-src 'none'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'";

const BASE_SECURITY_HEADERS: Record<string, string> = {
  "x-content-type-options": "nosniff",
  "referrer-policy": "strict-origin-when-cross-origin",
};

const DETAILS_HEADERS: Record<string, string> = {
  ...BASE_SECURITY_HEADERS,
  "content-type": "text/html; charset=utf-8",
  "cache-control": "no-store",
  "content-security-policy": DETAILS_HTML_CSP,
  "x-frame-options": "DENY",
  "permissions-policy": "camera=(), microphone=(), geolocation=()",
  "x-robots-tag": "noindex, nofollow",
};

function methodNotAllowedResponse(): Response {
  return new Response("Method Not Allowed", {
    status: 405,
    headers: {
      ...BASE_SECURITY_HEADERS,
      allow: "GET, HEAD",
      "content-type": "text/plain; charset=utf-8",
    },
  });
}

async function handleRequest(request: Request, env: WorkerEnv): Promise<Response> {
  const url = new URL(request.url);

  if (url.pathname === "/details/") {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return methodNotAllowedResponse();
    }
    url.pathname = "/details";
    return Response.redirect(url.toString(), 301);
  }

  if (url.pathname === "/details") {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return methodNotAllowedResponse();
    }
    const body = request.method === "HEAD" ? null : renderDetailsPage(url);
    return new Response(body, {
      status: 200,
      headers: DETAILS_HEADERS,
    });
  }

  if (
    url.pathname === "/.well-known/apple-app-site-association" ||
    url.pathname === "/apple-app-site-association"
  ) {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return methodNotAllowedResponse();
    }
    const assetURL = new URL("/.well-known/apple-app-site-association", request.url);
    const assetResponse = await env.ASSETS.fetch(new Request(assetURL, request));
    if (!assetResponse.ok) {
      return assetResponse;
    }
    return new Response(request.method === "HEAD" ? null : assetResponse.body, {
      status: 200,
      headers: {
        ...BASE_SECURITY_HEADERS,
        "content-type": "application/json",
        "cache-control": "public, max-age=3600",
      },
    });
  }

  return env.ASSETS.fetch(request);
}

export default {
  async fetch(request: Request, env: WorkerEnv): Promise<Response> {
    try {
      return await handleRequest(request, env);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      let pathname = "unknown";
      try {
        pathname = new URL(request.url).pathname;
      } catch {
        // Ignore malformed URL when logging fallback error.
      }
      console.error(
        JSON.stringify({
          message: "unhandled_worker_error",
          method: request.method,
          path: pathname,
          error: message,
        })
      );
      return new Response("Internal Server Error", {
        status: 500,
        headers: {
          ...BASE_SECURITY_HEADERS,
          "content-type": "text/plain; charset=utf-8",
          "cache-control": "no-store",
        },
      });
    }
  },
} satisfies ExportedHandler<WorkerEnv>;
