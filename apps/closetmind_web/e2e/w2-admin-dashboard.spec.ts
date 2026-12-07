import fs from 'node:fs';
import path from 'node:path';
import { expect, test } from '@playwright/test';

const ARTIFACTS_DIR = path.resolve(process.cwd(), 'e2e-artifacts');

test.beforeAll(() => {
  fs.mkdirSync(ARTIFACTS_DIR, { recursive: true });
});

test.describe('ClosetMind W2 Admin Dashboard', () => {
  test('renders all 4 operational blocks, supports 24h bar selection & refresh, and fits mobile cleanly', async ({
    page,
  }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/admin-preview', { waitUntil: 'networkidle' });

    await expect(page.getByRole('heading', { name: 'Bảng theo dõi hệ thống AI' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Hạn mức & Lưu lượng hôm nay' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Lưu lượng AI theo 24 giờ' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Tình trạng các dịch vụ AI & hạ tầng' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Hiệu năng từng nhóm tính năng' })).toBeVisible();

    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(overflow).toBe(false);

    if (testInfo.project.name === 'mobile') {
      const refreshBox = await page.getByRole('button', { name: 'Làm mới số liệu' }).boundingBox();
      expect(refreshBox).not.toBeNull();
      expect(refreshBox!.height).toBeGreaterThanOrEqual(44);

      const backBox = await page.getByRole('link', { name: 'Về tủ đồ' }).boundingBox();
      expect(backBox).not.toBeNull();
      expect(backBox!.height).toBeGreaterThanOrEqual(44);
    }

    // Select a different hour bar on the 24-hour chart and verify detail strip updates
    const hour09Bar = page.getByRole('button', { name: /Khung giờ 09:00–09:59 UTC/ });
    await hour09Bar.click();
    await expect(hour09Bar).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByText(/09:00–09:59 UTC/)).toBeVisible();

    await page.screenshot({
      path: path.join(ARTIFACTS_DIR, `w2-admin-${testInfo.project.name}.png`),
      fullPage: true,
    });

    // Trigger manual refresh
    await page.getByRole('button', { name: 'Làm mới số liệu' }).click();
    await expect(page.getByRole('button', { name: 'Làm mới số liệu' })).toBeEnabled();

    expect(errors).toEqual([]);
  });

  test('blocks non-admin access cleanly without leaking telemetry', async ({ page }, testInfo) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/admin-preview?state=forbidden', { waitUntil: 'networkidle' });

    await expect(page.getByRole('heading', { name: 'Khu vực dành riêng cho quản trị viên' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Về tủ đồ' }).last()).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Hạn mức & Lưu lượng hôm nay' })).toHaveCount(0);
    await expect(page.getByRole('heading', { name: 'Lưu lượng AI theo 24 giờ' })).toHaveCount(0);

    if (testInfo.project.name === 'desktop') {
      await page.screenshot({
        path: path.join(ARTIFACTS_DIR, 'w2-admin-forbidden-desktop.png'),
        fullPage: false,
      });
    }

    expect(errors).toEqual([]);
  });

  test('renders zero-activity empty state cleanly without NaN or layout overflow', async ({ page }) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(err.message));

    await page.goto('/dev/admin-preview?state=empty', { waitUntil: 'networkidle' });

    await expect(
      page.getByText(/Chưa có lượt gọi AI nào từ lúc máy chủ bật/),
    ).toBeVisible();

    const bodyText = await page.evaluate(() => document.body.innerText);
    expect(bodyText).not.toContain('NaN');

    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(overflow).toBe(false);

    expect(errors).toEqual([]);
  });

  test('redirects unauthenticated /admin visitors to /login', async ({ page }) => {
    await page.goto('/admin', { waitUntil: 'networkidle' });
    await expect(page).toHaveURL(/\/login$/);
  });
});
