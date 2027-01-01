# Cronica Website

Marketing site and universal link handler for [Cronica](https://apps.apple.com/app/cronica/id1614950275).

Part of the [eggerco/cronica](https://github.com/eggerco/cronica) monorepo. Static site served by a **Cloudflare Worker**.

**Live:** [www.cronica.watch](https://www.cronica.watch)

## Development

From this directory (`web/`):

```bash
npm install
npm run dev
```

Open the local URL shown by Wrangler (usually `http://localhost:8787`).

## Verification

```bash
npm run check
npm test
```

## Deploy (Cloudflare Workers)

1. Install dependencies: `npm install`
2. Log in to Cloudflare: `npx wrangler login`
3. Deploy: `npm run deploy`
4. In the Cloudflare dashboard:
   - Attach `www.cronica.watch` as the Worker custom domain.
   - Redirect `cronica.watch/*` → `https://www.cronica.watch/$1` (301) using a Cloudflare Page Rule or Redirect Rule.
   - Enable **Always Use HTTPS** and **HSTS** in Cloudflare SSL/TLS settings.

Static files live in `public/` and are served directly by Cloudflare Static Assets (with security headers in `public/_headers`), keeping Worker invocations at zero for static traffic. `run_worker_first` in `wrangler.toml` routes only `/details`, `/details/`, `/.well-known/*`, and `/apple-app-site-association` to the Worker for dynamic share pages (with Open Graph metadata and `noindex`) and the AASA `application/json` `Content-Type`.

## Universal links

`/.well-known/apple-app-site-association` is served for iOS Universal Links to open `/details` in the app (path `/details` only, matching the app parser; `/details/` redirects 301 to `/details`). The app needs the Associated Domains entitlement (`applinks:www.cronica.watch`) in `Shared/Configuration/Cronica.entitlements`.

## Pages

| Path | Description |
|------|-------------|
| `/` | Landing page |
| `/privacy/` | Privacy policy |
| `/details?id=&img=&title=` | Deep-link handler for shared titles (`noindex`) |
| `/404.html` | Not found page (`noindex`) |

## Assets

- `public/assets/opengraph-image.png` — default social preview image (`1024×537` PNG)
- `public/assets/phone-mockup.png` — Cronica iPhone hero screenshot (`1350×1255` PNG)
- `public/assets/icon-64.png` — lightweight `64×64` navbar icon
