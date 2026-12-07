import fs from 'node:fs';
import path from 'node:path';
import { expect, test } from '@playwright/test';

const ARTIFACTS_DIR = path.resolve(process.cwd(), 'e2e-artifacts');

test.beforeAll(() => {
  fs.mkdirSync(ARTIFACTS_DIR, { recursive: true });
});

test.describe('ClosetMind C1 Editorial Depth Closet', () => {
  test('renders clean depth stage, transitions smoothly, checks mobile bottom clearance, and switches to catalog', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/closet-preview', { waitUntil: 'networkidle' });

    // Default view mode is Trưng bày (20 Women's sample items)
    const showcaseSwitch = page.getByRole('button', { name: 'Trưng bày' });
    await expect(showcaseSwitch).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByText('01 / 20')).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Áo thun trắng cổ tròn' })).toBeVisible();
    await expect(page.locator('img[alt="Áo thun trắng cổ tròn"]')).toBeVisible();
    await page.waitForTimeout(550);

    // No broken images and no horizontal overflow
    const brokenImages = await page.evaluate(() => {
      return Array.from(document.querySelectorAll('img'))
        .filter((img) => img.offsetParent !== null)
        .filter((img) => !img.complete || img.naturalWidth === 0)
        .map((img) => img.getAttribute('src'));
    });
    expect(brokenImages).toEqual([]);

    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(overflow).toBe(false);

    if (testInfo.project.name === 'desktop') {
      const tablistOverflow = await page
        .getByRole('tablist', { name: 'Lọc theo danh mục' })
        .evaluate((el) => el.scrollWidth > el.clientWidth + 1);
      expect(tablistOverflow).toBe(false);

      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'closet-rack-desktop.png'),
      });
    } else {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'closet-rack-mobile.png'),
      });

      // Verify bottom-most action button does NOT overlap the fixed bottom navigation dock on scroll
      const wornBtn = page.getByRole('button', { name: 'Đã mặc hôm nay' });
      await wornBtn.scrollIntoViewIfNeeded();
      await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
      await page.waitForTimeout(150);
      const btnBox = await wornBtn.boundingBox();
      const navBox = await page
        .getByRole('navigation', { name: 'Thanh điều hướng di động' })
        .boundingBox();
      expect(btnBox).not.toBeNull();
      expect(navBox).not.toBeNull();
      expect(btnBox!.y + btnBox!.height).toBeLessThanOrEqual(navBox!.y + 1);
    }

    // Navigate next with button -> 02 / 20
    await page.getByRole('button', { name: 'Món đồ tiếp theo' }).click();
    await expect(page.getByText('02 / 20')).toBeVisible();
    await expect(
      page.getByRole('heading', { name: 'Áo sơ mi màu be phom rộng' }),
    ).toBeVisible();
    await expect(page.locator('img[alt="Áo sơ mi màu be phom rộng"]')).toBeVisible();
    await page.waitForTimeout(550);

    if (testInfo.project.name === 'desktop') {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'closet-rack-cream-shirt-desktop.png'),
      });

      // Click side neighbor card directly to return to 01 / 20
      await page.getByRole('button', { name: 'Chọn Áo thun trắng cổ tròn' }).click();
      await expect(page.getByText('01 / 20')).toBeVisible();
      await expect(page.getByRole('heading', { name: 'Áo thun trắng cổ tròn' })).toBeVisible();
      await page.waitForTimeout(500);
    } else {
      await page.getByRole('button', { name: 'Món đồ trước' }).click();
      await expect(page.getByText('01 / 20')).toBeVisible();
      await page.waitForTimeout(450);
    }

    // Keyboard ArrowRight / ArrowLeft
    await page.keyboard.press('ArrowRight');
    await expect(page.getByText('02 / 20')).toBeVisible();
    await page.keyboard.press('ArrowLeft');
    await expect(page.getByText('01 / 20')).toBeVisible();
    await page.waitForTimeout(450);

    // Expand inline search via magnifying glass -> search "trench" -> close search
    await page.getByRole('button', { name: 'Tìm kiếm món đồ' }).click();
    const searchInput = page.getByLabel('Tìm kiếm món đồ trong tủ');
    await expect(searchInput).toBeVisible();
    await searchInput.fill('trench');
    await expect(page.getByText('01 / 01')).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Áo khoác trench coat màu be' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Món đồ tiếp theo' })).toHaveCount(0);
    await page.getByRole('button', { name: 'Đóng tìm kiếm' }).click();
    await expect(page.getByText('01 / 20')).toBeVisible();

    // Open GarmentDetailDrawer & verify Giá mua present while Chi phí mỗi lần mặc is gone
    await page.getByRole('button', { name: 'Xem chi tiết' }).click();
    const drawer = page.getByRole('dialog');
    await expect(drawer).toBeVisible();
    await expect(drawer.getByText('Giá mua')).toBeVisible();
    await expect(drawer.getByText('290.000 ₫')).toBeVisible();
    await expect(page.getByText('Chi phí mỗi lần mặc')).toHaveCount(0);
    await page.keyboard.press('Escape');
    await expect(drawer).toHaveCount(0);

    // Mark worn today increments count
    await page.getByRole('button', { name: 'Đã mặc hôm nay' }).click();
    await expect(page.getByText(/Mặc 10 lần/)).toBeVisible();

    // Filter to Giày (2) -> 01 / 02, crisp studio sneakers
    await page.getByRole('tab', { name: /^Giày\s*2$/ }).click();
    await expect(page.getByText('01 / 02')).toBeVisible();
    await expect(page.getByText('Giày sneaker trắng tối giản')).toBeVisible();
    await expect(page.locator('img[alt="Giày sneaker trắng tối giản"]')).toBeVisible();
    await page.waitForTimeout(550);

    if (testInfo.project.name === 'desktop') {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'closet-rack-shoes-desktop.png'),
      });
    }

    // Reset filter to Tất cả and switch to Mục lục (catalog)
    await page.getByRole('tab', { name: /^Tất cả\s*20$/ }).click();
    await page.getByRole('button', { name: 'Mục lục' }).click();
    await expect(page.getByRole('button', { name: 'Mục lục' })).toHaveAttribute(
      'aria-pressed',
      'true',
    );
    await expect(page.getByRole('button', { name: /Xem chi tiết / })).toHaveCount(20);
    await page.waitForTimeout(450);

    // Switch sample pack: Women -> Men (18) -> Both (29) -> Women (20)
    await page.getByRole('button', { name: 'Chọn bộ tủ đồ mẫu' }).click();
    const pickerDialog = page.getByRole('dialog', { name: 'Chọn bộ tủ đồ mẫu' });
    await expect(pickerDialog).toBeVisible();
    await pickerDialog.getByRole('button', { name: /Thời trang Nam/ }).click();
    await expect(pickerDialog).toHaveCount(0);
    await expect(page.getByRole('tab', { name: /^Tất cả\s*18$/ })).toBeVisible();
    await expect(page.getByText('Áo sơ mi Oxford trắng nam')).toBeVisible();
    await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
    await page.waitForLoadState('networkidle');
    await page.evaluate(() => window.scrollTo(0, 0));
    const menBrokenImages = await page.evaluate(() => {
      return Array.from(document.querySelectorAll('img'))
        .filter((img) => img.offsetParent !== null)
        .filter((img) => !img.complete || img.naturalWidth === 0)
        .map((img) => img.getAttribute('src'));
    });
    expect(menBrokenImages).toEqual([]);

    await page.getByRole('button', { name: 'Chọn bộ tủ đồ mẫu' }).click();
    await page.getByRole('dialog', { name: 'Chọn bộ tủ đồ mẫu' }).getByRole('button', { name: /Cả 2 bộ/ }).click();
    await expect(page.getByRole('tab', { name: /^Tất cả\s*29$/ })).toBeVisible();

    await page.getByRole('button', { name: 'Chọn bộ tủ đồ mẫu' }).click();
    await page.getByRole('dialog', { name: 'Chọn bộ tủ đồ mẫu' }).getByRole('button', { name: /Thời trang Nữ/ }).click();
    await expect(page.getByRole('tab', { name: /^Tất cả\s*20$/ })).toBeVisible();

    if (testInfo.project.name === 'desktop') {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'closet-catalog-desktop.png'),
      });
    }

    expect(errors).toEqual([]);
  });
});
