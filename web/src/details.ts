export const siteConfig = {
  name: "Cronica",
  publisher: "Egger & Co.",
  description:
    "Track what you watch. Never lose your place. A watchlist for movies and TV shows with release reminders and iCloud sync across Apple devices.",
  url: "https://www.cronica.watch",
  appStoreUrl: "https://apps.apple.com/app/cronica/id1614950275",
  githubUrl: "https://github.com/eggerco/cronica",
  supportEmail: "support@cronica.watch",
  xUrl: "https://x.com/CronicaApp",
  ogImageUrl: "https://www.cronica.watch/assets/opengraph-image.png",
  ogImageWidth: 1024,
  ogImageHeight: 537,
  ogImageAlt: "Cronica — Track what you watch. Never lose your place.",
} as const;

const CONTENT_ID_PATTERN = /^(\d{1,12})@([01])$/;
const MAX_TITLE_LENGTH = 200;
const MAX_IMG_PATH_LENGTH = 128;

export type DetailsParams = {
  id?: string;
  img?: string;
  posterPath: string | null;
  title: string;
  mediaTypeLabel: string;
  tmdbUrl: string | null;
  posterUrl: string | null;
  deepLinkUrl: string;
  hasContent: boolean;
  hasPoster: boolean;
};

/** Decode until stable so legacy double-encoded share links still render cleanly. */
export function decodeQueryValue(raw: string): string {
  let current = raw.replace(/\+/g, " ");
  for (let i = 0; i < 3; i += 1) {
    try {
      const next = decodeURIComponent(current);
      if (next === current) break;
      current = next;
    } catch {
      break;
    }
  }
  return current.trim();
}

/** Fixes older shares that accidentally duplicated the title in the query value. */
export function collapseDuplicatedTitle(title: string): string {
  const trimmed = title.trim().replace(/\s+/g, " ");
  if (trimmed.length >= 3 && trimmed.length % 2 === 1) {
    const mid = (trimmed.length - 1) / 2;
    if (trimmed[mid] === " ") {
      const left = trimmed.slice(0, mid);
      if (left === trimmed.slice(mid + 1)) {
        return left;
      }
    }
  }
  return trimmed;
}

export function normalizeTitle(raw: string | null): string {
  if (!raw) return "Untitled";
  const bounded = raw.slice(0, MAX_TITLE_LENGTH * 4);
  const cleaned = collapseDuplicatedTitle(
    decodeQueryValue(bounded).replace(/[\u0000-\u001F\u007F]/g, " ")
  );
  if (!cleaned) return "Untitled";
  return cleaned.slice(0, MAX_TITLE_LENGTH).trim() || "Untitled";
}

/**
 * Validates a TMDB-like relative poster path and rejects traversal segments,
 * absolute/protocol-relative URLs, and oversized or non-image values.
 */
