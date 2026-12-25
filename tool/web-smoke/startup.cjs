'use strict';

const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const { fulfillAniListFixture } = require('./library-fixtures.cjs');

const baseUrl = process.argv[2] || 'http://127.0.0.1:8765/';
const baseOrigin = new URL(baseUrl).origin;
const inviteLinksUrl =
  'https://raw.githubusercontent.com/RyanYuuki/AnymeX/main/github_assets/links.json';

function flutterPreferenceScript() {
  const preferences = {
    joinDialogShowCount: 3,
    hasShownHomeDonationDialog: true,
    dontShowDonationDialog: true,
  };

  for (const [key, value] of Object.entries(preferences)) {
    localStorage.setItem(
      `flutter.${key}`,
      JSON.stringify(JSON.stringify({ val: value })),
    );
  }
}

async function enableFlutterAccessibility(
  page,
  expectedIdentifier = 'anymex-onboarding-next',
) {
  const prompt = page.getByRole('button', { name: /enable accessibility/i });
  if (await prompt.count()) {
    await prompt.focus();
    await page.keyboard.press('Enter');
  }

  await page
    .locator(`[flt-semantics-identifier="${expectedIdentifier}"]`)
    .waitFor({ state: 'visible', timeout: 30000 });
}

async function clickIdentifier(page, identifier) {
  const target = page.locator(
    `[flt-semantics-identifier="${identifier}"]`,
  ).first();
  try {
    await target.waitFor({ state: 'visible', timeout: 20000 });
  } catch (error) {
    const state = await page.evaluate(() => ({
      pageText: document.body.innerText.slice(0, 2400),
      identifiers: Array.from(
        document.querySelectorAll('[flt-semantics-identifier]'),
      )
        .map((element) => element.getAttribute('flt-semantics-identifier'))
        .slice(-100),
      libraryTypes: Array.from(
        document.querySelectorAll(
          '[flt-semantics-identifier^="anymex-library-type-"]',
        ),
      ).map((element) => ({
        id: element.getAttribute('flt-semantics-identifier'),
        ariaSelected: element.getAttribute('aria-selected'),
        ariaPressed: element.getAttribute('aria-pressed'),
        outerHTML: element.outerHTML.slice(0, 500),
      })),
    })).catch(() => ({ pageText: '', identifiers: [] }));
    throw new Error(
      `Flutter control ${identifier} did not appear: ${JSON.stringify(state)}`,
      { cause: error },
    );
  }
  await target.click({ timeout: 10000 });
}

async function assertNoRuntimeError(page, pageErrors) {
  assert.deepEqual(pageErrors, [], 'Browser reported uncaught JavaScript errors');

  const errorText = await page.locator('body').innerText().catch(() => '');
  const runtimeError = /something went wrong|fluttererror|lateinitializationerror|nosuchmethoderror|null check operator used on a null value/i;
  assert.equal(runtimeError.test(errorText), false, 'Flutter displayed a runtime error');
}

async function createSmokePage(browser, label, viewport) {
  const context = await browser.newContext({ viewport });
  await context.addInitScript(flutterPreferenceScript);
  await context.route('**/*', async (route) => {
    const requestUrl = new URL(route.request().url());
    if (await fulfillAniListFixture(route)) return;
    if (requestUrl.href === inviteLinksUrl) {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({ showJoinDialog: false }),
      });
      return;
    }

    if (requestUrl.origin !== baseOrigin) {
      await route.abort('blockedbyclient');
      return;
    }
    await route.continue();
  });

  const page = await context.newPage();
  const pageErrors = [];
  const sameOriginFailures = [];
  const aniListEvents = [];
  page.on('pageerror', (error) => pageErrors.push(error.message));
  page.on('request', (request) => {
    if (new URL(request.url()).origin !== 'https://graphql.anilist.co') return;
    let variables;
    try {
      const body = request.postDataJSON();
      variables = body?.variables;
      aniListEvents.push({
        event: 'request',
        method: request.method(),
        url: request.url(),
        variables,
        query: body?.query,
      });
    } catch {
      variables = undefined;
      aniListEvents.push({
        event: 'request',
        method: request.method(),
        url: request.url(),
        variables,
      });
    }
  });
  page.on('response', (response) => {
    if (new URL(response.url()).origin !== 'https://graphql.anilist.co') return;
    aniListEvents.push({
      event: 'response',
      status: response.status(),
      url: response.url(),
    });
  });
  page.on('requestfailed', (request) => {
    if (new URL(request.url()).origin !== 'https://graphql.anilist.co') return;
    aniListEvents.push({
      event: 'requestfailed',
      method: request.method(),
      url: request.url(),
      error: request.failure()?.errorText,
    });
  });
  page.on('response', (response) => {
    if (new URL(response.url()).origin === baseOrigin && response.status() >= 400) {
      sameOriginFailures.push(`${response.status()} ${response.url()}`);
    }
  });

  await page.goto(baseUrl, { waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page);
  await assertNoRuntimeError(page, pageErrors);

  return {
    context,
    page,
    pageErrors,
    sameOriginFailures,
    aniListEvents,
    label,
  };
}

