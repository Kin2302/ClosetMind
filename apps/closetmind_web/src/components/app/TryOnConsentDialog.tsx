import { useEffect } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { ShieldCheck, X } from 'lucide-react';

export function TryOnConsentDialog({
  open,
  photoPreviewUrl,
  onCancel,
  onConfirm,
}: {
  open: boolean;
  photoPreviewUrl: string | null;
  onCancel: () => void;
  onConfirm: () => void;
}) {
  const prefersReduced = useReducedMotion();

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onCancel();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onCancel]);

  return (
    <AnimatePresence>
      {open && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center p-4"
          role="dialog"
          aria-modal="true"
          aria-labelledby="tryon-consent-title"
        >
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReduced ? 0 : 0.18 }}
            onClick={onCancel}
            className="fixed inset-0 bg-ink/40 backdrop-blur-[2px]"
          />

          <motion.div
            initial={prefersReduced ? { opacity: 0 } : { opacity: 0, scale: 0.95, y: 8 }}
            animate={prefersReduced ? { opacity: 1 } : { opacity: 1, scale: 1, y: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { opacity: 0, scale: 0.96, y: 6 }}
            transition={
              prefersReduced
                ? { duration: 0.12 }
                : { duration: 0.22, ease: [0.23, 1, 0.32, 1] }
            }
            className="relative z-10 w-full max-w-[460px] rounded-3xl border border-sand bg-alabaster p-6 text-ink shadow-2xl"
          >
            <div className="mb-4 flex items-start justify-between gap-4">
              <div className="flex items-center gap-2.5">
                <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full border border-sage/25 bg-sage-mist text-sage">
                  <ShieldCheck className="h-5 w-5" aria-hidden="true" />
                </span>
                <div>
                  <p className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-terra-ink">
                    Quyền riêng tư ảnh cá nhân
                  </p>
                  <h2 id="tryon-consent-title" className="m-0 font-serif text-xl text-ink">
                    Xác nhận gửi ảnh để thử đồ AI
                  </h2>
                </div>
              </div>

              <button
                type="button"
                onClick={onCancel}
                aria-label="Đóng hộp thoại xác nhận"
                className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-sand bg-surface text-ink transition-colors hover:bg-stone cursor-pointer"
              >
                <X className="h-5 w-5" aria-hidden="true" />
              </button>
            </div>

            {photoPreviewUrl && (
              <div className="mb-4 flex items-center gap-3.5 rounded-2xl border border-sand bg-surface p-3">
                <img
                  src={photoPreviewUrl}
                  alt="Ảnh cá nhân bạn vừa chọn"
                  className="h-16 w-14 shrink-0 rounded-xl border border-sand object-cover object-top"
                />
                <p className="m-0 text-xs leading-relaxed text-umber">
                  Bạn đang chọn thử đồ trên ảnh thật của mình. Chỉ khi bạn bấm đồng ý dưới đây, ảnh
                  mới được gửi đi.
                </p>
              </div>
            )}

            <ul className="m-0 mb-6 list-disc space-y-2 pl-5 text-sm leading-relaxed text-ink">
              <li>
                Ảnh gốc của bạn chỉ giữ tạm trên trình duyệt đang mở, <strong>không</strong> lưu
                lên tài khoản đám mây.
              </li>
              <li>
                Ảnh chỉ được gửi tạm tới máy chủ thử đồ AI đang hoạt động (
                <strong>FASHN VTON trên Modal</strong> hoặc nhà cung cấp dự phòng{' '}
                <strong>fal.ai / Hugging Face</strong>) để tạo hình mặc thử cho lượt này.
              </li>
              <li>
                Nếu bạn đổi sang một tấm ảnh cá nhân khác, ứng dụng sẽ hỏi lại xác nhận từ đầu.
              </li>
            </ul>

            <div className="flex flex-col-reverse gap-2.5 sm:flex-row sm:justify-end">
              <button
                type="button"
                onClick={onCancel}
                className="btn-secondary w-full sm:w-auto"
              >
                Hủy
              </button>
              <button
                type="button"
                onClick={onConfirm}
                className="btn-primary w-full sm:w-auto"
              >
                Đồng ý &amp; mặc thử
              </button>
            </div>
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
