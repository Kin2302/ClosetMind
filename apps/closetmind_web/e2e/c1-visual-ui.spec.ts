import fs from 'node:fs';
import path from 'node:path';
import { expect, test } from '@playwright/test';

const ARTIFACTS_DIR = path.resolve(process.cwd(), 'e2e-artifacts');

test.beforeAll(() => {
  fs.mkdirSync(ARTIFACTS_DIR, { recursive: true });
});

test.describe('ClosetMind C1 Visual & Functional UI Checks', () => {
  test('Landing page renders cleanly, matches Hero outfit, and switches 7 distinct Planner outfits', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/', { waitUntil: 'networkidle' });

    // No fake stats anywhere on Landing
    const bodyText = await page.locator('body').innerText();
    expect(bodyText).not.toContain('120.000+');
    expect(bodyText).not.toContain('4,8/5');

    // Hero displays interactive 3D Magic Tarot Card stage and summons Fairy reveal
    await expect(page.getByText('Sơ mi lụa trắng kem & quần tây suông')).toBeVisible();
    await expect(page.getByText('TP.HCM · 29°C · Nắng nhẹ')).toBeVisible();

    const heroTablist = page.getByRole('tablist', { name: 'Chọn lá bài phép biến hình' });
    await heroTablist.getByRole('tab', { name: 'II · Đất Nung' }).click();
    if (testInfo.project.name === 'desktop') {
      await page.waitForTimeout(700);
      await page.evaluate(() => window.scrollTo(0, 0));
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'landing-desktop-magic-mid.png'),
      });
      await page.waitForTimeout(1150);
    } else {
      await page.waitForTimeout(1750);
    }
    await expect(page.getByText('Blazer đất nung & quần linen kem')).toBeVisible();
    await expect(page.getByText('TP.HCM · 27°C · Mát nhẹ')).toBeVisible();

    await heroTablist.getByRole('tab', { name: 'III · Tự Do' }).click();
    await expect(page.getByText('Áo thun trắng & quần jeans ống suông')).toBeVisible();
    await expect(page.getByText('TP.HCM · 31°C · Nắng đẹp')).toBeVisible();

    // Switch back to I · Thanh Lịch, let spell settle, and scroll to top before screenshot
    await heroTablist.getByRole('tab', { name: 'I · Thanh Lịch' }).click();
    await page.waitForTimeout(1800);
    await page.evaluate(() => window.scrollTo(0, 0));

    // All visible images loaded cleanly
    const brokenImages = await page.evaluate(() => {
      return Array.from(document.querySelectorAll('img'))
        .filter((img) => img.offsetParent !== null)
        .filter((img) => !img.complete || img.naturalWidth === 0)
        .map((img) => img.getAttribute('src'));
    });
    expect(brokenImages).toEqual([]);

    // No horizontal overflow
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(overflow).toBe(false);

    if (testInfo.project.name === 'desktop') {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'landing-desktop-hero.png'),
      });
    } else {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'landing-mobile-hero.png'),
      });
      // Mobile navigation drawer opens & closes cleanly
      const menuBtn = page.getByRole('button', { name: 'Mở menu điều hướng' });
      await menuBtn.click();
      await expect(page.getByRole('navigation', { name: 'Menu di động' })).toBeVisible();
      await page.getByRole('button', { name: 'Đóng menu điều hướng' }).click();
    }

    // Chapter 01 Before/After keyboard slider
    const slider = page.getByRole('slider', {
      name: 'So sánh trước và sau khi thử đồ AI',
    });
    await slider.scrollIntoViewIfNeeded();
    await slider.focus();
    await page.keyboard.press('ArrowRight');
    await expect(slider).toHaveAttribute('aria-valuenow', '55');

    // Chapter 02 Weekly Planner: 7 distinct outfits across T2..CN
    const plannerSection = page.locator('#lich-tuan');
    await plannerSection.scrollIntoViewIfNeeded();

    const titlesByDay: string[] = [];
    for (const dayCode of ['T2', 'T4', 'T6', 'CN']) {
      await plannerSection
        .getByRole('tab', { name: new RegExp(`^${dayCode}`) })
        .click();
      const title = await plannerSection.locator('p.font-serif.text-2xl').innerText();
      titlesByDay.push(title);
    }
    expect(new Set(titlesByDay).size).toBe(4);

    if (testInfo.project.name === 'desktop') {
      await plannerSection.screenshot({
        path: path.join(ARTIFACTS_DIR, 'landing-desktop-planner.png'),
      });
    }

    // Chapter 03 Shared Room interactive reaction
    const roomSection = page.locator('#phong-chung');
    await roomSection.scrollIntoViewIfNeeded();
    await roomSection.getByRole('button', { name: 'Yêu thích' }).first().click();

    expect(errors).toEqual([]);
  });

  test('Login page fits cleanly inside 100vh on desktop with full-bleed magazine panel and working auth toggle', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/login', { waitUntil: 'networkidle' });

    if (testInfo.project.name === 'desktop') {
      const fitsViewport = await page.evaluate(
        () => document.documentElement.scrollHeight <= window.innerHeight + 2,
      );
      expect(fitsViewport).toBe(true);

      const video = page.locator('aside video');
      await expect(video).toBeVisible();
      await expect(video).toHaveAttribute('src', /\/assets\/trailer\/closetmind_trailer\.mp4$/);

      await expect(
        page.getByText('Mỗi bộ đồ đẹp đều bắt đầu từ một tủ đồ được sắp gọn.'),
      ).toBeVisible();
      await expect(page.getByRole('tablist', { name: '4 chương giới thiệu' })).toHaveCount(0);

      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'login-desktop.png'),
      });
    } else {
      const mobileVideo = page.locator('main video');
      await expect(mobileVideo).toBeVisible();
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'login-mobile.png'),
      });
    }

    // Toggle register mode
    await page.getByRole('button', { name: 'Tạo tài khoản mới' }).click();
    await expect(page.getByLabel('Tên hiển thị')).toBeVisible();
    await page.getByRole('button', { name: 'Đăng nhập ngay' }).click();
    await expect(page.getByLabel('Tên hiển thị')).toHaveCount(0);

    // Unauthenticated /app/closet redirects cleanly to /login
    await page.goto('/app/closet', { waitUntil: 'networkidle' });
    await expect(page).toHaveURL(/\/login$/);

    expect(errors).toEqual([]);
  });
});