async function finishGuestOnboarding(smoke, { includeNovel = false } = {}) {
  const { page, pageErrors } = smoke;
  for (let step = 0; step < 4; step += 1) {
    if (step === 1) {
      await page.getByText('Choose a catalog to browse as a guest.').waitFor({
        state: 'visible',
        timeout: 10000,
      });
    }
    if (step === 2 && includeNovel) {
      await page.getByText('Novel', { exact: true }).click({ timeout: 10000 });
    }
    const nextButton = page.locator(
      '[flt-semantics-identifier="anymex-onboarding-next"]',
    ).first();
    const buttonLabel = (await nextButton.innerText()).trim();
    assert.equal(
      /get started/i.test(buttonLabel),
      step === 3,
      `${smoke.label}: unexpected onboarding button on step ${step + 1}: ${buttonLabel}`,
    );
    await nextButton.click({ timeout: 10000 });
    await page.waitForTimeout(450);
    await assertNoRuntimeError(page, pageErrors);
  }

  try {
    await page.waitForFunction(() => {
      const raw = localStorage.getItem('flutter.isFirstTime');
      return raw != null && JSON.parse(JSON.parse(raw)).val === false;
    }, null, { timeout: 20000 });
  } catch (error) {
    const state = await page.evaluate(() => ({
      firstTime: localStorage.getItem('flutter.isFirstTime'),
      storedKeys: Object.keys(localStorage).filter((key) => key.startsWith('flutter.')).slice(0, 20),
      visibleText: document.body.innerText.slice(0, 1600),
    }));
    throw new Error(`${smoke.label}: onboarding did not persist completion: ${JSON.stringify(state)}`, { cause: error });
  }
}

async function verifyProfileJourney(smoke) {
  const { page, pageErrors, label } = smoke;
  const profileIdentifier =
    label === 'desktop' ? 'anymex-profile-rail' : 'anymex-profile-header';

  await clickIdentifier(page, profileIdentifier);
  await clickIdentifier(page, 'anymex-incognito');
  await page.waitForFunction(() => {
    const raw = localStorage.getItem('flutter.incognitoMode');
    return raw != null && JSON.parse(JSON.parse(raw)).val === true;
  }, null, { timeout: 10000 });

  await clickIdentifier(page, 'anymex-open-extensions');
  const availability = page.locator(
    '[flt-semantics-identifier="anymex-extension-availability"]',
  );
  await availability.waitFor({ state: 'visible', timeout: 20000 });
  await page.getByText(/browser extension runtime adapter/i).waitFor({
    state: 'visible',
    timeout: 10000,
  });
  await assertNoRuntimeError(page, pageErrors);

  await clickIdentifier(page, 'anymex-navigate-back');
  await clickIdentifier(page, profileIdentifier);
  await clickIdentifier(page, 'anymex-open-settings');
  await page
    .locator('[flt-semantics-identifier="anymex-settings-page"]')
    .waitFor({ state: 'visible', timeout: 20000 });
  await assertNoRuntimeError(page, pageErrors);

  await clickIdentifier(page, 'anymex-navigate-back');
  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, profileIdentifier);
  await clickIdentifier(page, profileIdentifier);
  const incognito = page.locator(
    '[flt-semantics-identifier="anymex-incognito"]',
  );
  await incognito.waitFor({ state: 'visible', timeout: 10000 });
  const enabledSwitch = incognito.locator('[aria-checked="true"]');
  await enabledSwitch.waitFor({ state: 'attached', timeout: 10000 });
  await assertNoRuntimeError(page, pageErrors);
}

