import assert from "node:assert/strict";
import test from "node:test";
import {
  buildDetailsPageUrl,
  collapseDuplicatedTitle,
  decodeQueryValue,
  normalizeTitle,
  parseContentId,
  parseDetailsSearchParams,
  posterImageUrl,
  renderDetailsPage,
  sanitizePosterPath,
} from "./details.ts";

test("decodeQueryValue unwraps double-encoded titles", () => {
  assert.equal(
    decodeQueryValue("Spider-Man:%2520Brand%2520New%2520Day"),
    "Spider-Man: Brand New Day"
  );
});

test("collapseDuplicatedTitle removes accidental repeats in linear time", () => {
  assert.equal(
    collapseDuplicatedTitle("Spider-Man: Brand New Day Spider-Man: Brand New Day"),
    "Spider-Man: Brand New Day"
  );
  assert.equal(collapseDuplicatedTitle("Dune Part Two"), "Dune Part Two");

  // Large space-heavy input should finish cleanly without quadratic slicing.
  const large = Array.from({ length: 5000 }, (_, i) => `w${i}`).join(" ");
  assert.equal(collapseDuplicatedTitle(large), large);
});

test("normalizeTitle fixes the broken production share URL and bounds length", () => {
  const broken =
    "Spider-Man:%2520Brand%2520New%2520Day%20Spider-Man:%20Brand%20New%20Day";
  assert.equal(normalizeTitle(broken), "Spider-Man: Brand New Day");

  const oversized = "A".repeat(500);
  assert.equal(normalizeTitle(oversized).length, 200);
  assert.equal(normalizeTitle("   \u0000\n\t  "), "Untitled");
});

test("posterImageUrl normalizes leading slash and strips appended share titles", () => {
  assert.equal(
    posterImageUrl("/bjiS5ipwxb9JFy3XRRN4OAilSeX.jpg"),
    "https://image.tmdb.org/t/p/w780/bjiS5ipwxb9JFy3XRRN4OAilSeX.jpg"
  );
  assert.equal(
    posterImageUrl("7WsyChQLEftFiDOVTGkv3hFpyyt.jpg Avengers: Infinity War"),
    "https://image.tmdb.org/t/p/w780/7WsyChQLEftFiDOVTGkv3hFpyyt.jpg"
  );
});

test("posterImageUrl rejects traversal, absolute URLs, schemes, and non-image paths", () => {
  assert.equal(posterImageUrl("https://evil.example/x.jpg"), null);
  assert.equal(posterImageUrl("//image.tmdb.org/t/p/w780/x.jpg"), null);
  assert.equal(posterImageUrl("javascript:alert(1)"), null);
  assert.equal(posterImageUrl("data:image/png;base64,AAAA.png"), null);
  assert.equal(posterImageUrl("../etc/passwd"), null);
  assert.equal(posterImageUrl("../../../anything.jpg"), null);
  assert.equal(posterImageUrl("w780/../../secret.png"), null);
  assert.equal(posterImageUrl("a/b/c/poster.jpg"), null);
  assert.equal(posterImageUrl("..hidden.jpg"), null);
  assert.equal(posterImageUrl("foo\\bar.jpg"), null);
  assert.equal(sanitizePosterPath(`${"a".repeat(130)}.jpg`), null);
});

test("parseContentId validates strict TMDB numeric id and media type", () => {
  assert.deepEqual(parseContentId("969681@0"), {
    id: "969681@0",
    tmdbId: "969681",
    mediaType: "movie",
    mediaTypeLabel: "Movie",
  });
  assert.deepEqual(parseContentId("1396@1"), {
    id: "1396@1",
    tmdbId: "1396",
    mediaType: "tv",
    mediaTypeLabel: "TV Show",
  });
  assert.equal(parseContentId("123@9"), null);
  assert.equal(parseContentId("../../settings@0"), null);
  assert.equal(parseContentId("tmdb/callback?approved=true"), null);
  assert.equal(parseContentId("simkl/callback"), null);
  assert.equal(parseContentId("@0"), null);
  assert.equal(parseContentId("123@0@1"), null);
});

