import fs from 'node:fs';
import path from 'node:path';
import { expect, test } from '@playwright/test';

const ARTIFACTS_DIR = path.resolve(process.cwd(), 'e2e-artifacts');

test.beforeAll(() => {
  fs.mkdirSync(ARTIFACTS_DIR, { recursive: true });
});

test.describe('ClosetMind C2b Weekly Planner', () => {
  test('flips magazine days, swaps day & inline garment, marks worn, sends to try-on, and configures week', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/planner-preview', { waitUntil: 'networkidle' });

    // 1. No horizontal overflow & mobile bottom dock buttons >= 44px
    const initialOverflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(initialOverflow).toBe(false);

    if (testInfo.project.name === 'mobile') {
      const dockButtons = page.locator(
        'nav[aria-label="Thanh điều hướng di động"] a, nav[aria-label="Thanh điều hướng di động"] button',
      );
      const count = await dockButtons.count();
      expect(count).toBe(4);
      for (let i = 0; i < count; i++) {
        const box = await dockButtons.nth(i).boundingBox();
        expect(box).not.toBeNull();
        expect(box!.height).toBeGreaterThanOrEqual(44);
      }
    }

    // 2. Day strip shows 7 days, clicking day 2 flips magazine page
    const dayTabs = page.getByRole('tablist', { name: 'Chọn ngày trong tuần' }).getByRole('tab');
    await expect(dayTabs).toHaveCount(7);
    await expect(page.getByText('Trang 01 / 07')).toBeVisible();

    await dayTabs.nth(1).click();
    await expect(page.getByText('Trang 02 / 07')).toBeVisible();

    // Capture main magazine view screenshot
    await page.waitForTimeout(400);
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c2b-planner-${testInfo.project.name}.png`),
      fullPage: false,
    });

    // 3. Swap entire day with AI
    await page.getByRole('button', { name: 'Đổi riêng ngày này' }).click();
    await page.waitForTimeout(350);

    // 4. Tap-to-swap inline garment on magazine spread
    await page.getByRole('button', { name: /^Đổi món / }).first().click();
    const inlineTray = page.getByLabel('Khay tự chỉnh món đồ');
    await expect(inlineTray).toBeVisible();

    const candidateButtons = inlineTray.locator('button').filter({ hasNotText: /Xong|Hoàn tác|Bỏ khỏi bộ/ });
    const candidateCount = await candidateButtons.count();
    if (candidateCount > 0) {
      await candidateButtons.first().click();
      await expect(page.getByText('Bộ phối do bạn tự chỉnh')).toBeVisible();
    }
    await inlineTray.getByRole('button', { name: 'Xong' }).click();
    await expect(inlineTray).toHaveCount(0);

    // 5. Like outfit & mark worn today
    const likeBtn = page.getByRole('button', { name: /Thả tim lưu gu bộ này|Bỏ lưu bộ yêu thích/ });
    await likeBtn.click();
    await expect(likeBtn).toHaveAttribute('aria-pressed', 'true');

    await page.getByRole('button', { name: 'Đã mặc hôm nay' }).click();
    await expect(page.getByText('Đã mặc', { exact: true }).first()).toBeVisible();

    // 6. Open Config & Style Memory drawer -> configure -> generate replacement draft
    await page.getByRole('button', { name: 'Tùy chỉnh & Tạo lịch' }).click();
    const configDialog = page.getByRole('dialog', { name: 'Thiết lập & Gu thời trang' });
    await expect(configDialog).toBeVisible();

    await configDialog.getByLabel('Thành phố xem thời tiết').selectOption('hanoi');
    await configDialog.getByRole('button', { name: 'Tối giản' }).click();
    await configDialog.getByRole('button', { name: 'Gu thời trang AI đã nhớ' }).click();
    await page.waitForTimeout(250);

    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c2b-config-${testInfo.project.name}.png`),
      fullPage: false,
    });

    await configDialog.getByRole('button', { name: 'Nhờ AI phối lịch mới' }).click();
    await expect(configDialog).toHaveCount(0);

    await expect(page.getByText('Đang xem lịch gợi ý mới')).toBeVisible();
    await page.getByRole('button', { name: 'Lưu thay thế lịch cũ' }).click();
    await expect(page.getByText('Đang xem lịch gợi ý mới')).toHaveCount(0);

    const finalOverflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(finalOverflow).toBe(false);

    // 7. Send to Try-On AI navigates directly to /dev/tryon-preview with pre-selected clothing
    await page.getByRole('button', { name: 'Đem đi thử đồ AI' }).click();
    await expect(page).toHaveURL(/\/dev\/tryon-preview$/);
    await expect(page.getByRole('heading', { name: 'Phòng thử đồ AI' })).toBeVisible();
    await expect(page.getByRole('button', { name: /Mặc thử AI \(\d+ món\)/ })).toBeVisible();

    expect(errors).toEqual([]);
  });
});