async function verifyBrowserCollectionsJourney(smoke, itemType) {
  const { page, pageErrors, aniListEvents, label } = smoke;
  const isManga = itemType === 'manga';
  const title = isManga ? 'AnymeX Smoke Manga' : 'AnymeX Smoke Anime';
  const mediaId = isManga ? '900002' : '900001';

  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-nav-anime');
  await clickIdentifier(page, isManga ? 'anymex-nav-manga' : 'anymex-nav-anime');
  await clickIdentifier(page, isManga ? 'anymex-manga-search' : 'anymex-anime-search');

  const search = page.getByRole('textbox').first();
  await search.waitFor({ state: 'visible', timeout: 20000 });
  const requestStart = aniListEvents.length;
  await search.click();
  await page.waitForFunction(
    () => document.activeElement?.getAttribute('data-semantics-role') === 'text-field',
    null,
    { timeout: 10000 },
  );
  await page.keyboard.type(title);
  await page.keyboard.press('Enter');
  assert.equal(
    await search.inputValue(),
    title,
    `${label}: browser keyboard did not enter the full search query`,
  );
  const searchResult = page.locator(
    `[flt-semantics-identifier="anymex-search-result-${mediaId}"]`,
  ).first();
  try {
    await searchResult.waitFor({ state: 'visible', timeout: 20000 });
  } catch (error) {
    const pageText = await page.locator('body').innerText().catch(() => '');
    throw new Error(
      `${label}: AniList fixture result did not render: ${JSON.stringify({
        title,
        pageText: pageText.slice(0, 2400),
        requests: aniListEvents.slice(requestStart),
      })}`,
      { cause: error },
    );
  }
  await searchResult.click({ timeout: 10000 });
  await clickIdentifier(page, 'anymex-collection-action');

  const defaultCollection = page.locator(
    '[flt-semantics-identifier="anymex-collection-list-Default"]',
  );
  await defaultCollection.waitFor({ state: 'visible', timeout: 20000 });
  await defaultCollection.click();
  await page
    .locator(
      '[flt-semantics-identifier="anymex-collection-list-Default"][aria-checked="true"]',
    )
    .waitFor({ state: 'attached', timeout: 10000 });
  await page.getByText('Save', { exact: true }).last().click();
  await defaultCollection.waitFor({ state: 'detached', timeout: 20000 });
  await assertNoRuntimeError(page, pageErrors);
  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-nav-library');
  await clickIdentifier(page, 'anymex-nav-library');
  if (isManga) await clickIdentifier(page, 'anymex-library-type-manga');

  const libraryItem = page.locator(
    `[flt-semantics-identifier="anymex-library-item-${mediaId}"]`,
  );
  try {
    await libraryItem.waitFor({ state: 'visible', timeout: 20000 });
  } catch (error) {
    const state = await page.evaluate(async () => {
      const databases = await indexedDB.databases();
      const browserDatabases = await Promise.all(databases.map(async (info) => {
        if (!info.name) return { name: info.name, stores: [] };
        const database = await new Promise((resolve, reject) => {
          const request = indexedDB.open(info.name);
          request.onsuccess = () => resolve(request.result);
          request.onerror = () => reject(request.error);
        });
        try {
          const stores = await Promise.all(
            Array.from(database.objectStoreNames).map(async (storeName) => {
              const records = await new Promise((resolve, reject) => {
                const request = database
                  .transaction(storeName, 'readonly')
                  .objectStore(storeName)
                  .getAll();
                request.onsuccess = () => resolve(request.result);
                request.onerror = () => reject(request.error);
              });
              return { storeName, records };
            }),
          );
          return { name: info.name, stores };
        } finally {
          database.close();
        }
      }));
      return {
        pageText: document.body.innerText.slice(0, 2400),
        identifiers: Array.from(
          document.querySelectorAll('[flt-semantics-identifier]'),
        )
          .map((element) => element.getAttribute('flt-semantics-identifier'))
          .slice(-100),
        libraryTypes: Array.from(
          document.querySelectorAll(
            '[flt-semantics-identifier^="anymex-library-type-"]',
          ),
        ).map((element) => ({
          id: element.getAttribute('flt-semantics-identifier'),
          ariaSelected: element.getAttribute('aria-selected'),
          ariaPressed: element.getAttribute('aria-pressed'),
          outerHTML: element.outerHTML.slice(0, 500),
        })),
        browserDatabases,
      };
    }).catch((diagnosticError) => ({
      pageText: '',
      identifiers: [],
      diagnosticError: diagnosticError.message,
    }));
    throw new Error(
      `${label}: saved ${itemType} did not appear in Library: ${JSON.stringify(state)}`,
      { cause: error },
    );
  }

  await clickIdentifier(page, `anymex-library-item-${mediaId}`);
  await clickIdentifier(page, 'anymex-collection-action');
  const savedCollection = page.locator(
    '[flt-semantics-identifier="anymex-collection-list-Default"]',
  );
  await savedCollection.waitFor({ state: 'visible', timeout: 20000 });
  const checkedCollection = page.locator(
    '[flt-semantics-identifier="anymex-collection-list-Default"][aria-checked="true"]',
  );
  await checkedCollection.waitFor({ state: 'attached', timeout: 10000 });
  await savedCollection.click();
  await page.getByText('Save', { exact: true }).last().click();
  await savedCollection.waitFor({ state: 'detached', timeout: 20000 });
  await assertNoRuntimeError(page, pageErrors);
  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-nav-library');
  await clickIdentifier(page, 'anymex-nav-library');
  if (isManga) await clickIdentifier(page, 'anymex-library-type-manga');
  await libraryItem.waitFor({ state: 'detached', timeout: 20000 });
  await clickIdentifier(page, 'anymex-library-history');
  await libraryItem.waitFor({ state: 'detached', timeout: 10000 });
  await assertNoRuntimeError(page, pageErrors);
  console.log(`${label}: ${itemType} collection save, reload, remove, and empty history passed`);
}

