import fs from 'node:fs';
import path from 'node:path';
import { expect, test } from '@playwright/test';

const ARTIFACTS_DIR = path.resolve(process.cwd(), 'e2e-artifacts');
const SAMPLE_IMAGE_PATH = path.resolve(
  process.cwd(),
  'public/assets/sample_garments/top_cream_shirt.jpg',
);

test.beforeAll(() => {
  fs.mkdirSync(ARTIFACTS_DIR, { recursive: true });
});

test.describe('ClosetMind C2a Garment Add, Edit & Delete', () => {
  test('adds garment with AI auto-fill, edits it, deletes it, and preserves desktop/mobile layout', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/closet-preview', { waitUntil: 'networkidle' });

    // 1. Desktop category tablist must NOT overflow even with + Thêm món button
    if (testInfo.project.name === 'desktop') {
      const tablistOverflow = await page
        .getByRole('tablist', { name: 'Lọc theo danh mục' })
        .evaluate((el) => el.scrollWidth > el.clientWidth + 1);
      expect(tablistOverflow).toBe(false);
    }

    const initialOverflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(initialOverflow).toBe(false);

    // 2. Open + Thêm món drawer
    await page.getByRole('button', { name: 'Thêm món' }).click();
    const editorDialog = page.getByRole('dialog', { name: 'Thêm món mới' });
    await expect(editorDialog).toBeVisible();

    // 3. Upload sample image -> preview AI auto-fill populates fields
    await editorDialog.locator('#garment-photo-input').setInputFiles(SAMPLE_IMAGE_PATH);

    const nameInput = editorDialog.getByLabel('Tên món đồ');
    await expect(nameInput).toHaveValue('Áo cardigan len kem');
    await expect(editorDialog.getByText('AI đã điền 7 mục')).toBeVisible();

    // 4. Expand Chi tiết thêm, enter price, and capture screenshot
    await editorDialog.getByRole('button', { name: /Chi tiết thêm/ }).click();
    await editorDialog.getByLabel('Giá mua (tùy chọn)').fill('450000');
    await expect(editorDialog.getByText('450.000 ₫')).toBeVisible();
    await page.waitForTimeout(300);

    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `c2a-editor-${testInfo.project.name}.png`),
    });

    // 5. Save -> count becomes 21 and new garment is active on stage
    await editorDialog.getByRole('button', { name: 'Lưu vào tủ đồ' }).click();
    await expect(editorDialog).toHaveCount(0);
    await expect(page.getByRole('tab', { name: /^Tất cả\s*21$/ })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Áo cardigan len kem' })).toBeVisible();

    // 6. Open detail drawer -> Edit garment name -> Save changes
    await page.getByRole('button', { name: 'Xem chi tiết' }).click();
    const detailDialog = page.getByRole('dialog');
    await expect(detailDialog).toBeVisible();
    await expect(detailDialog.getByText('450.000 ₫')).toBeVisible();

    await detailDialog.getByRole('button', { name: 'Sửa thông tin' }).click();
    const editDialog = page.getByRole('dialog', { name: 'Sửa thông tin món đồ' });
    await expect(editDialog).toBeVisible();
    await editDialog.getByLabel('Tên món đồ').fill('Áo cardigan len màu kem');
    await editDialog.getByRole('button', { name: 'Lưu thay đổi' }).click();
    await expect(editDialog).toHaveCount(0);
    await expect(page.getByRole('heading', { name: 'Áo cardigan len màu kem' })).toBeVisible();

    // 7. Open detail drawer -> Delete garment -> Confirm inline -> count returns to 14
    await page.getByRole('button', { name: 'Xem chi tiết' }).click();
    const confirmDetailDialog = page.getByRole('dialog');
    await expect(confirmDetailDialog).toBeVisible();
    await confirmDetailDialog.getByRole('button', { name: 'Xóa món' }).click();
    await expect(confirmDetailDialog.getByText('Xóa món này khỏi tủ đồ?')).toBeVisible();
    await page.waitForTimeout(250);

    if (testInfo.project.name === 'desktop') {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'c2a-detail-delete-desktop.png'),
      });
    }

    await confirmDetailDialog.getByRole('button', { name: 'Xác nhận xóa' }).click();
    await expect(confirmDetailDialog).toHaveCount(0);
    await expect(page.getByRole('tab', { name: /^Tất cả\s*20$/ })).toBeVisible();

    const finalOverflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(finalOverflow).toBe(false);
    expect(errors).toEqual([]);
  });
});