test("parseDetailsSearchParams renders clean title, TMDB URL, and poster", () => {
  const params = new URLSearchParams(
    "id=969681@0&img=/bjiS5ipwxb9JFy3XRRN4OAilSeX.jpg&title=Spider-Man:%2520Brand%2520New%2520Day%20Spider-Man:%20Brand%20New%20Day"
  );
  const details = parseDetailsSearchParams(params);
  assert.equal(details.title, "Spider-Man: Brand New Day");
  assert.equal(details.mediaTypeLabel, "Movie");
  assert.equal(details.tmdbUrl, "https://www.themoviedb.org/movie/969681");
  assert.equal(details.deepLinkUrl, "cronica://969681@0");
  assert.equal(
    details.posterUrl,
    "https://image.tmdb.org/t/p/w780/bjiS5ipwxb9JFy3XRRN4OAilSeX.jpg"
  );
  assert.equal(details.hasContent, true);
  assert.equal(details.hasPoster, true);
});

test("parseDetailsSearchParams falls back safely on invalid or injected IDs", () => {
  for (const rawId of ["123@9", "../../settings@0", "tmdb/callback?approved=true"]) {
    const details = parseDetailsSearchParams(new URLSearchParams(`id=${encodeURIComponent(rawId)}&title=Test`));
    assert.equal(details.id, undefined);
    assert.equal(details.hasContent, false);
    assert.equal(details.mediaTypeLabel, "");
    assert.equal(details.tmdbUrl, null);
    assert.equal(details.deepLinkUrl, "https://apps.apple.com/app/cronica/id1614950275");
  }
});

test("buildDetailsPageUrl encodes title once and omits invalid img values", () => {
  const url = buildDetailsPageUrl({
    id: "969681@0",
    title: "Spider-Man: Brand New Day",
    img: "bjiS5ipwxb9JFy3XRRN4OAilSeX.jpg",
  });
  assert.equal(
    url,
    "https://www.cronica.watch/details?id=969681%400&title=Spider-Man%3A+Brand+New+Day&img=bjiS5ipwxb9JFy3XRRN4OAilSeX.jpg"
  );
  const parsed = parseDetailsSearchParams(new URL(url).searchParams);
  assert.equal(parsed.title, "Spider-Man: Brand New Day");

  const sanitizedUrl = buildDetailsPageUrl({
    id: "969681@0",
    title: "Test",
    img: "https://evil.example/x.jpg",
  });
  assert.equal(sanitizedUrl, "https://www.cronica.watch/details?id=969681%400&title=Test");
});

test("renderDetailsPage emits clean social metadata, noindex, App Store fallback, and escapes XSS", () => {
  const html = renderDetailsPage(
    new URL(
      "https://www.cronica.watch/details?id=969681@0&img=bji.jpg&title=Spider-Man%3A%20Brand%20New%20Day"
    )
  );
  assert.match(html, /<title>Spider-Man: Brand New Day — Cronica<\/title>/);
  assert.match(html, /<meta name="robots" content="noindex, nofollow">/);
  assert.match(html, /property="og:title" content="Spider-Man: Brand New Day"/);
  assert.match(html, /href="cronica:\/\/969681@0"/);
  assert.match(html, /href="https:\/\/apps\.apple\.com\/app\/cronica\/id1614950275"/);
  assert.match(html, /Copyright &copy; 2026 Egger &amp; Co\. All rights reserved\./);
  assert.doesNotMatch(html, /%20|%2520/);

  const xssHtml = renderDetailsPage(
    new URL(
      "https://www.cronica.watch/details?id=969681@0&img=https://evil.example/x.jpg&title=%3Cscript%3Ealert(1)%3C/script%3E"
    )
  );
  assert.doesNotMatch(xssHtml, /<script>/);
  assert.doesNotMatch(xssHtml, /evil\.example/);
});