async function verifyNovelGuestJourney(smoke) {
  const { page, pageErrors, aniListEvents } = smoke;
  const title = 'AnymeX Smoke Novel';
  const mediaId = '900003';

  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-nav-novel');
  await clickIdentifier(page, 'anymex-nav-novel');
  await clickIdentifier(page, 'anymex-novel-search');

  const search = page.getByRole('textbox').first();
  await search.waitFor({ state: 'visible', timeout: 20000 });
  const requestStart = aniListEvents.length;
  await search.click();
  await page.waitForFunction(
    () => document.activeElement?.getAttribute('data-semantics-role') === 'text-field',
    null,
    { timeout: 10000 },
  );
  await page.keyboard.type(title);
  await page.keyboard.press('Enter');

  const searchResult = page.locator(
    `[flt-semantics-identifier="anymex-search-result-${mediaId}"]`,
  ).first();
  await searchResult.waitFor({ state: 'visible', timeout: 20000 });
  const novelRequest = aniListEvents.slice(requestStart).find((event) =>
    event.event === 'request' &&
    typeof event.variables?.search === 'string' &&
    event.variables.format_in?.includes('NOVEL'));
  assert.ok(novelRequest, 'AniList Novel search must request format_in NOVEL');
  assert.match(novelRequest.query || '', /type\s*:\s*MANGA/i);
  assert.match(novelRequest.query || '', /\n\s*format\s*\n\s*averageScore/i);
  assert.deepEqual(novelRequest.variables.format_in, ['NOVEL']);

  await searchResult.click({ timeout: 10000 });
  await page.getByText(title, { exact: true }).last().waitFor({
    state: 'visible',
    timeout: 20000,
  });
  await page.getByText('Read', { exact: true }).last().click({ timeout: 10000 });
  const unavailableMessage = page.locator(
    '[flt-semantics-identifier="anymex-web-source-unavailable"]',
  );
  await unavailableMessage.waitFor({ state: 'visible', timeout: 20000 });
  await page.getByText(/browser extension runtime adapter is not connected/i).waitFor({
    state: 'visible',
    timeout: 10000,
  });
  await clickIdentifier(page, 'anymex-browse-extensions');
  await page.locator(
    '[flt-semantics-identifier="anymex-extension-availability"]',
  ).waitFor({ state: 'visible', timeout: 20000 });
  await clickIdentifier(page, 'anymex-navigate-back');
  await page.getByText('Info', { exact: true }).last().click({ timeout: 10000 });
  await assertNoRuntimeError(page, pageErrors);

  await clickIdentifier(page, 'anymex-collection-action');
  const collection = page.locator(
    '[flt-semantics-identifier="anymex-collection-list-Default"]',
  );
  await collection.waitFor({ state: 'visible', timeout: 20000 });
  await collection.click();
  await page.locator(
    '[flt-semantics-identifier="anymex-collection-list-Default"][aria-checked="true"]',
  ).waitFor({ state: 'attached', timeout: 10000 });
  await page.getByText('Save', { exact: true }).last().click();
  await collection.waitFor({ state: 'detached', timeout: 20000 });

  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-nav-library');
  await clickIdentifier(page, 'anymex-nav-library');
  await clickIdentifier(page, 'anymex-library-type-novel');
  const libraryItem = page.locator(
    `[flt-semantics-identifier="anymex-library-item-${mediaId}"]`,
  );
  await libraryItem.waitFor({ state: 'visible', timeout: 20000 });
  await clickIdentifier(page, `anymex-library-item-${mediaId}`);
  await clickIdentifier(page, 'anymex-collection-action');

  const savedCollection = page.locator(
    '[flt-semantics-identifier="anymex-collection-list-Default"]',
  );
  await savedCollection.waitFor({ state: 'visible', timeout: 20000 });
  await page.locator(
    '[flt-semantics-identifier="anymex-collection-list-Default"][aria-checked="true"]',
  ).waitFor({ state: 'attached', timeout: 10000 });
  await savedCollection.click();
  await page.getByText('Save', { exact: true }).last().click();
  await savedCollection.waitFor({ state: 'detached', timeout: 20000 });

  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-nav-library');
  await clickIdentifier(page, 'anymex-nav-library');
  await clickIdentifier(page, 'anymex-library-type-novel');
  await page.getByText('Your library is empty', { exact: true }).waitFor({
    state: 'visible',
    timeout: 20000,
  });
  await clickIdentifier(page, 'anymex-library-history');
  await page.getByText('No history found.', { exact: true }).waitFor({
    state: 'visible',
    timeout: 20000,
  });
  await assertNoRuntimeError(page, pageErrors);
  console.log('tablet: Novel search, Read fallback, extensions, collection persistence, and empty history passed');
}

