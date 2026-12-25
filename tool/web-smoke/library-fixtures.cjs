'use strict';

const ANILIST_ORIGIN = 'https://graphql.anilist.co';

function fixtureMedia(itemType) {
  const isNovel = itemType === 'novel';
  const isManga = isNovel || itemType === 'manga';
  const title = isNovel
    ? 'AnymeX Smoke Novel'
    : isManga
      ? 'AnymeX Smoke Manga'
      : 'AnymeX Smoke Anime';
  return {
    id: isNovel ? 900003 : isManga ? 900002 : 900001,
    idMal: null,
    title: {
      userPreferred: title,
      english: title,
      romaji: title,
      native: title,
    },
    synonyms: [],
    description: 'Synthetic browser collection fixture.',
    coverImage: { color: '#456789', large: '', extraLarge: '' },
    bannerImage: null,
    type: isManga ? 'MANGA' : 'ANIME',
    averageScore: 82,
    episodes: isManga ? null : 12,
    chapters: isManga ? 20 : null,
    season: null,
    seasonYear: 2025,
    duration: 24,
    status: 'FINISHED',
    format: isNovel ? 'NOVEL' : isManga ? 'MANGA' : 'TV',
    popularity: 1000,
    countryOfOrigin: 'JP',
    source: 'ORIGINAL',
    startDate: { year: 2025, month: 1, day: 1 },
    endDate: { year: 2025, month: 12, day: 31 },
    genres: ['Drama'],
    tags: [],
    studios: { nodes: [] },
    characters: { edges: [] },
    nextAiringEpisode: null,
    rankings: [],
    favourites: 0,
    staffPreview: { edges: [] },
    externalLinks: [],
    trailer: null,
    relations: { edges: [] },
    recommendations: { edges: [] },
  };
}

async function fulfillAniListFixture(route) {
  const requestUrl = new URL(route.request().url());
  if (requestUrl.origin !== ANILIST_ORIGIN) return false;

  const requestHeaders = route.request().headers();
  const origin = requestHeaders.origin;
  const corsHeaders = {
    'access-control-allow-origin': origin,
    vary: 'Origin',
  };

  if (route.request().method() === 'OPTIONS') {
    await route.fulfill({
      status: 204,
      headers: {
        ...corsHeaders,
        'access-control-allow-methods': 'POST, OPTIONS',
        'access-control-allow-headers':
          requestHeaders['access-control-request-headers'] || 'content-type',
        'access-control-max-age': '86400',
      },
    });
    return true;
  }

  const body = route.request().postDataJSON() || {};
  if (typeof body.variables?.search === 'string') {
    const requestedType = String(body.variables?.type || '').toUpperCase();
    const requestedFormats = Array.isArray(body.variables?.format_in)
      ? body.variables.format_in.map((format) => String(format).toUpperCase())
      : [];
    const queryType = body.query?.match(/\btype\s*:\s*(ANIME|MANGA)\b/i)?.[1]?.toUpperCase();
    const itemType = requestedFormats.includes('NOVEL')
      ? 'novel'
      : requestedType === 'MANGA' || queryType === 'MANGA'
        ? 'manga'
        : 'anime';
    console.log(
      `[web-smoke] AniList search fixture requested=${requestedType || 'inline'} query=${queryType || 'unknown'} formats=${requestedFormats.join(',') || 'none'} response=${itemType}`,
    );
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      headers: corsHeaders,
      body: JSON.stringify({
        data: {
          Page: { media: [fixtureMedia(itemType)] },
        },
      }),
    });
    return true;
  }

  const itemType = Number(body.variables?.id) === 900003
    ? 'novel'
    : Number(body.variables?.id) === 900002
      ? 'manga'
      : 'anime';
  await route.fulfill({
    status: 200,
    contentType: 'application/json',
    headers: corsHeaders,
    body: JSON.stringify({
      data: {
        Media: fixtureMedia(itemType),
        Page: { mediaList: [] },
      },
    }),
  });
  return true;
}

module.exports = { fulfillAniListFixture };
