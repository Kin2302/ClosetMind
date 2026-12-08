import { useEffect, useState, type FormEvent } from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { AtelierModalBackdrop } from '../motion/AtelierMotion';
import {
  Check,
  ChevronLeft,
  Copy,
  Lock,
  Search,
  Send,
  Share2,
  Shirt,
  X,
} from 'lucide-react';
import { encode as encodeQr } from 'uqr';
import {
  buildRoomInviteShareText,
  buildRoomInviteUrl,
  MAX_COMMENT_LENGTH,
  resolveSnapshotImageUrl,
  type FittingRoom,
  type RoomComment,
  type RoomGarmentSnapshot,
  type RoomOutfitLook,
} from '../../data/fittingRoomModels';
import type { GarmentItem } from '../../data/sampleGarments';
import { ALL_CATEGORY, CATEGORY_LABELS, FILTER_CATEGORIES } from '../../data/wardrobeCatalog';
import { resolveGarmentImageUrl } from '../../data/wardrobeRepo';

export function RoomGarmentPanel({
  open,
  isRoomOpen,
  canContributeOwn,
  rackItems,
  ownItems,
  activeLookTitle,
  activeLookEntryIds,
  onSelectRackItem,
  onSelectOwnItem,
  onClose,
}: {
  open: boolean;
  isRoomOpen: boolean;
  canContributeOwn: boolean;
  rackItems: readonly RoomGarmentSnapshot[];
  ownItems: readonly GarmentItem[];
  activeLookTitle: string;
  activeLookEntryIds: ReadonlySet<string>;
  onSelectRackItem: (item: RoomGarmentSnapshot) => void;
  onSelectOwnItem: (item: GarmentItem) => void;
  onClose: () => void;
}) {
  const [tab, setTab] = useState<'rack' | 'own'>('rack');
  const [category, setCategory] = useState<string>(ALL_CATEGORY);
  const [query, setQuery] = useState('');

  const q = query.trim().toLowerCase();
  const filteredRack = rackItems.filter((item) => {
    if (category !== ALL_CATEGORY && item.category !== category) return false;
    if (!q) return true;
    return item.name.toLowerCase().includes(q) || item.ownerName.toLowerCase().includes(q);
  });

  const filteredOwn = ownItems.filter((item) => {
    if (category !== ALL_CATEGORY && item.category !== category) return false;
    if (!q) return true;
    return (
      item.name.toLowerCase().includes(q) ||
      (item.subcategory ?? '').toLowerCase().includes(q)
    );
  });

  if (!open) return null;

  const panelContent = (
    <div className="flex h-full flex-col bg-surface">
      <div className="flex items-center justify-between gap-2 border-b border-sand px-4 py-3">
        <div className="min-w-0">
          <h2 className="m-0 font-serif text-base text-ink">Khay lấy quần áo</h2>
          <p className="m-0 truncate text-xs text-umber">
            Chạm món đồ để đưa vào {activeLookTitle}
          </p>
        </div>
        <button
          type="button"
          onClick={onClose}
          aria-label="Thu gọn khay lấy đồ"
          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-sand bg-alabaster text-ink hover:bg-stone cursor-pointer"
        >
          <ChevronLeft className="hidden h-4 w-4 md:block" aria-hidden="true" />
          <X className="h-4 w-4 md:hidden" aria-hidden="true" />
        </button>
      </div>

      {/* Source Tabs */}
      <div className="grid grid-cols-2 gap-1.5 border-b border-sand bg-stone p-2.5">
        <button
          type="button"
          onClick={() => setTab('rack')}
          className={`relative min-h-[44px] rounded-xl px-3 text-[13px] font-semibold transition-colors cursor-pointer active:scale-[0.97] ${
            tab === 'rack'
              ? 'text-alabaster'
              : 'bg-surface text-umber hover:text-ink'
          }`}
        >
          {tab === 'rack' && (
            <motion.span
              layoutId="room-garment-source-pill"
              transition={{ type: 'spring', stiffness: 440, damping: 34 }}
              aria-hidden="true"
              className="absolute inset-0 rounded-xl bg-espresso"
            />
          )}
          <span className="relative z-10">Kệ phòng ({rackItems.length})</span>
        </button>
        <button
          type="button"
          onClick={() => setTab('own')}
          className={`relative min-h-[44px] rounded-xl px-3 text-[13px] font-semibold transition-colors cursor-pointer active:scale-[0.97] ${
            tab === 'own'
              ? 'text-alabaster'
              : 'bg-surface text-umber hover:text-ink'
          }`}
        >
          {tab === 'own' && (
            <motion.span
              layoutId="room-garment-source-pill"
              transition={{ type: 'spring', stiffness: 440, damping: 34 }}
              aria-hidden="true"
              className="absolute inset-0 rounded-xl bg-espresso"
            />
          )}
          <span className="relative z-10">Tủ của tôi ({ownItems.length})</span>
        </button>
      </div>

      {/* Search & 7 Category Filter */}
      <div className="space-y-2.5 border-b border-sand p-3">
        <div className="relative">
          <Search
            className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-umber"
            aria-hidden="true"
          />
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Tìm tên món đồ..."
            aria-label="Tìm món đồ trong khay"
            className="min-h-[44px] w-full rounded-xl border border-sand bg-alabaster pl-9 pr-3 text-base text-ink placeholder:text-umber sm:text-sm"
          />
        </div>

        <div className="no-scrollbar flex gap-1.5 overflow-x-auto pb-0.5">
          {FILTER_CATEGORIES.map((cat) => {
            const active = category === cat;
            return (
              <button
                key={cat}
                type="button"
                onClick={() => setCategory(cat)}
                className={`min-h-[36px] shrink-0 rounded-full border px-3 text-xs font-medium transition-colors cursor-pointer ${
                  active
                    ? 'border-espresso bg-espresso text-alabaster'
                    : 'border-sand bg-surface text-umber hover:text-ink'
                }`}
              >
                {CATEGORY_LABELS[cat] ?? cat}
              </button>
            );
          })}
        </div>
      </div>

      {/* Items List */}
      <div className="flex-1 overflow-y-auto p-3">
        {tab === 'own' && !canContributeOwn && (
          <div className="mb-3 rounded-2xl border border-sand bg-stone p-3 text-xs text-umber">
            Chủ phòng hiện đang tắt quyền bạn bè góp món mới từ tủ riêng. Bạn vẫn ghép được đồ trên
            Kệ phòng.
          </div>
        )}

        {tab === 'rack' ? (
          filteredRack.length === 0 ? (
            <p className="py-8 text-center text-xs text-umber">
              Chưa có món nào trên kệ phòng thuộc nhóm này.
            </p>
          ) : (
            <div className="grid grid-cols-2 gap-2.5">
              {filteredRack.map((item) => {
                const imgUrl = resolveSnapshotImageUrl(item);
                const selected = activeLookEntryIds.has(item.entryId);
                return (
                  <button
                    key={item.entryId}
                    type="button"
                    disabled={!isRoomOpen}
                    draggable={isRoomOpen}
                    onDragStart={(e) => {
                      e.dataTransfer.setData(
                        'application/x-closetmind-garment',
                        JSON.stringify({ source: 'rack', garmentId: item.entryId }),
                      );
                      e.dataTransfer.effectAllowed = 'copy';
                    }}
                    onClick={() => onSelectRackItem(item)}
                    className={`flex flex-col overflow-hidden rounded-2xl border p-2 text-left transition-colors cursor-pointer disabled:opacity-55 ${
                      selected
                        ? 'border-terra bg-terra-wash'
                        : 'border-sand bg-alabaster hover:border-terra/60'
                    }`}
                  >
                    <div className="aspect-square w-full overflow-hidden rounded-xl bg-stone">
                      {imgUrl ? (
                        <img
                          src={imgUrl}
                          alt={item.name}
                          className="h-full w-full object-contain"
                        />
                      ) : (
                        <div className="flex h-full w-full items-center justify-center text-umber">
                          <Shirt className="h-5 w-5" aria-hidden="true" />
                        </div>
                      )}
                    </div>
                    <span className="mt-1.5 w-full truncate text-[13px] font-semibold text-ink">
                      {item.name}
                    </span>
                    <span className="w-full truncate text-xs text-umber">
                      {item.ownerName}
                    </span>
                  </button>
                );
              })}
            </div>
          )
        ) : filteredOwn.length === 0 ? (
          <p className="py-8 text-center text-xs text-umber">
            Không có món nào trong tủ của bạn khớp bộ lọc này.
          </p>
        ) : (
          <div className="grid grid-cols-2 gap-2.5">
            {filteredOwn.map((item) => {
              const imgUrl = resolveGarmentImageUrl(item);
              const disabled = !isRoomOpen || !canContributeOwn;
              return (
                <button
                  key={item.id}
                  type="button"
                  disabled={disabled}
                  draggable={!disabled}
                  onDragStart={(e) => {
                    e.dataTransfer.setData(
                      'application/x-closetmind-garment',
                      JSON.stringify({ source: 'own', garmentId: item.id }),
                    );
                    e.dataTransfer.effectAllowed = 'copy';
                  }}
                  onClick={() => onSelectOwnItem(item)}
                  className="flex flex-col overflow-hidden rounded-2xl border border-sand bg-alabaster p-2 text-left transition-colors hover:border-terra/60 cursor-pointer disabled:opacity-55"
                >
                  <div className="aspect-square w-full overflow-hidden rounded-xl bg-stone">
                    {imgUrl ? (
                      <img
                        src={imgUrl}
                        alt={item.name}
                        className="h-full w-full object-contain"
                      />
                    ) : (
                      <div className="flex h-full w-full items-center justify-center text-umber">
                        <Shirt className="h-5 w-5" aria-hidden="true" />
                      </div>
                    )}
                  </div>
                  <span className="mt-1.5 w-full truncate text-[13px] font-semibold text-ink">
                    {item.name}
                  </span>
                  <span className="w-full truncate text-xs text-umber">
                    {CATEGORY_LABELS[item.category] ?? item.category}
                  </span>
                </button>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );

  return (
    <>
      {/* Desktop Left Sidebar */}
      <aside
        aria-label="Khay lấy quần áo"
        className="hidden h-full w-[310px] shrink-0 overflow-hidden border-r border-sand bg-surface md:block"
      >
        {panelContent}
      </aside>

      {/* Mobile Bottom Sheet */}
      <div className="fixed inset-0 z-40 flex items-end md:hidden">
        <div
          onClick={onClose}
          className="fixed inset-0 bg-ink/35 backdrop-blur-[1px]"
          aria-hidden="true"
        />
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Khay lấy quần áo"
          className="relative z-10 flex h-[76vh] w-full flex-col overflow-hidden rounded-t-3xl border-t border-sand bg-surface shadow-2xl"
        >
          {panelContent}
        </div>
      </div>
    </>
  );
}

export function RoomCommentsDrawer({
  open,
  isRoomOpen,
  comments,
  looks,
  focusLook,
  onSendComment,
  onClose,
}: {
  open: boolean;
  isRoomOpen: boolean;
  comments: readonly RoomComment[];
  looks: readonly RoomOutfitLook[];
  focusLook: RoomOutfitLook | null;
  onSendComment: (text: string, lookId: string | null) => Promise<boolean>;
  onClose: () => void;
}) {
  const prefersReduced = useReducedMotion();
  const [filterByLook, setFilterByLook] = useState(Boolean(focusLook));
  const [text, setText] = useState('');
  const [sending, setSending] = useState(false);

  useEffect(() => {
    if (open) {
      setFilterByLook(Boolean(focusLook));
    }
  }, [open, focusLook?.id]);

  const lookTitlesById = new Map<string, string>(looks.map((l) => [l.id, l.title]));
  const visibleComments =
    focusLook && filterByLook
      ? comments.filter((c) => c.lookId === focusLook.id)
      : comments;

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    const clean = text.trim();
    if (!clean || sending || !isRoomOpen) return;
    setSending(true);
    const ok = await onSendComment(clean, focusLook && filterByLook ? focusLook.id : null);
    setSending(false);
    if (ok) setText('');
  };

  const innerContent = (
    <div className="flex h-full flex-col bg-alabaster text-ink">
      <div className="flex items-center justify-between gap-3 border-b border-sand bg-surface px-5 py-4">
        <div>
          <h2 className="m-0 font-serif text-lg text-ink">Góp ý trong phòng</h2>
          <p className="m-0 text-xs text-umber tabular-nums">
            {visibleComments.length} nhận xét
          </p>
        </div>
        <button
          type="button"
          onClick={onClose}
          aria-label="Đóng khung góp ý"
          className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-alabaster text-ink hover:bg-stone cursor-pointer"
        >
          <X className="h-5 w-5" aria-hidden="true" />
        </button>
      </div>

      {focusLook && (
        <div className="flex items-center gap-2 border-b border-sand bg-surface/80 px-5 py-2.5">
          <button
            type="button"
            onClick={() => setFilterByLook(true)}
            className={`min-h-[36px] rounded-full border px-3 text-xs font-medium cursor-pointer ${
              filterByLook
                ? 'border-espresso bg-espresso text-alabaster'
                : 'border-sand bg-surface text-umber hover:text-ink'
            }`}
          >
            {focusLook.title}
          </button>
          <button
            type="button"
            onClick={() => setFilterByLook(false)}
            className={`min-h-[36px] rounded-full border px-3 text-xs font-medium cursor-pointer ${
              !filterByLook
                ? 'border-espresso bg-espresso text-alabaster'
                : 'border-sand bg-surface text-umber hover:text-ink'
            }`}
          >
            Cả phòng
          </button>
        </div>
      )}

      <div className="flex-1 space-y-2.5 overflow-y-auto p-4">
        {visibleComments.length === 0 ? (
          <p className="py-10 text-center text-sm text-umber">
            Chưa có góp ý nào. Hãy để lại nhận xét ngắn cho bộ đang ghép.
          </p>
        ) : (
          visibleComments.map((comment) => {
            const hh = String(comment.createdAt.getHours()).padStart(2, '0');
            const mm = String(comment.createdAt.getMinutes()).padStart(2, '0');
            const lookTag = !filterByLook && comment.lookId ? lookTitlesById.get(comment.lookId) : null;
            return (
              <div
                key={comment.id}
                className="rounded-2xl border border-sand bg-surface p-3.5 shadow-2xs"
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="truncate text-xs font-semibold text-ink">
                    {comment.authorName}
                  </span>
                  <div className="flex shrink-0 items-center gap-1.5">
                    {lookTag && (
                      <span className="rounded-full bg-terra-wash px-2 py-0.5 text-xs font-semibold text-terra-ink">
                        {lookTag}
                      </span>
                    )}
                    <span className="text-xs font-medium text-umber tabular-nums">
                      {hh}:{mm}
                    </span>
                  </div>
                </div>
                <p className="m-0 mt-1 text-sm leading-relaxed text-ink">{comment.text}</p>
              </div>
            );
          })
        )}
      </div>

      <form
        onSubmit={handleSubmit}
        className="flex items-center gap-2 border-t border-sand bg-surface p-3.5"
      >
        <input
          type="text"
          value={text}
          onChange={(e) => setText(e.target.value)}
          disabled={!isRoomOpen || sending}
          maxLength={MAX_COMMENT_LENGTH}
          placeholder={isRoomOpen ? 'Góp ý nhanh (tối đa 200 ký tự)...' : 'Phòng đã đóng'}
          aria-label="Nội dung góp ý"
          className="min-h-[44px] flex-1 rounded-xl border border-sand bg-alabaster px-3.5 text-base text-ink placeholder:text-umber sm:text-sm"
        />
        <button
          type="submit"
          disabled={!isRoomOpen || sending || !text.trim()}
          aria-label="Gửi góp ý"
          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-espresso text-alabaster transition-opacity disabled:opacity-45 cursor-pointer"
        >
          <Send className="h-4 w-4" aria-hidden="true" />
        </button>
      </form>
    </div>
  );

  return (
    <AnimatePresence>
      {open && (
        <div
          className="fixed inset-0 z-50 flex justify-end"
          role="dialog"
          aria-modal="true"
          aria-label="Góp ý trong phòng"
        >
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReduced ? 0 : 0.18 }}
            onClick={onClose}
            className="fixed inset-0 bg-ink/35 backdrop-blur-[1px]"
          />

          {/* Single Responsive Drawer (Right Drawer on Desktop, Bottom Sheet on Mobile) */}
          <motion.div
            initial={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 16 }}
            animate={prefersReduced ? { opacity: 1 } : { opacity: 1, y: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 12 }}
            transition={
              prefersReduced ? { duration: 0.12 } : { duration: 0.22, ease: [0.22, 1, 0.36, 1] }
            }
            className="relative z-10 mt-auto h-[78vh] w-full overflow-hidden rounded-t-3xl border-t border-sand bg-alabaster shadow-2xl md:mt-0 md:h-full md:max-w-[360px] md:rounded-none md:border-t-0 md:border-l"
          >
            {innerContent}
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}

export function RoomInviteDialog({
  open,
  roomCode,
  roomTitle,
  onClose,
}: {
  open: boolean;
  roomCode: string;
  roomTitle: string;
  onClose: () => void;
}) {
  const [copiedType, setCopiedType] = useState<'code' | 'invite' | null>(null);

  const inviteUrl = buildRoomInviteUrl(roomCode);
  const shareText = buildRoomInviteShareText(roomCode, roomTitle);
  const qr = encodeQr(inviteUrl);
  const qrSize = qr.size;

  const copyValue = async (value: string, kind: 'code' | 'invite') => {
    try {
      await navigator.clipboard.writeText(value);
      setCopiedType(kind);
      window.setTimeout(() => setCopiedType(null), 2000);
    } catch {
      // Clipboard may be unavailable in restricted contexts
    }
  };

  return (
    <AtelierModalBackdrop
      open={open}
      onClose={onClose}
      ariaLabel="Mời bạn vào phòng"
      panelClassName="relative z-10 w-full max-w-[440px] rounded-3xl border border-sand bg-alabaster p-6 text-ink shadow-2xl"
    >
        <div className="mb-4 flex items-start justify-between gap-3">
          <div>
            <h2 id="room-invite-title" className="m-0 font-serif text-xl text-ink">
              Mời bạn vào phòng
            </h2>
            <p className="m-0 mt-1 text-xs text-umber">
              Quét mã QR hoặc gửi mã 6 ký tự để bạn bè vào ghép đồ cùng lúc.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Đóng hộp thoại mời bạn"
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-sand bg-surface text-ink hover:bg-stone cursor-pointer"
          >
            <X className="h-5 w-5" aria-hidden="true" />
          </button>
        </div>

        <div className="my-4 flex flex-col items-center gap-4">
          <div className="rounded-2xl border border-sand bg-surface p-4 shadow-xs">
            <svg
              role="img"
              aria-label={`Mã QR mời vào phòng ${roomCode}`}
              viewBox={`0 0 ${qrSize + 2} ${qrSize + 2}`}
              className="h-44 w-44"
            >
              <rect width={qrSize + 2} height={qrSize + 2} fill="#FFFFFF" />
              {qr.data.map((row, r) =>
                row.map((cell, c) =>
                  cell ? (
                    <rect
                      key={`${r}-${c}`}
                      x={c + 1}
                      y={r + 1}
                      width={1}
                      height={1}
                      fill="#1C1917"
                    />
                  ) : null,
                ),
              )}
            </svg>
          </div>

          <div className="rounded-full border border-sand bg-stone px-5 py-2 font-serif text-2xl font-bold tracking-[0.22em] text-ink tabular-nums">
            {roomCode}
          </div>
        </div>

        <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2">
          <button
            type="button"
            onClick={() => void copyValue(roomCode, 'code')}
            className="btn-secondary w-full"
          >
            {copiedType === 'code' ? (
              <Check className="h-4 w-4 text-sage" aria-hidden="true" />
            ) : (
              <Copy className="h-4 w-4" aria-hidden="true" />
            )}
            <span>{copiedType === 'code' ? 'Đã chép mã' : 'Sao chép mã'}</span>
          </button>

          <button
            type="button"
            onClick={() => void copyValue(shareText, 'invite')}
            className="btn-primary w-full"
          >
            {copiedType === 'invite' ? (
              <Check className="h-4 w-4" aria-hidden="true" />
            ) : (
              <Share2 className="h-4 w-4" aria-hidden="true" />
            )}
            <span>{copiedType === 'invite' ? 'Đã chép link mời' : 'Sao chép lời mời'}</span>
          </button>
        </div>
    </AtelierModalBackdrop>
  );
}

export function RoomSettingsDialog({
  open,
  room,
  onToggleGuestContribute,
  onCloseRoom,
  onClose,
}: {
  open: boolean;
  room: FittingRoom;
  onToggleGuestContribute: (next: boolean) => void;
  onCloseRoom: () => Promise<boolean>;
  onClose: () => void;
}) {
  const [confirmingClose, setConfirmingClose] = useState(false);
  const [closing, setClosing] = useState(false);

  useEffect(() => {
    if (!open) {
      setConfirmingClose(false);
      setClosing(false);
    }
  }, [open]);

  return (
    <AtelierModalBackdrop
      open={open}
      onClose={onClose}
      ariaLabel="Cài đặt phòng"
      panelClassName="relative z-10 w-full max-w-[440px] rounded-3xl border border-sand bg-alabaster p-6 text-ink shadow-2xl"
    >
        <div className="mb-4 flex items-start justify-between gap-3">
          <h2 id="room-settings-title" className="m-0 font-serif text-xl text-ink">
            Cài đặt phòng
          </h2>
          <button
            type="button"
            onClick={onClose}
            aria-label="Đóng cài đặt phòng"
            className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-surface text-ink hover:bg-stone cursor-pointer"
          >
            <X className="h-5 w-5" aria-hidden="true" />
          </button>
        </div>

        <label className="flex cursor-pointer items-start justify-between gap-4 rounded-2xl border border-sand bg-surface p-4">
          <div>
            <span className="block text-sm font-medium text-ink">
              Cho bạn bè góp món từ tủ của họ
            </span>
            <span className="mt-1 block text-xs text-umber">
              Khi tắt, khách vẫn ghép đồ từ kệ phòng, bình chọn và thử AI bình thường.
            </span>
          </div>
          <input
            type="checkbox"
            checked={room.allowGuestContribute}
            disabled={room.status !== 'open'}
            onChange={(e) => onToggleGuestContribute(e.target.checked)}
            className="mt-1 h-5 w-5 accent-espresso cursor-pointer"
          />
        </label>

        {room.status === 'open' && (
          <div className="mt-5 border-t border-sand pt-4">
            {!confirmingClose ? (
              <button
                type="button"
                onClick={() => setConfirmingClose(true)}
                className="inline-flex min-h-[44px] w-full items-center justify-center gap-2 rounded-full border border-danger/35 bg-danger-bg px-4 text-sm font-medium text-danger hover:bg-danger/10 cursor-pointer"
              >
                <Lock className="h-4 w-4" aria-hidden="true" />
                Đóng phòng &amp; thoát ra sảnh
              </button>
            ) : (
              <div className="space-y-2.5 rounded-2xl border border-danger/30 bg-danger-bg p-3.5">
                <p className="m-0 text-xs font-medium text-danger">
                  Phòng sẽ đóng vĩnh viễn, ảnh thử đồ tạm sẽ được dọn sạch và mọi người trong phòng sẽ quay về sảnh chờ.
                </p>
                <div className="flex gap-2">
                  <button
                    type="button"
                    onClick={() => setConfirmingClose(false)}
                    className="btn-secondary flex-1"
                  >
                    Giữ lại
                  </button>
                  <button
                    type="button"
                    disabled={closing}
                    onClick={async () => {
                      setClosing(true);
                      const ok = await onCloseRoom();
                      setClosing(false);
                      if (ok) onClose();
                    }}
                    className="inline-flex min-h-[44px] flex-1 items-center justify-center rounded-full bg-danger px-4 text-sm font-medium text-surface cursor-pointer disabled:opacity-55"
                  >
                    {closing ? 'Đang đóng…' : 'Xác nhận đóng'}
                  </button>
                </div>
              </div>
            )}
          </div>
        )}
    </AtelierModalBackdrop>
  );
}