async function verifyMobileNovelTabPreference(smoke) {
  const { page, pageErrors } = smoke;

  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-profile-header');
  await clickIdentifier(page, 'anymex-profile-header');
  await clickIdentifier(page, 'anymex-open-settings');
  await page.locator(
    '[flt-semantics-identifier="anymex-settings-page"]',
  ).waitFor({ state: 'visible', timeout: 20000 });
  await clickIdentifier(page, 'anymex-header-search-toggle');
  const settingsSearch = page.getByRole('textbox').first();
  await settingsSearch.waitFor({ state: 'visible', timeout: 10000 });
  await settingsSearch.click();
  await page.waitForFunction(
    () => document.activeElement?.getAttribute('data-semantics-role') === 'text-field',
    null,
    { timeout: 10000 },
  );
  await page.keyboard.type('UI Components');
  assert.equal(
    await settingsSearch.inputValue(),
    'UI Components',
    'mobile: browser keyboard did not enter the settings search query',
  );
  await clickIdentifier(
    page,
    'anymex-settings-search-result-interface_layout_styling_ui_components',
  );
  await page
    .locator('[flt-semantics-identifier="anymex-reorder-navigation-tabs"]')
    .press('Enter', { timeout: 10000 });
  await clickIdentifier(page, 'anymex-show-nav-tab-novel');
  await page.getByText('Save', { exact: true }).last().click();

  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('flutter-view').waitFor({ timeout: 30000 });
  await enableFlutterAccessibility(page, 'anymex-nav-novel');
  await clickIdentifier(page, 'anymex-nav-novel');
  await page.locator(
    '[flt-semantics-identifier="anymex-web-source-unavailable"]',
  ).waitFor({ state: 'visible', timeout: 20000 });
  await assertNoRuntimeError(page, pageErrors);
  console.log('mobile: Novel tab restored through navigation settings and survives reload');
}

async function main() {
  const browser = await chromium.launch({ headless: true });
  const smokes = [];

  try {
    smokes.push(
      await createSmokePage(browser, 'desktop', {
        width: 1440,
        height: 900,
      }),
    );
    await finishGuestOnboarding(smokes[0]);
    await verifyProfileJourney(smokes[0]);
    await verifyBrowserCollectionsJourney(smokes[0], 'anime');

    smokes.push(
      await createSmokePage(browser, 'mobile', {
        width: 390,
        height: 844,
      }),
    );
    await finishGuestOnboarding(smokes[1]);
    await verifyProfileJourney(smokes[1]);
    await verifyBrowserCollectionsJourney(smokes[1], 'manga');
    await verifyMobileNovelTabPreference(smokes[1]);

    smokes.push(
      await createSmokePage(browser, 'tablet', {
        width: 768,
        height: 1024,
      }),
    );
    await finishGuestOnboarding(smokes[2], { includeNovel: true });
    await verifyNovelGuestJourney(smokes[2]);

    for (const smoke of smokes) {
      assert.deepEqual(
        smoke.sameOriginFailures,
        [],
        `${smoke.label} browser had failed same-origin release resources`,
      );
      await assertNoRuntimeError(smoke.page, smoke.pageErrors);
      console.log(`${smoke.label}: onboarding, profile, settings, extensions, and persisted preferences passed`);
    }
  } finally {
    for (const smoke of smokes) await smoke.context.close();
    await browser.close();
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
