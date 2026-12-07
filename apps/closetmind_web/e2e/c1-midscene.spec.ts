import { test, type TestInfo } from '@playwright/test';
import { PlaywrightAgent } from '@midscene/web/playwright';

function isQuotaOrRateLimitError(err: unknown): boolean {
  const parts: string[] = [];
  let cur: unknown = err;
  while (cur && typeof cur === 'object') {
    const rec = cur as Record<string, unknown>;
    if (typeof rec.message === 'string') parts.push(rec.message);
    if (typeof rec.status === 'number') parts.push(String(rec.status));
    if (typeof rec.code === 'string') parts.push(rec.code);
    cur = rec.cause;
  }
  if (typeof err === 'string') parts.push(err);
  const text = parts.join(' ').toLowerCase();
  return (
    text.includes('429') ||
    text.includes('resource_exhausted') ||
    text.includes('too many requests') ||
    text.includes('rate limit') ||
    text.includes('quota')
  );
}

async function runWith429GracefulSkip(
  testInfo: TestInfo,
  fn: () => Promise<void>,
): Promise<void> {
  try {
    await fn();
  } catch (err) {
    if (isQuotaOrRateLimitError(err)) {
      testInfo.annotations.push({
        type: 'quota-skip',
        description:
          'Skipped Midscene Vision API assertion because free-tier API returned 429 / quota limit.',
      });
      test.skip(true, '429 / free-tier quota limit — skipped API step gracefully');
      return;
    }
    throw err;
  }
}

test.describe('ClosetMind C1 Midscene Vision E2E', () => {
  test('Hero outfit cards match model and weather badge avoids covering face', async ({
    page,
  }, testInfo) => {
    const apiKey = process.env.MIDSCENE_MODEL_API_KEY || process.env.OPENAI_API_KEY;
    test.skip(!apiKey, 'Missing Vision API key in .env.e2e.local — skipping Midscene Vision test.');

    await page.goto('/', { waitUntil: 'networkidle' });
    const agent = new PlaywrightAgent(page);

    await runWith429GracefulSkip(testInfo, async () => {
      await agent.aiAssert(
        'The studio model on the right is wearing an ivory cream shirt and dark pleated wide-leg trousers, matching the two garment cards beside her, and the weather pill sits at the bottom-left without covering her face.',
      );
    });
  });

  test('Login split screen has full-bleed left editorial panel and centered login card', async ({
    page,
  }, testInfo) => {
    const apiKey = process.env.MIDSCENE_MODEL_API_KEY || process.env.OPENAI_API_KEY;
    test.skip(!apiKey, 'Missing Vision API key in .env.e2e.local — skipping Midscene Vision test.');

    await page.goto('/login', { waitUntil: 'networkidle' });
    const agent = new PlaywrightAgent(page);

    await runWith429GracefulSkip(testInfo, async () => {
      await agent.aiAssert(
        'The page is a clean 50/50 split screen: the left half has a warm stone background with subtle corner botanical leaves and ribbon, a compact smartphone mockup displaying a 2D cartoon animation, and a clean editorial quote with mute/pause buttons below it; the right half has a centered white login card with Google and email login controls.',
      );
    });
  });
});