export function sanitizePosterPath(img: string | null | undefined): string | null {
  if (!img) return null;
  const decoded = decodeQueryValue(img.slice(0, MAX_IMG_PATH_LENGTH * 4)).trim();
  // Reject absolute, scheme-prefixed, or protocol-relative URLs before normalizing.
  if (
    /^(?:[a-z][a-z0-9+.-]*:)?\/\//i.test(decoded) ||
    decoded.includes("://") ||
    /^[a-z][a-z0-9+.-]*:/i.test(decoded)
  ) {
    return null;
  }

  let path = decoded.replace(/^\/+/, "");
  // Share targets sometimes append the title after the URL, so it lands in `img`.
  const fileMatch = path.match(/^([^\s?#]+\.(?:jpe?g|png|webp|gif))(?:\s|$)/i);
  if (fileMatch) {
    path = fileMatch[1];
  }

  if (!path || path.length > MAX_IMG_PATH_LENGTH || path.includes("\\")) {
    return null;
  }

  const segments = path.split("/");
  if (segments.length > 2) {
    return null;
  }

  for (let i = 0; i < segments.length - 1; i += 1) {
    if (!/^[A-Za-z0-9_-]+$/.test(segments[i])) {
      return null;
    }
  }

  const filename = segments[segments.length - 1];
  if (!/^[A-Za-z0-9_-]+\.(?:jpe?g|png|webp|gif)$/i.test(filename)) {
    return null;
  }

  return path;
}

export function posterImageUrl(img: string | null | undefined): string | null {
  const path = sanitizePosterPath(img);
  if (!path) return null;
  return `https://image.tmdb.org/t/p/w780/${path}`;
}

export function parseContentId(
  raw: string | null | undefined
): { id: string; tmdbId: string; mediaType: "movie" | "tv"; mediaTypeLabel: string } | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  const match = CONTENT_ID_PATTERN.exec(trimmed);
  if (!match) return null;
  const [, tmdbId, typeCode] = match;
  const isMovie = typeCode === "0";
  return {
    id: `${tmdbId}@${typeCode}`,
    tmdbId,
    mediaType: isMovie ? "movie" : "tv",
    mediaTypeLabel: isMovie ? "Movie" : "TV Show",
  };
}

export function parseDetailsSearchParams(searchParams: URLSearchParams): DetailsParams {
  const parsedId = parseContentId(searchParams.get("id"));
  const imgRaw = searchParams.get("img") ?? undefined;
  const title = normalizeTitle(searchParams.get("title"));
  const posterPath = sanitizePosterPath(imgRaw);
  const posterUrl = posterPath ? `https://image.tmdb.org/t/p/w780/${posterPath}` : null;

  const id = parsedId?.id;
  const mediaTypeLabel = parsedId?.mediaTypeLabel ?? "";
  const tmdbUrl = parsedId
    ? `https://www.themoviedb.org/${parsedId.mediaType}/${parsedId.tmdbId}`
    : null;
  const deepLinkUrl = id ? `cronica://${id}` : siteConfig.appStoreUrl;

  return {
    id,
    img: posterPath ?? undefined,
    posterPath,
    title,
    mediaTypeLabel,
    tmdbUrl,
    posterUrl,
    deepLinkUrl,
    hasContent: Boolean(id),
    hasPoster: Boolean(posterUrl),
  };
}

export function buildDetailsPageUrl(details: {
  id: string;
  title: string;
  img?: string;
}): string {
  const params = new URLSearchParams();
  params.set("id", details.id);
  params.set("title", details.title);
  if (details.img) {
    const safeImg = sanitizePosterPath(details.img);
    if (safeImg) {
      params.set("img", safeImg);
    }
  }
  return `${siteConfig.url}/details?${params.toString()}`;
}

function escapeHtml(value: string): string {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

export function renderDetailsPage(url: URL): string {
  const details = parseDetailsSearchParams(url.searchParams);
  const documentTitle = details.hasContent ? `${details.title} — Cronica` : "Open in Cronica";
  const socialTitle = details.hasContent ? details.title : "Cronica";
  const description = details.hasContent
    ? `Open ${details.title} in Cronica — your personal watchlist for movies and TV shows.`
    : siteConfig.description;
  const canonical = details.hasContent
    ? buildDetailsPageUrl({
        id: details.id!,
        title: details.title,
        img: details.posterPath ?? undefined,
      })
    : `${siteConfig.url}/details`;

  const posterMarkup =
    details.hasPoster && details.posterUrl
      ? `<img src="${escapeHtml(details.posterUrl)}" alt="${escapeHtml(details.title)} poster" class="details-poster" width="220" height="330" decoding="async" />`
      : `<div class="details-poster details-poster-placeholder" aria-hidden="true">
        <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" class="details-poster-icon" aria-hidden="true">
          <path d="M5 5a2 2 0 0 1 3.008-1.728l11.997 6.998a2 2 0 0 1 .003 3.458l-12 7A2 2 0 0 1 5 19z"/>
        </svg>
      </div>`;

  const primaryAction = details.hasContent
    ? `<a href="${escapeHtml(details.deepLinkUrl)}" class="button button-primary">Open in Cronica</a>`
    : `<a href="${siteConfig.appStoreUrl}" class="download-cta" aria-label="Download Cronica on the App Store"><img src="/assets/download.svg" alt="Download on the App Store" width="120" height="40" /></a>`;

  const tmdbAction = details.tmdbUrl
    ? `<a href="${escapeHtml(details.tmdbUrl)}" class="button button-secondary" target="_blank" rel="noopener noreferrer">View on TMDB</a>`
    : "";

  const fallbackCopy = details.hasContent
    ? ""
    : `<p class="details-copy">Your personal watchlist for movies and TV shows — with release reminders and iCloud sync.</p>`;

  const appStoreFallback = details.hasContent
    ? `<div class="details-download">
        <p class="details-download-label">Don&apos;t have Cronica yet?</p>
        <a href="${siteConfig.appStoreUrl}" class="download-cta" aria-label="Download Cronica on the App Store"><img src="/assets/download.svg" alt="Download on the App Store" width="120" height="40" /></a>
      </div>`
    : "";

  const hint = details.hasContent
    ? ""
    : `<p class="details-hint">Open a shared movie or TV show link from Cronica to view it here.</p>`;

  const ogImageUrl = details.posterUrl ?? siteConfig.ogImageUrl;
  const ogImageWidth = details.posterUrl ? 780 : siteConfig.ogImageWidth;
  const ogImageHeight = details.posterUrl ? 1170 : siteConfig.ogImageHeight;
  const ogImageAlt = details.posterUrl ? `${details.title} poster` : siteConfig.ogImageAlt;

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <title>${escapeHtml(documentTitle)}</title>
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta name="robots" content="noindex, nofollow">
  <meta name="color-scheme" content="light">
  <meta name="theme-color" content="#f9f9f9">
  <meta name="description" content="${escapeHtml(description)}">
  <link rel="canonical" href="${escapeHtml(canonical)}">
  <meta property="og:title" content="${escapeHtml(socialTitle)}">
  <meta property="og:description" content="${escapeHtml(description)}">
  <meta property="og:url" content="${escapeHtml(canonical)}">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="${escapeHtml(siteConfig.name)}">
  <meta property="og:image" content="${escapeHtml(ogImageUrl)}">
  <meta property="og:image:alt" content="${escapeHtml(ogImageAlt)}">
  <meta property="og:image:width" content="${ogImageWidth}">
  <meta property="og:image:height" content="${ogImageHeight}">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="${escapeHtml(socialTitle)}">
  <meta name="twitter:description" content="${escapeHtml(description)}">
  <meta name="twitter:image" content="${escapeHtml(ogImageUrl)}">
  <meta name="twitter:image:alt" content="${escapeHtml(ogImageAlt)}">
  <link rel="icon" type="image/png" sizes="32x32" href="/assets/favicon-32.png">
  <link rel="icon" type="image/png" sizes="16x16" href="/assets/favicon-16.png">
  <link rel="apple-touch-icon" sizes="180x180" href="/assets/favicon-180.png">
  <link rel="stylesheet" href="/style.css">
</head>
<body class="page-layout details-page">
  <header class="navbar">
    <div class="logo">
      <a href="/" class="logo-link">
        <img src="/assets/icon-64.png" alt="" class="logo-icon" width="24" height="24">
        <span class="logo-text">Cronica</span>
      </a>
    </div>
    <nav aria-label="Primary">
      <a href="/privacy/">Privacy</a>
      <a href="${siteConfig.xUrl}" rel="noopener noreferrer" aria-label="Cronica on X">X</a>
      <a href="mailto:${siteConfig.supportEmail}">Support</a>
    </nav>
  </header>

  <main class="details-shell">
    <section class="details-card">
      ${posterMarkup}
      <h1>${escapeHtml(details.hasContent ? details.title : "Open in Cronica")}</h1>
      ${details.mediaTypeLabel ? `<p class="details-type">${escapeHtml(details.mediaTypeLabel)}</p>` : ""}
      ${fallbackCopy}
      <div class="details-actions">
        ${primaryAction}
        ${tmdbAction}
        ${details.hasContent ? "" : `<a href="/" class="button button-secondary">Back to home</a>`}
      </div>
      ${appStoreFallback}
    </section>
    ${hint}
  </main>

  <footer class="site-footer">
    <p>Copyright &copy; 2026 ${escapeHtml(siteConfig.publisher)} All rights reserved.</p>
  </footer>
</body>
</html>`;
}
