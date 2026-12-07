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

test.describe('ClosetMind C3a Shared Fitting Room', () => {
  test('supports moodboard frames, zoom/fit, reactions, comments, QR invite, room AI try-on with 2-step consent, and lobby validation', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/room-preview', { waitUntil: 'networkidle' });

    // 1. Check zero horizontal overflow & broken images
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

    if (testInfo.project.name === 'desktop') {
      await expect(
        page.locator('nav[aria-label="Điều hướng ứng dụng"] a', { hasText: 'Trang chủ' }),
      ).toHaveCount(0);
    }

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

    // 2. Preview starts inside active room ATEL26 with 2 frames + 1 scratchpad item
    await expect(page.getByRole('heading', { name: 'Phối đồ cà phê cuối tuần' })).toBeVisible();
    await expect(page.locator('[data-look-id="look_1"]')).toBeVisible();
    await expect(page.locator('[data-look-id="look_2"]')).toBeVisible();
    await expect(page.getByText('Đồ để tạm')).toBeVisible();

    await page.waitForTimeout(250);
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c3a-room-board-${testInfo.project.name}.png`),
      fullPage: false,
    });

    // 3. Add Bộ #3, fit all frames, and add a garment from dock
    await page.getByRole('button', { name: 'Thêm bộ' }).click();
    await expect(page.locator('[data-look-id="look_3"]')).toBeVisible();
    await page.getByRole('button', { name: 'Thu vừa toàn bộ khung' }).click();

    if (testInfo.project.name === 'desktop') {
      await expect(
        page.locator('nav[aria-label="Điều hướng ứng dụng"] a', { hasText: 'Trang chủ' }),
      ).toHaveCount(0);
    }

    if (testInfo.project.name === 'mobile') {
      await page.getByRole('button', { name: 'Khay đồ' }).click();
    }
    const rackPanel = page.getByRole('complementary', { name: 'Khay lấy quần áo' }).or(
      page.getByRole('dialog', { name: 'Khay lấy quần áo' }),
    );
    await rackPanel.getByRole('button', { name: /Tủ của tôi/ }).click();
    await rackPanel.getByRole('button', { name: /Áo sơ mi màu be phom rộng/ }).click();
    if (testInfo.project.name === 'desktop') {
      await expect(
        page.locator('nav[aria-label="Điều hướng ứng dụng"] a', { hasText: 'Trang chủ' }),
      ).toHaveCount(0);
    }

    if (testInfo.project.name === 'mobile') {
      await rackPanel.getByRole('button', { name: 'Thu gọn khay lấy đồ' }).click();
    }
    await expect(
      page.locator('[data-look-id="look_3"]').getByText('Áo sơ mi màu be phom rộng'),
    ).toBeVisible();

    // 4. Toggle Heart & Fire reactions on Bộ #2
    await page.getByRole('button', { name: 'Thả tim Bộ #2' }).click();
    await expect(page.getByRole('button', { name: 'Thả tim Bộ #2' })).toHaveAttribute(
      'aria-pressed',
      'true',
    );
    await page.getByRole('button', { name: 'Thả lửa Bộ #2' }).click();
    await expect(page.getByRole('button', { name: 'Thả lửa Bộ #2' })).toHaveAttribute(
      'aria-pressed',
      'true',
    );

    // 5. Open Comments drawer for Bộ #1, toggle Cả phòng, and send a comment
    await page.getByRole('button', { name: 'Góp ý cho Bộ #1' }).click();
    const commentsDialog = page.getByRole('dialog', { name: 'Góp ý trong phòng' });
    await expect(commentsDialog).toBeVisible();
    await commentsDialog.getByRole('button', { name: 'Cả phòng' }).click();
    await expect(
      commentsDialog.getByText('Mọi người xem giúp mình chọn bộ đi cà phê chiều nay nhé.'),
    ).toBeVisible();
    await commentsDialog.getByLabel('Nội dung góp ý').fill('Mình thích phối thêm áo khoác nhẹ!');
    await commentsDialog.getByRole('button', { name: 'Gửi góp ý' }).click();
    await expect(commentsDialog.getByText('Mình thích phối thêm áo khoác nhẹ!')).toBeVisible();
    await commentsDialog.getByRole('button', { name: 'Đóng khung góp ý' }).click();

    // 6. Open QR Invite dialog
    await page.getByRole('button', { name: 'Mời bạn' }).click();
    const inviteDialog = page.getByRole('dialog', { name: 'Mời bạn vào phòng' });
    await expect(inviteDialog).toBeVisible();
    await expect(
      inviteDialog.getByRole('img', { name: 'Mã QR mời vào phòng ATEL26' }),
    ).toBeVisible();
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c3a-room-invite-${testInfo.project.name}.png`),
      fullPage: false,
    });
    await inviteDialog.getByRole('button', { name: 'Đóng hộp thoại mời bạn' }).click();

    // 7. Open Room AI Try-On modal on Bộ #1 -> check 2-step personal consent + run mock + publish
    const look1 = page.locator('[data-look-id="look_1"]');
    await look1.getByRole('button', { name: /Thử AI/ }).click();
    const tryOnModal = page.getByRole('dialog', { name: 'Mặc thử AI cho Bộ #1' });
    await expect(tryOnModal).toBeVisible();

    // Check 2-step consent for personal photo
    await tryOnModal.getByRole('button', { name: 'Ảnh của tôi' }).click();
    const fileInput = tryOnModal.locator('input[type="file"]');
    await fileInput.setInputFiles(MODEL_FEMALE_PATH);
    await expect(tryOnModal.getByAltText('Ảnh cá nhân của bạn')).toBeVisible();
    await tryOnModal.getByRole('button', { name: /Mặc thử AI/ }).click();
    const consentDialog = page.getByRole('dialog', { name: 'Xác nhận 2 bước với ảnh cá nhân' });
    await expect(consentDialog).toBeVisible();
    await consentDialog.getByRole('button', { name: 'Hủy' }).click();

    // Change to another personal photo -> consent stays required
    await fileInput.setInputFiles(MODEL_MALE_PATH);

    // Switch back to Studio model, run AI try-on, cancel curtain, then run to completion and publish
    await tryOnModal.getByRole('button', { name: 'Mẫu chuẩn studio' }).click();
    await tryOnModal.getByRole('button', { name: /Mặc thử AI/ }).click();
    await expect(tryOnModal.getByRole('button', { name: 'Hủy lượt thử' })).toBeVisible();
    await tryOnModal.getByRole('button', { name: 'Hủy lượt thử' }).click();

    await tryOnModal.getByRole('button', { name: /Mặc thử AI/ }).click();
    const publishBtn = tryOnModal.getByRole('button', { name: 'Chiếu lên Bộ #1' });
    await expect(publishBtn).toBeVisible({ timeout: 10_000 });
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c3a-room-tryon-${testInfo.project.name}.png`),
      fullPage: false,
    });
    await publishBtn.click();

    // Board of Bộ #1 stays intact AND AI wing appears alongside it
    await expect(look1.getByText('Áo thun trắng cổ tròn')).toBeVisible();
    const wing1 = page.locator('[data-ai-wing-for="look_1"]');
    await expect(wing1).toBeVisible();
    await expect(wing1.getByText('Do Minh Anh thử')).toBeVisible();

    // Publish a 2nd AI try-on (male model) on the SAME Bộ #1 -> both images display side-by-side + collapse/expand works
    await look1.getByRole('button', { name: /Thử AI/ }).click();
    await tryOnModal.getByRole('button', { name: 'Người mẫu nam' }).click();
    await tryOnModal.getByRole('button', { name: /Mặc thử AI/ }).click();
    const publishBtn2 = tryOnModal.getByRole('button', { name: 'Chiếu lên Bộ #1' });
    await expect(publishBtn2).toBeVisible({ timeout: 10_000 });
    await publishBtn2.click();

    await expect(wing1.getByText('2 ảnh')).toBeVisible();
    await expect(wing1.getByText('Do Minh Anh thử')).toHaveCount(2);
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c3a-room-ai-wing-${testInfo.project.name}.png`),
      fullPage: false,
    });

    await wing1.getByRole('button', { name: 'Thu gọn khung ảnh AI Bộ #1' }).click();
    await expect(wing1).toHaveCount(0);
    await look1.getByRole('button', { name: 'Ảnh AI (2)' }).click();
    await expect(wing1).toBeVisible();

    // 8. Leave room -> Lobby validation check
    await page.getByRole('button', { name: 'Rời phòng về sảnh chờ' }).click();
    await expect(
      page.getByRole('heading', { name: 'Cùng bạn bè ghép đồ & chấm điểm' }),
    ).toBeVisible();
    await page.getByLabel('Mã phòng hoặc link mời').fill('123');
    await page.getByRole('button', { name: 'Vào phòng ngay' }).click();
    await expect(page.getByRole('alert')).toContainText('Mã phòng cần gồm 6 ký tự');
    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c3a-room-lobby-${testInfo.project.name}.png`),
      fullPage: false,
    });

    expect(errors).toEqual([]);
  });

  test('closing room exits immediately to lobby and supports quick-close from lobby', async ({
    page,
  }) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/room-preview', { waitUntil: 'networkidle' });
    await expect(page.getByRole('heading', { name: 'Phối đồ cà phê cuối tuần' })).toBeVisible();

    // 1. Close active room from Room Settings -> immediately exits to Lobby
    await page.getByRole('button', { name: 'Cài đặt phòng' }).click();
    const settingsDialog = page.getByRole('dialog', { name: 'Cài đặt phòng' });
    await expect(settingsDialog).toBeVisible();
    await settingsDialog.getByRole('button', { name: /Đóng phòng & thoát ra sảnh/ }).click();
    await settingsDialog.getByRole('button', { name: 'Xác nhận đóng' }).click();

    await expect(
      page.getByRole('heading', { name: 'Cùng bạn bè ghép đồ & chấm điểm' }),
    ).toBeVisible();
    await expect(page.getByRole('status')).toContainText('Đã đóng phòng #ATEL26');
    await expect(page.getByText('Mã #ATEL26')).toHaveCount(0);
    await expect(page.getByText('Mã #DALA26')).toBeVisible();

    // 2. Quick-close second hosted room directly from Lobby
    await page.getByRole('button', { name: 'Đóng phòng Chọn đồ đi Đà Lạt' }).click();
    await page.getByRole('button', { name: 'Xác nhận đóng' }).click();
    await expect(page.getByText('Mã #DALA26')).toHaveCount(0);
    await expect(page.getByText('Bạn chưa mở phòng nào.')).toBeVisible();

    expect(errors).toEqual([]);
  });
});
