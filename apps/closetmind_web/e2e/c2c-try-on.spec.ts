import fs from 'node:fs';
import path from 'node:path';
import { expect, test } from '@playwright/test';

const ARTIFACTS_DIR = path.resolve(process.cwd(), 'e2e-artifacts');
const MODEL_FEMALE_PATH = path.resolve(
  process.cwd(),
  'public/assets/tryon_models/model_female.jpg',
);
const MODEL_MALE_PATH = path.resolve(
  process.cwd(),
  'public/assets/tryon_models/model_male.jpg',
);

test.beforeAll(() => {
  fs.mkdirSync(ARTIFACTS_DIR, { recursive: true });
});

test.describe('ClosetMind C2c AI Try-On Studio', () => {
  test('supports 5 clothing categories, slot rules, curtain cancel, 1:1 slider, session history, personal consent reset, and closet shortcut', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/tryon-preview', { waitUntil: 'networkidle' });

    // 1. No horizontal overflow & broken images
    const initialOverflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(initialOverflow).toBe(false);

    const brokenImages = await page.evaluate(() => {
      return Array.from(document.querySelectorAll('img'))
        .filter((img) => img.offsetParent !== null)
        .filter((img) => !img.complete || img.naturalWidth === 0)
        .map((img) => img.getAttribute('src'));
    });
    expect(brokenImages).toEqual([]);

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

    // 2. Only 5 clothing categories + Tất cả appear in filter tabs (no Giày or Phụ kiện)
    const tablist = page.getByRole('tablist', { name: 'Lọc nhóm quần áo thử đồ' });
    await expect(tablist.getByRole('tab')).toHaveCount(6);
    await expect(tablist.getByRole('tab', { name: /Giày/ })).toHaveCount(0);
    await expect(tablist.getByRole('tab', { name: /Phụ kiện/ })).toHaveCount(0);

    // 3. Slot conflict check: Dress replaces top, then selecting top + pants + outerwear => 3/4 món
    await expect(page.getByText('1/4 món')).toBeVisible();
    await page.getByRole('button', { name: /Váy liền midi xanh rêu/ }).click();
    await expect(page.getByText('1/4 món')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Bỏ chọn Váy liền midi xanh rêu' })).toBeVisible();

    await page.getByRole('button', { name: /Áo sơ mi màu be phom rộng/ }).click();
    await expect(page.getByRole('button', { name: 'Bỏ chọn Váy liền midi xanh rêu' })).toHaveCount(0);
    await page.getByRole('button', { name: /Quần tây ống suông đen/ }).click();
    await page.getByRole('button', { name: /Áo khoác trench coat màu be/ }).click();
    await expect(page.getByText('3/4 món')).toBeVisible();

    await page.waitForTimeout(250);
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c2c-tryon-ready-${testInfo.project.name}.png`),
      fullPage: false,
    });

    // 4. Click Mặc thử AI -> 2 linen curtains close cleanly (no popup, no sliced PNG) -> Hủy lượt thử
    await page.getByRole('button', { name: 'Mặc thử AI (3 món)' }).click();
    const cancelRunBtn = page.getByRole('button', { name: 'Hủy lượt thử' });
    await expect(cancelRunBtn).toBeVisible();
    await expect(page.locator('img[src*="fitting_room_curtain.png"]')).toHaveCount(0);
    await expect(page.locator('img[src*="loading_tryon_mirror.png"]')).toHaveCount(0);
    await cancelRunBtn.click();
    await expect(cancelRunBtn).toHaveCount(0);
    await expect(page.getByRole('alert')).toHaveCount(0);

    // 5. Run Try-On to completion -> capture curtain mid-run -> Before/After slider + Download + Session History (1/6)
    await page.getByRole('button', { name: 'Mặc thử AI (3 món)' }).click();
    await page.waitForTimeout(300);
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c2c-tryon-curtain-${testInfo.project.name}.png`),
      fullPage: false,
    });
    const slider = page.getByRole('slider', {
      name: 'So sánh trước và sau khi thử đồ AI',
    });
    await expect(slider).toBeVisible({ timeout: 10_000 });
    await expect(page.getByRole('button', { name: 'Tải ảnh về máy' })).toBeVisible();
    await expect(page.getByText('Các bộ vừa thử trong phiên (1/6)')).toBeVisible();

    // Keyboard slider control
    await slider.scrollIntoViewIfNeeded();
    await page.waitForTimeout(350);
    await slider.focus();
    await page.keyboard.press('ArrowRight');
    await expect(slider).toHaveAttribute('aria-valuenow', '57');

    // Pointer drag slider control
    const sliderBox = await slider.boundingBox();
    expect(sliderBox).not.toBeNull();
    const startX = sliderBox!.x + sliderBox!.width * 0.5;
    const endX = sliderBox!.x + sliderBox!.width * 0.25;
    const midY = sliderBox!.y + sliderBox!.height * 0.5;
    await page.mouse.move(startX, midY);
    await page.mouse.down();
    await page.mouse.move(endX, midY, { steps: 6 });
    await page.mouse.up();
    const afterDragVal = Number(await slider.getAttribute('aria-valuenow'));
    expect(afterDragVal).toBeLessThan(40);

    await page.waitForTimeout(250);
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c2c-tryon-result-${testInfo.project.name}.png`),
      fullPage: false,
    });

    // 6. Run a 2nd outfit -> Session History shows 2/6 -> click 1st history thumbnail switches instantly
    await page.getByRole('button', { name: 'Bỏ chọn hết' }).click();
    await page.getByRole('button', { name: /Váy liền đen dáng suông/ }).click();
    await page.getByRole('button', { name: 'Mặc thử AI (1 món)' }).click();
    await expect(page.getByText('Các bộ vừa thử trong phiên (2/6)')).toBeVisible({
      timeout: 10_000,
    });

    const historySection = page.getByRole('region', { name: 'Các bộ vừa thử trong phiên' });
    await historySection.getByRole('button').nth(1).click();
    await expect(page.getByRole('button', { name: 'Hủy lượt thử' })).toHaveCount(0);
    await expect(slider).toBeVisible();

    // 7. Personal photo mode + Privacy consent dialog + Consent reset when photo changes
    await page.getByRole('button', { name: 'Ảnh của tôi' }).click();
    await page.locator('#tryon-personal-photo-input').setInputFiles(MODEL_FEMALE_PATH);
    await expect(page.getByText('Đã chọn ảnh của bạn')).toBeVisible();

    await page.getByRole('button', { name: 'Mặc thử AI (1 món)' }).click();
    const consentDialog = page.getByRole('dialog', { name: 'Xác nhận gửi ảnh để thử đồ AI' });
    await expect(consentDialog).toBeVisible();

    if (testInfo.project.name === 'desktop') {
      await page.waitForTimeout(250);
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'c2c-tryon-consent-desktop.png'),
        fullPage: false,
      });
    }

    await consentDialog.getByRole('button', { name: 'Đồng ý & mặc thử' }).click();
    await expect(consentDialog).toHaveCount(0);
    await expect(page.getByText('Các bộ vừa thử trong phiên (3/6)')).toBeVisible({
      timeout: 10_000,
    });

    // Change personal photo -> consent MUST reset and ask again
    await page.locator('#tryon-personal-photo-input').setInputFiles(MODEL_MALE_PATH);
    await expect(
      page.getByText('Sẽ hỏi xác nhận quyền riêng tư khi bấm mặc thử'),
    ).toBeVisible();
    await page.getByRole('button', { name: 'Mặc thử AI (1 món)' }).click();
    await expect(
      page.getByRole('dialog', { name: 'Xác nhận gửi ảnh để thử đồ AI' }),
    ).toBeVisible();
    await page.keyboard.press('Escape');

    // 8. Cross-chapter Closet detail drawer shortcut
    await page.goto('/dev/closet-preview', { waitUntil: 'networkidle' });
    await page.getByRole('button', { name: 'Xem chi tiết' }).click();
    const detailDrawer = page.getByRole('dialog');
    await expect(detailDrawer).toBeVisible();
    await expect(detailDrawer.getByRole('button', { name: 'Thử món này với AI' })).toBeVisible();
    await detailDrawer.getByRole('button', { name: 'Thử món này với AI' }).click();
    await expect(page).toHaveURL(/\/dev\/tryon-preview$/);
    await expect(page.getByRole('button', { name: 'Bỏ chọn Áo thun trắng cổ tròn' })).toBeVisible();

    // Unsupported category (shoes) in Closet detail drawer must NOT show Try-On shortcut
    await page.goto('/dev/closet-preview', { waitUntil: 'networkidle' });
    await page.getByRole('tab', { name: /^Giày\s*2$/ }).click();
    await page.getByRole('button', { name: 'Xem chi tiết' }).click();
    await expect(page.getByRole('dialog')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Thử món này với AI' })).toHaveCount(0);

    const finalOverflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(finalOverflow).toBe(false);
    expect(errors).toEqual([]);
  });
});
